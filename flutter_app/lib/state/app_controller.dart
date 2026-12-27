/// 应用状态与全部写操作。
///
/// 与旧版 React `src/store/useAppStore.ts` 等价。三条不变量：
/// 1. **写前先判可写、写后必留痕**：隔离态直接拒绝写操作；普通磁盘错误
///    保留内存状态并显示全局失败条，避免 UI 假装保存成功；
/// 2. **对账只在写操作内发生**：`syncWageEntries` / `syncWageEntryForDate` 是工资账目
///    的唯一来源，UI 不直接改工资账目；
/// 3. **`HOURS_ONLY` 分支**：只记工时变体不生成、不对账工资账目（结算只是标记）。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/constants.dart';
import '../data/dates.dart';
import '../data/ledger.dart';
import '../data/models.dart';
import '../data/persistence.dart';
import '../data/profiles.dart';
import '../data/records.dart';
import '../data/stats.dart';
import '../data/wage_entries.dart';

/// 「只记工时」变体开关（`--dart-define=HOURS_ONLY=true`）。
export '../data/constants.dart' show kHoursOnly;

class AppState {
  const AppState({
    required this.records,
    required this.entries,
    required this.customCategories,
    required this.workProfiles,
    required this.budgetTargets,
  });

  final List<WorkDayRecord> records;
  final List<LedgerEntry> entries;
  final List<CustomLedgerCategory> customCategories;
  final List<WorkProfile> workProfiles;
  final BudgetTargets budgetTargets;

  static const empty = AppState(
    records: [],
    entries: [],
    customCategories: [],
    workProfiles: [],
    budgetTargets: BudgetTargets(),
  );

  AppState copyWith({
    List<WorkDayRecord>? records,
    List<LedgerEntry>? entries,
    List<CustomLedgerCategory>? customCategories,
    List<WorkProfile>? workProfiles,
    BudgetTargets? budgetTargets,
  }) {
    return AppState(
      records: records ?? this.records,
      entries: entries ?? this.entries,
      customCategories: customCategories ?? this.customCategories,
      workProfiles: workProfiles ?? this.workProfiles,
      budgetTargets: budgetTargets ?? this.budgetTargets,
    );
  }

  StoreDocument toDocument() => StoreDocument(
    records: records,
    entries: entries,
    customCategories: customCategories,
    workProfiles: workProfiles,
    budgetTargets: budgetTargets,
  );

  static AppState fromDocument(StoreDocument document) => AppState(
    records: document.records,
    entries: document.entries,
    customCategories: document.customCategories,
    workProfiles: document.workProfiles,
    budgetTargets: document.budgetTargets,
  );
}

/// 由 `main.dart` 覆盖为真实目录。
final storeProvider = Provider<LocalStore>(
  (ref) => throw StateError('storeProvider 必须在 ProviderScope 中覆盖'),
);

/// 启动时只读取一次本地文档；`main.dart` 会把这个结果注入，
/// 避免 AppController 再同步读一遍磁盘。
final startupLoadProvider = Provider<LoadResult>(
  (ref) => ref.read(storeProvider).load(),
);

/// 启动时被逐条跳过的不合法本地记录数。
final startupDroppedItemsProvider = Provider<int>((ref) => 0);

/// 主文档与两代备份都损坏时为 true；由启动层提示用户，避免静默当成空数据。
final startupCorruptionProvider = Provider<bool>((ref) => false);

/// 启动时主文件不可读、已从 `.bak` / `.bak.1` 回退成功时为 true。
///
/// 回退本身是对的，但用户必须在场知道「最近一次改动可能不在」，
/// 否则只会觉得数据莫名少了一天。
final startupRecoveredProvider = Provider<bool>((ref) => false);

@immutable
class SaveFailure {
  const SaveFailure({
    required this.message,
    required this.quarantined,
    required this.at,
  });

  final String message;
  final bool quarantined;
  final DateTime at;
}

class SaveFailureController extends Notifier<SaveFailure?> {
  @override
  SaveFailure? build() => null;

  void report({required bool quarantined, String? message}) {
    final next = SaveFailure(
      message: message ?? '本地存档写入失败，本次改动仅在内存中。',
      quarantined: quarantined,
      at: DateTime.now(),
    );
    if (state?.message == next.message &&
        state?.quarantined == next.quarantined) {
      return;
    }
    state = next;
  }

  void clear() {
    if (state != null) state = null;
  }
}

final saveFailureProvider =
    NotifierProvider<SaveFailureController, SaveFailure?>(
      SaveFailureController.new,
    );

/// `LocalStore` 的隔离态不是可监听对象；成功清空/导入后显式递增这个版本号，
/// 让所有读取 `archiveReadOnlyProvider` 的页面重新获取真实状态。
class StorageRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final storageRevisionProvider = NotifierProvider<StorageRevision, int>(
  StorageRevision.new,
);

/// 存档处于隔离态（主文件与两代备份都不可读）时为 true。
///
/// 此时存储层会拒绝一切普通写入（只有导入备份能写），UI 必须说明原因，
/// 否则用户只会看到「点了保存，重开就没了」。
final archiveReadOnlyProvider = Provider<bool>((ref) {
  ref.watch(storageRevisionProvider);
  return ref.watch(storeProvider).isQuarantined;
});

final appControllerProvider = NotifierProvider<AppController, AppState>(
  AppController.new,
);

class AppController extends Notifier<AppState> {
  late LocalStore _store;
  bool _initialized = false;
  SaveFailure? _pendingSaveFailure;
  Timer? _persistTimer;
  AppState? _pendingPersist;
  Future<bool>? _writing;

  /// 最近一次完成的异步落盘结果；无在途写入时冲刷直接复用它。
  bool? _lastSaveOk;

  @override
  AppState build() {
    ref.onDispose(() {
      _persistTimer?.cancel();
      _persistTimer = null;
      _pendingPersist = null;
    });
    _initialized = false;
    _store = ref.read(storeProvider);
    final loaded = ref.read(startupLoadProvider);
    final document = loaded.document;
    if (document == null) {
      final state = AppState.empty.copyWith(
        workProfiles: ensureDefaultWorkProfile(const []),
      );
      _initialized = true;
      return state;
    }

    var state = AppState.fromDocument(document);
    // 启动对账：已结算但缺工资账目的补齐（只记工时变体跳过）
    if (!kHoursOnly) {
      final synced = syncWageEntries(
        state.records,
        state.entries,
        state.workProfiles,
      );
      if (!identical(synced, state.entries)) {
        state = state.copyWith(entries: synced);
        final repaired = state;
        Future.microtask(() {
          // 若此时已有新编辑或导入，保存的新状态已包含对账结果。
          if (ref.mounted && identical(this.state, repaired)) {
            unawaited(_persistAsync(repaired));
          }
        });
      }
    }
    _initialized = true;
    _flushPendingSaveFailure();
    return state;
  }

  /// 落盘。返回是否成功。
  ///
  /// 普通磁盘错误不阻断内存状态推进（否则一次磁盘错误会让界面反复回滚），
  /// 但会把失败写进 [saveFailureProvider]，由根布局常驻提示并允许重试。
  /// 隔离态则在写入口就被 [_writeBlocked] 拦下，避免 UI 显示一份永远
  /// 不可能落盘的数据。
  void _clearScheduledPersist() {
    _persistTimer?.cancel();
    _persistTimer = null;
    _pendingPersist = null;
  }

  /// 普通编辑走 300ms 合并写盘：连续点击只写最后一次，避免每一下都做
  /// JSON 序列化与文件轮转；序列化与落盘整体在后台 isolate 串行执行。
  /// 导入/清空/重试仍使用立即落盘。
  void _schedulePersist(AppState next) {
    _pendingPersist = next;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 300), () {
      _persistTimer = null;
      final pending = _pendingPersist;
      _pendingPersist = null;
      if (pending != null) unawaited(_persistAsync(pending));
    });
  }

  /// 把尚未合并的编辑立刻交给存储层写队列。
  ///
  /// 排队、落盘与轮转的顺序由 `LocalStore.saveAsync` 的串行队列保证。
  /// 不等待在途异步写入：同步覆盖写入会递增值 epoch，让旧的在途 isolate
  /// 在改名落盘前发现已被取代而放弃，避免把旧文档写回新内容之上。
  Future<bool> flushPendingPersist() {
    final pending = _pendingPersist;
    if (pending == null) return Future.value(_lastSaveOk ?? true);
    _clearScheduledPersist();
    return _persistAsync(pending);
  }

  /// 异步落盘：走后台 isolate 串行写队列，UI 线程不做 JSON 编码与文件轮转。
  Future<bool> _persistAsync(AppState next) {
    late final Future<bool> write;
    write = _writeDocument(next).whenComplete(() {
      if (identical(_writing, write)) _writing = null;
    });
    return _writing = write;
  }

  Future<bool> _writeDocument(AppState next) async {
    final ok = await _store.saveAsync(next.toDocument());
    _lastSaveOk = ok;
    if (!ref.mounted) return ok;
    if (!ok) {
      final quarantined = _store.isQuarantined;
      _reportSaveFailure(
        quarantined: quarantined,
        message: quarantined
            ? '存档损坏，当前为只读。请先导入一份备份。'
            : '保存失败，本次改动仅在内存中。请检查存储空间后重试。',
      );
      debugPrint('[my-hours] 本地存储写入失败；本次改动仅在内存中生效');
      return false;
    }
    if (_initialized) ref.read(saveFailureProvider.notifier).clear();
    _store.createDailySnapshot();
    return true;
  }

  bool _persist(AppState next, {bool overrideQuarantine = false}) {
    _clearScheduledPersist();
    final ok = _store.save(
      next.toDocument(),
      overrideQuarantine: overrideQuarantine,
    );
    if (!ok) {
      final quarantined = _store.isQuarantined;
      _reportSaveFailure(
        quarantined: quarantined,
        message: quarantined
            ? '存档损坏，当前为只读。请先导入一份备份。'
            : '保存失败，本次改动仅在内存中。请检查存储空间后重试。',
      );
      debugPrint('[my-hours] 本地存储写入失败；本次改动仅在内存中生效');
    } else {
      if (_initialized) ref.read(saveFailureProvider.notifier).clear();
      // 每天最多留一份；空数据由存储层跳过。
      _store.createDailySnapshot();
    }
    return ok;
  }

  void _reportSaveFailure({
    required bool quarantined,
    required String message,
  }) {
    final failure = SaveFailure(
      message: message,
      quarantined: quarantined,
      at: DateTime.now(),
    );
    if (!_initialized) {
      _pendingSaveFailure = failure;
      return;
    }
    ref
        .read(saveFailureProvider.notifier)
        .report(quarantined: failure.quarantined, message: failure.message);
  }

  void _flushPendingSaveFailure() {
    final pending = _pendingSaveFailure;
    if (pending == null) return;
    _pendingSaveFailure = null;
    Future.microtask(() {
      if (!ref.mounted) return;
      ref
          .read(saveFailureProvider.notifier)
          .report(quarantined: pending.quarantined, message: pending.message);
    });
  }

  bool get canWrite => !_store.isQuarantined;

  /// 隔离态下不执行任何普通写操作。返回 true 表示本次调用已被拦截。
  bool _writeBlocked() {
    if (canWrite) return false;
    _reportSaveFailure(
      quarantined: true,
      message: '存档损坏，当前为只读。请到「我的 → 数据与备份」导入备份。',
    );
    return true;
  }

  /// 用户从常驻失败条点击「重试」时，把当前内存状态再落盘一次。
  Future<bool> retrySave() {
    if (_store.isQuarantined) {
      _writeBlocked();
      return Future.value(false);
    }
    _clearScheduledPersist();
    return _persistAsync(state);
  }

  // ---- 记工 ----

  void saveDay(
    String date,
    double hours,
    String remark, {
    String? workId,
    double? rate,
    double? fixedPay,
    bool settled = false,
  }) {
    if (_writeBlocked()) return;
    var record = WorkDayRecord(
      date: date,
      hours: roundMoney(hours),
      remark: remark,
    );
    final normalizedWorkId = workId?.trim();
    if (normalizedWorkId != null &&
        normalizedWorkId.isNotEmpty &&
        normalizedWorkId != defaultWorkId) {
      record = record.copyWith(workId: normalizedWorkId);
    }
    if (rate != null && rate.isFinite && rate > 0 && rate <= maxHourlyRate) {
      record = record.copyWith(rate: roundMoney(rate));
    }
    // 0 与「未设置」同义：计钱口径是 fixedPay > 0。若把 0 存进来，这一条
    // 会改按「工时 × 时薪」计钱，用户填「0 元」反而全额入账。
    if (fixedPay != null &&
        fixedPay.isFinite &&
        fixedPay > 0 &&
        fixedPay <= maxFixedPay) {
      record = record.copyWith(fixedPay: roundMoney(fixedPay));
    }
    // 结算标记也要过工资口径：0 元日没有可结算金额，任何入口
    // （日编辑器、删除撤销恢复）都不该写出 settled=true 的脏记录。
    if (settled && recordPay(record, state.workProfiles) > 0) {
      record = record.copyWith(settled: true);
    }

    final nextRecords = dedupeRecords([
      for (final item in state.records)
        if (item.date != date) item,
      record,
    ]);
    // 旧版「同时记收入」遗留的关联收入必须在保存时清掉：它不看结算态，
    // 否则未结算/工资为 0 的那天会同时留着旧收入与（之后的）工资账目。
    final nextEntries = kHoursOnly
        ? state.entries
        : dropLegacyLinkedIncomeForDate(
            syncWageEntryForDate(
              nextRecords,
              state.entries,
              state.workProfiles,
              date,
            ),
            date,
          );
    final next = state.copyWith(records: nextRecords, entries: nextEntries);
    _schedulePersist(next);
    state = next;
  }

  /// 删除某天记录，返回被删除的系统工资账目（供撤销恢复）。
  LedgerEntry? deleteDay(String date) {
    if (_writeBlocked()) return null;
    final nextRecords = [
      for (final record in state.records)
        if (record.date != date) record,
    ];
    LedgerEntry? removed;
    for (final entry in state.entries) {
      if (isWageEntryForDate(entry, date)) {
        removed = entry;
        break;
      }
    }
    final nextEntries = kHoursOnly
        ? state.entries
        : syncWageEntryForDate(
            nextRecords,
            state.entries,
            state.workProfiles,
            date,
          );
    final next = state.copyWith(records: nextRecords, entries: nextEntries);
    _schedulePersist(next);
    state = next;
    return removed;
  }

  /// 结算瞬间把有效时薪固化成快照。
  ///
  /// 不固化的话，「已结算」记录的金额只靠「当前时薪」推导：之后改时薪、
  /// 删工作都会让 `recordPay` 变，而 `syncWageEntries` 不更新既有账目金额，
  /// 工资面板与账本收入就永久分叉。固化后两边都锁在结算那一刻的价上。
  WorkDayRecord _pinRate(WorkDayRecord record) {
    if (record.fixedPay != null) return record;
    final existing = record.rate;
    if (existing != null && existing > 0) return record;
    final rate = effectiveRate(record, state.workProfiles);
    return rate > 0 ? record.copyWith(rate: rate) : record;
  }

  /// 撤销结算时撤销自动固化的时薪快照。
  ///
  /// 结算瞬间会把当时的工作时薪写进 `record.rate` 锁定金额；撤销结算后
  /// 这条记录回到「未结算」，理应重新跟随工作当前时薪，否则以后改时薪
  /// 它不会跟着变。若快照与工作当前时薪不同（改价时主动固化的旧价，或
  /// 用户手填），则保留。
  WorkDayRecord _unpinRate(WorkDayRecord record) {
    if (record.fixedPay != null) return record;
    final rate = record.rate;
    if (rate == null || rate <= 0) return record;
    final currentRate =
        getWorkById(state.workProfiles, record.workId ?? defaultWorkId)
            ?.hourlyRate ??
        0;
    if (currentRate > 0 && (rate - currentRate).abs() <= decimalTolerance) {
      return record.copyWith(clearRate: true);
    }
    return record;
  }

  /// 标记某天结算状态，返回是否真的改了。
  ///
  /// 工资为 0 的一天没有可结算金额：正向标记直接拒绝，避免出现
  /// 「已结算但 0 元」这种与工资面板口径矛盾的脏状态（面板按 `pay <= 0`
  /// 过滤，撤销也覆盖不到它）。反向取消始终允许，用来清历史脏标记。
  bool setRecordSettled(String date, bool settled) {
    if (_writeBlocked()) return false;
    final target = getRecordByDate(state.records, date);
    if (target == null) return false;
    if (settled && recordPay(target, state.workProfiles) <= 0) return false;
    if (target.settled == settled) return false;

    final nextRecords = dedupeRecords([
      for (final record in state.records)
        if (record.date == date)
          settled
              ? _pinRate(record).copyWith(settled: true)
              : _unpinRate(record).copyWith(settled: false)
        else
          record,
    ]);
    final nextEntries = kHoursOnly
        ? state.entries
        : syncWageEntryForDate(
            nextRecords,
            state.entries,
            state.workProfiles,
            date,
          );
    final next = state.copyWith(records: nextRecords, entries: nextEntries);
    _schedulePersist(next);
    state = next;
    return true;
  }

  /// 整月结算 / 撤销结算。
  ///
  /// 跳过 `pay <= 0` 的记录（没有可结算金额），并顺手清掉它们身上可能
  /// 残留的历史 `settled` 标记——否则这类记录永远既不在待结算里，
  /// 也无法被批量撤销命中。
  void settleMonth(String yearMonth, bool settled) {
    if (_writeBlocked()) return;
    final prefix = '$yearMonth-';
    final nextRecords = dedupeRecords([
      for (final record in state.records)
        if (!record.date.startsWith(prefix))
          record
        else if (recordPay(record, state.workProfiles) <= 0)
          record.settled ? _unpinRate(record).copyWith(settled: false) : record
        else
          settled
              ? _pinRate(record).copyWith(settled: true)
              : _unpinRate(record).copyWith(settled: false),
    ]);

    final nextEntries = kHoursOnly
        ? state.entries
        : syncWageEntries(nextRecords, state.entries, state.workProfiles);
    final next = state.copyWith(records: nextRecords, entries: nextEntries);
    _schedulePersist(next);
    state = next;
  }

  // ---- 记账 ----

  void saveLedgerEntry(LedgerEntry entry) {
    if (_writeBlocked()) return;
    final nextEntries = dedupeLedgerEntries([
      for (final item in state.entries)
        if (item.id != entry.id) item,
      entry,
    ]);
    final next = state.copyWith(entries: nextEntries);
    _schedulePersist(next);
    state = next;
  }

  /// 删除一条账目，返回被删除的条目（供撤销）。
  LedgerEntry? deleteLedgerEntry(String id) {
    if (_writeBlocked()) return null;
    LedgerEntry? removed;
    for (final entry in state.entries) {
      if (entry.id == id) {
        removed = entry;
        break;
      }
    }
    final nextEntries = [
      for (final entry in state.entries)
        if (entry.id != id) entry,
    ];
    final next = state.copyWith(entries: nextEntries);
    _schedulePersist(next);
    state = next;
    return removed;
  }

  // ---- 分类 ----

  bool addCustomCategory(LedgerType type, String name) {
    if (_writeBlocked()) return false;
    final trimmed = name.trim();
    final normalized = trimmed.length <= maxCategoryNameLength
        ? trimmed
        : trimmed.substring(0, maxCategoryNameLength);
    if (normalized.isEmpty) return false;
    if (defaultCategoriesOf(type).contains(normalized)) return false;
    final duplicate = state.customCategories.any(
      (category) => category.type == type && category.name == normalized,
    );
    if (duplicate) return false;

    final nextCategories = dedupeLedgerCategories([
      ...state.customCategories,
      CustomLedgerCategory(
        id: createId('category'),
        type: type,
        name: normalized,
      ),
    ]);
    final next = state.copyWith(customCategories: nextCategories);
    _schedulePersist(next);
    state = next;
    return true;
  }

  bool deleteCustomCategory(String id) {
    if (_writeBlocked()) return false;
    CustomLedgerCategory? target;
    for (final category in state.customCategories) {
      if (category.id == id) {
        target = category;
        break;
      }
    }
    if (target == null) return false;
    if (isLedgerCategoryInUse(state.entries, target.type, target.name)) {
      return false;
    }
    final nextCategories = [
      for (final category in state.customCategories)
        if (category.id != id) category,
    ];
    final next = state.copyWith(customCategories: nextCategories);
    _schedulePersist(next);
    state = next;
    return true;
  }

  // ---- 工作 ----

  /// 保存（新增或覆写）一份工作，返回是否成功。
  ///
  /// 改时薪时先把**旧时薪固化**到该工作下「已结算且没有快照」的记录上：
  /// 这些记录已经按旧价付过钱，工资与账目都不该随新价漂移（面板文案
  /// 「之后改时薪不影响历史工资」由此成立）。未结算记录不固化，
  /// 它们还没付钱，理应跟随新时薪重算。
  bool saveWorkProfile(WorkProfile profile) {
    if (_writeBlocked()) return false;
    final trimmed = profile.name.trim();
    final normalizedName = trimmed.length <= maxWorkNameLength
        ? trimmed
        : trimmed.substring(0, maxWorkNameLength);
    if (normalizedName.isEmpty) return false;
    final normalizedKey = normalizedName.toLowerCase();
    final duplicate = state.workProfiles.any(
      (item) =>
          item.id != profile.id && item.name.toLowerCase() == normalizedKey,
    );
    if (duplicate) return false;

    final previous = getWorkById(state.workProfiles, profile.id);
    final previousRate = previous?.hourlyRate ?? 0;
    final rateChanged =
        previous != null &&
        previousRate > 0 &&
        (previousRate - profile.hourlyRate).abs() > decimalTolerance;

    final nextRecords = rateChanged
        ? dedupeRecords([
            for (final record in state.records)
              if ((record.workId ?? defaultWorkId) == profile.id &&
                  record.rate == null &&
                  record.settled)
                record.copyWith(rate: previousRate)
              else
                record,
          ])
        : state.records;

    final nextProfiles = ensureDefaultWorkProfile(
      dedupeWorkProfiles([
        for (final item in state.workProfiles)
          if (item.id == profile.id)
            profile.copyWith(name: normalizedName)
          else
            item,
        if (previous == null) profile.copyWith(name: normalizedName),
      ]),
    );
    final next = state.copyWith(
      records: nextRecords,
      workProfiles: nextProfiles,
    );
    _schedulePersist(next);
    state = next;
    return true;
  }

  void deleteWorkProfile(String id) {
    if (_writeBlocked()) return;
    if (id == defaultWorkId) return;
    final previousRate = getWorkById(state.workProfiles, id)?.hourlyRate ?? 0;
    // 关联记录归回默认工作；同时把旧价固化到「已结算且无快照」的记录上，
    // 否则归回默认工作后 recordPay 会按默认时薪重算，已结算金额当场漂移。
    final nextRecords = dedupeRecords([
      for (final record in state.records)
        if (record.workId != id)
          record
        else
          record.copyWith(
            clearWorkId: true,
            rate: (previousRate > 0 && record.rate == null && record.settled)
                ? previousRate
                : null,
          ),
    ]);
    final nextProfiles = ensureDefaultWorkProfile([
      for (final profile in state.workProfiles)
        if (profile.id != id) profile,
    ]);
    final next = state.copyWith(
      records: nextRecords,
      workProfiles: nextProfiles,
    );
    _schedulePersist(next);
    state = next;
  }

  // ---- 预算 / 全局 ----

  void saveBudgetTargets(BudgetTargets targets) {
    if (_writeBlocked()) return;
    final normalized = normalizeBudgetTargets(targets.toJson());
    final next = state.copyWith(budgetTargets: normalized);
    _schedulePersist(next);
    state = next;
  }

  bool clearAll() {
    _store.clear();
    ref.read(storageRevisionProvider.notifier).bump();
    final next = AppState.empty.copyWith(
      workProfiles: ensureDefaultWorkProfile(const []),
    );
    final ok = _persist(next);
    state = next;
    return ok;
  }

  /// 导入备份（调用方已通过 `parseBackupText` 严格校验），返回是否落盘成功。
  ///
  /// 覆盖前先把现有 main/.bak/.bak1 按时间戳各留一份：导入不可逆，
  /// 选错文件时这是唯一的回头路。隔离态下导入是唯一恢复通道，
  /// 因此允许写入全新内容（但仍不会轮转那三份坏文件）。
  bool replaceAll(ParsedBackupData data) {
    _store.preserveSnapshot(snapshotStamp());
    final next = resolveImportedState(data);
    final ok = _persist(next, overrideQuarantine: true);
    state = next;
    ref.read(storageRevisionProvider.notifier).bump();
    return ok;
  }
}

/// 快照文件名用的时间戳（避免 `:` 等 Windows 非法字符）。
String snapshotStamp() {
  final now = DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
}

/// 由备份内容推导导入后的终态。
///
/// `replaceAll` 与导入对账共用它，避免两处各写一套归一化逻辑而漂移：
/// 对账基准必须是**预期终态**，不是备份原文——否则启动对账补上的
/// 工资账目会把正确结果判成「不一致」。
AppState resolveImportedState(ParsedBackupData data) {
  final nextRecords = dedupeRecords(data.records);
  final nextCategories = dedupeLedgerCategories(data.customCategories);
  final nextProfiles = ensureDefaultWorkProfile(
    dedupeWorkProfiles(data.workProfiles),
  );
  final nextBudget = normalizeBudgetTargets(data.budgetTargets.toJson());
  final nextEntries = kHoursOnly
      ? dedupeLedgerEntries(data.entries)
      : syncWageEntries(
          nextRecords,
          dedupeLedgerEntries(data.entries),
          nextProfiles,
        );

  return AppState(
    records: nextRecords,
    entries: nextEntries,
    customCategories: nextCategories,
    workProfiles: nextProfiles,
    budgetTargets: nextBudget,
  );
}

// ---- 派生 provider ----

final recordsProvider = Provider<List<WorkDayRecord>>(
  (ref) => ref.watch(appControllerProvider.select((s) => s.records)),
);

final recordsByDateProvider = Provider<Map<String, WorkDayRecord>>((ref) {
  final records = ref.watch(recordsProvider);
  return {for (final record in records) record.date: record};
});

/// 当前连续记录天数（含今日；若今日尚未记工则从昨日向前续算，避免清早断连焦虑）。
final currentStreakProvider = Provider<int>((ref) {
  final byDate = ref.watch(recordsByDateProvider);
  if (byDate.isEmpty) return 0;
  final now = DateTime.now();
  var cursor = DateTime(now.year, now.month, now.day);
  String isoOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  final todayRec = byDate[isoOf(cursor)];
  if (todayRec == null || todayRec.hours <= 0) {
    cursor = cursor.subtract(const Duration(days: 1));
  }
  var streak = 0;
  while (true) {
    final rec = byDate[isoOf(cursor)];
    if (rec == null || rec.hours <= 0) break;
    streak += 1;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
});

final entriesProvider = Provider<List<LedgerEntry>>(
  (ref) => ref.watch(appControllerProvider.select((s) => s.entries)),
);

final workProfilesProvider = Provider<List<WorkProfile>>(
  (ref) => ref.watch(appControllerProvider.select((s) => s.workProfiles)),
);

final budgetTargetsProvider = Provider<BudgetTargets>(
  (ref) => ref.watch(appControllerProvider.select((s) => s.budgetTargets)),
);

final customCategoriesProvider = Provider<List<CustomLedgerCategory>>(
  (ref) => ref.watch(appControllerProvider.select((s) => s.customCategories)),
);

/// 当前选中的月份（`YYYY-MM`），三个页面共享（修正旧版各页独立月份的割裂）。
class SelectedMonth extends Notifier<String> {
  @override
  String build() => _currentMonth();

  void setMonth(String value) => state = value;
}

final selectedMonthProvider = NotifierProvider<SelectedMonth, String>(
  SelectedMonth.new,
);

/// 当前月份的工时汇总。只在所选月份或工时列表变化时重算，
/// 账本、预算、分类等无关写入不会让首页统计重新计算。
final currentMonthWorkSummaryProvider = Provider<MonthSummary>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final records = ref.watch(appControllerProvider.select((s) => s.records));
  return getMonthSummary(records, month);
});

@immutable
class MonthWorkViewData {
  const MonthWorkViewData({
    required this.month,
    required this.dates,
    required this.workdays,
    required this.monthPay,
    required this.settlement,
    required this.monthDelta,
    required this.underpaidDays,
    required this.recordsByDate,
  });

  final String month;
  final List<MonthDay> dates;
  final int workdays;
  final double monthPay;
  final SettlementSummary settlement;
  final ({double delta, double percent})? monthDelta;
  final int underpaidDays;
  final Map<String, WorkDayRecord> recordsByDate;
}

@immutable
class MonthLedgerViewData {
  const MonthLedgerViewData({
    required this.month,
    required this.summary,
    required this.entriesByDate,
  });

  final String month;
  final LedgerMonthSummary summary;
  final Map<String, List<LedgerEntry>> entriesByDate;
}

/// 当前月工时页的派生视图数据：只在月份、记录或工种列表变化时重算，
/// 日历点选日期触发 `setState` 时 O(1) 复用，不再扫描全量记录。
final currentMonthWorkViewDataProvider = Provider<MonthWorkViewData>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final records = ref.watch(recordsProvider);
  final profiles = ref.watch(workProfilesProvider);
  final dates = getMonthDates(month);
  final parsed = parseMonthKey(month);
  final workdays = parsed == null
      ? 0
      : workdaysInMonth(parsed.year, parsed.month);
  final prefix = '$month-';
  final recordsByDate = <String, WorkDayRecord>{};
  var underpaidDays = 0;
  for (final record in records) {
    if (!record.date.startsWith(prefix)) continue;
    recordsByDate[record.date] = record;
    if (record.hours > 0 && recordPay(record, profiles) <= 0) {
      underpaidDays += 1;
    }
  }
  return MonthWorkViewData(
    month: month,
    dates: dates,
    workdays: workdays,
    monthPay: getMonthPay(records, month, profiles),
    settlement: getSettlementSummary(records, month, profiles),
    monthDelta: getMonthDelta(records, month),
    underpaidDays: underpaidDays,
    recordsByDate: recordsByDate,
  );
});

/// 当前月账本派生索引：只在月份或账目变化时重算。
final currentMonthLedgerViewDataProvider = Provider<MonthLedgerViewData>((ref) {
  final month = ref.watch(selectedMonthProvider);
  final entries = ref.watch(entriesProvider);
  final prefix = '$month-';
  final entriesByDate = <String, List<LedgerEntry>>{};
  for (final entry in entries) {
    if (!entry.date.startsWith(prefix)) continue;
    entriesByDate.putIfAbsent(entry.date, () => []).add(entry);
  }
  return MonthLedgerViewData(
    month: month,
    summary: getLedgerMonthSummary(entries, month),
    entriesByDate: entriesByDate,
  );
});

/// 仅账本页需要倒序流水。切换筛选、输入搜索词或显示撤销条时复用同一份月索引。
final currentMonthTimelineProvider = Provider<List<LedgerEntry>>((ref) {
  final month = ref.watch(currentMonthLedgerViewDataProvider);
  return sortLedgerEntriesNewestFirst(
    month.entriesByDate.values.expand((day) => day).toList(),
  );
});

String _currentMonth() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}';
}

@immutable
class YearStatsData {
  const YearStatsData({
    required this.year,
    required this.hoursTrend,
    required this.ledgerTrend,
    required this.summary,
    required this.workBreakdown,
    required this.totalWorkDays,
  });

  final int year;
  final List<MonthHoursPoint> hoursTrend;
  final List<MonthLedgerPoint> ledgerTrend;
  final YearSummary summary;
  final List<WorkBreakdownRow> workBreakdown;
  final int totalWorkDays;
}

/// 某年度统计页的派生汇总：只在记录、账目或工种变化时重算，
/// 切换分类收支标签等局部 UI 状态不再重复扫描全量记录。
final yearStatsProvider = Provider.family<YearStatsData, int>((ref, year) {
  final records = ref.watch(recordsProvider);
  final entries = ref.watch(entriesProvider);
  final profiles = ref.watch(workProfilesProvider);
  final hoursTrend = getYearHoursTrend(records, year, profiles);
  final ledgerTrend = getYearLedgerTrend(entries, year);
  final summary = getYearSummary(records, entries, year, profiles);
  final prefix = '$year-';
  final map = <String, WorkBreakdownRow>{};
  for (final record in records) {
    if (!record.date.startsWith(prefix)) continue;
    final pay = recordPay(record, profiles);
    if (record.hours <= 0 && pay <= 0) continue;
    final id = record.workId ?? defaultWorkId;
    final name = workNameOf(record, profiles);
    final existing = map[id];
    map[id] = WorkBreakdownRow(
      workId: id,
      name: name,
      hours: roundMoney((existing?.hours ?? 0) + record.hours),
      pay: roundMoney((existing?.pay ?? 0) + pay),
    );
  }
  final workBreakdown = map.values.toList()
    ..sort((a, b) => b.hours.compareTo(a.hours));
  final totalWorkDays = hoursTrend.fold<int>(
    0,
    (sum, point) => sum + point.workDays,
  );
  return YearStatsData(
    year: year,
    hoursTrend: hoursTrend,
    ledgerTrend: ledgerTrend,
    summary: summary,
    workBreakdown: workBreakdown,
    totalWorkDays: totalWorkDays,
  );
});

/// 年度成就实体卡的数据：全部在派生 provider 里聚合一次，卡片只负责绘制。
@immutable
class YearAchievementData {
  const YearAchievementData({
    required this.year,
    required this.totalHours,
    required this.totalPay,
    required this.workDays,
    required this.monthlyHours,
    required this.maxDailyHours,
    required this.maxDailyDate,
    required this.bestMonth,
    required this.bestMonthHours,
    required this.longestStreak,
  });

  final int year;
  final double totalHours;
  final double totalPay;
  final int workDays;

  /// 1–12 月的真实工时，用于卡面「时间指纹」蚀刻柱阵。
  final List<double> monthlyHours;
  final double maxDailyHours;
  final String maxDailyDate;
  final String bestMonth;
  final double bestMonthHours;
  final int longestStreak;

  double get dailyAverage => workDays <= 0 ? 0 : totalHours / workDays;

  /// 材质等级：0 雾面钛银 / 1 阳极钴蓝 / 2 拉丝香槟金 / 3 黑曜石黑金。
  int get tier {
    if (totalHours >= 1000) return 3;
    if (totalHours >= 500) return 2;
    if (totalHours >= 100) return 1;
    return 0;
  }

  /// 下一等级门槛；已是最高等级时返回 null。
  double? get nextTierHours => switch (tier) {
    0 => 100,
    1 => 500,
    2 => 1000,
    _ => null,
  };

  double get tierFloor => switch (tier) {
    1 => 100,
    2 => 500,
    3 => 1000,
    _ => 0,
  };

  double get tierProgress {
    final next = nextTierHours;
    if (next == null) return 1;
    final floor = tierFloor;
    return ((totalHours - floor) / (next - floor)).clamp(0.0, 1.0);
  }

  /// 按记录习惯自动生成的年度称号。
  String get title {
    if (longestStreak >= 21) return '时间建筑师';
    if (totalHours >= 1000) return '星夜赶路人';
    if (workDays >= 120) return '稳步耕耘者';
    if (totalHours >= 100) return '时间学徒';
    return '初入时页';
  }
}

final yearAchievementProvider = Provider.family<YearAchievementData, int>((
  ref,
  year,
) {
  final records = ref.watch(recordsProvider);
  final profiles = ref.watch(workProfilesProvider);
  final prefix = '$year-';
  final monthly = List<double>.filled(12, 0);
  final dates = <DateTime>[];
  var totalHours = 0.0;
  var totalPay = 0.0;
  var workDays = 0;
  var maxDailyHours = 0.0;
  var maxDailyDate = '';
  for (final record in records) {
    if (!record.date.startsWith(prefix) || record.hours <= 0) continue;
    final parsed = DateTime.tryParse(record.date);
    if (parsed != null) {
      monthly[parsed.month - 1] += record.hours;
      dates.add(DateTime(parsed.year, parsed.month, parsed.day));
    }
    totalHours += record.hours;
    totalPay += recordPay(record, profiles);
    workDays++;
    if (record.hours > maxDailyHours) {
      maxDailyHours = record.hours;
      maxDailyDate = record.date;
    }
  }
  dates.sort();
  var longestStreak = 0;
  var streak = 0;
  DateTime? previous;
  for (final date in dates) {
    if (previous != null && date.difference(previous).inDays == 1) {
      streak++;
    } else {
      streak = 1;
    }
    if (streak > longestStreak) longestStreak = streak;
    previous = date;
  }
  var bestMonth = '';
  var bestMonthHours = 0.0;
  for (var i = 0; i < 12; i++) {
    if (monthly[i] > bestMonthHours) {
      bestMonthHours = monthly[i];
      bestMonth = '$year-${(i + 1).toString().padLeft(2, '0')}';
    }
  }
  return YearAchievementData(
    year: year,
    totalHours: roundMoney(totalHours),
    totalPay: roundMoney(totalPay),
    workDays: workDays,
    monthlyHours: monthly,
    maxDailyHours: maxDailyHours,
    maxDailyDate: maxDailyDate,
    bestMonth: bestMonth,
    bestMonthHours: roundMoney(bestMonthHours),
    longestStreak: longestStreak,
  );
});
