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
import '../core/calendar.dart';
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
  int _pendingVersion = 0;

  /// 每次内存状态变更递增；落盘请求携带自己对应的版本号，
  /// 只有「最新版本的落盘成功」才会清除错误提示与 dirty 标记，
  /// 避免旧任务的成功/失败覆盖新任务的结果。
  int _editVersion = 0;
  bool _dirty = false;
  bool _lastWriteOk = true;
  int _pendingOperations = 0;
  int _latestEnqueuedVersion = -1;

  /// 所有磁盘操作（普通合并写入、立即写入、导入、清空）共用的串行链。
  /// 任何新操作都必须排在前一个操作完全结束之后执行，防止旧异步写入
  /// 覆盖刚导入/刚清空的数据，也避免同步与异步路径共用同一个 tmp 文件。
  Future<bool> _saveTail = Future<bool>.value(true);

  String? _lastOperationError;

  /// 最近一次导入/清空/恢复未成功时的可展示原因（成功或普通编辑后清空）。
  String? get lastOperationError => _lastOperationError;

  /// 当前内存状态快照（供界面在异步写入后核对结果，避免异步间隙访问失效 ref）。
  AppState get currentState => state;

  @override
  AppState build() {
    ref.onDispose(() {
      _persistTimer?.cancel();
      _persistTimer = null;
      _pendingPersist = null;
      _pendingVersion = 0;
    });
    _initialized = false;
    _editVersion = 0;
    _pendingVersion = 0;
    _dirty = false;
    _lastWriteOk = true;
    _latestEnqueuedVersion = -1;
    _lastOperationError = null;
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
        _dirty = true;
        Future.microtask(() {
          // 若此时已有新编辑或导入，保存的新状态已包含对账结果。
          if (ref.mounted &&
              identical(this.state, repaired) &&
              _editVersion == 0 &&
              _pendingPersist == null) {
            unawaited(_enqueuePersist(repaired, 0));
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
    _pendingVersion = 0;
  }

  /// 普通编辑走 300ms 合并写盘：连续点击只写最后一次，避免每一下都做
  /// JSON 序列化与文件轮转；序列化与落盘整体在后台 isolate 串行执行。
  /// 导入/清空/重试仍使用立即落盘。
  void _schedulePersist(AppState next) {
    _editVersion += 1;
    _dirty = true;
    _lastOperationError = null;
    _pendingPersist = next;
    _pendingVersion = _editVersion;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 300), () {
      _persistTimer = null;
      final pending = _pendingPersist;
      final version = _pendingVersion;
      _pendingPersist = null;
      _pendingVersion = 0;
      if (pending != null) unawaited(_enqueuePersist(pending, version));
    });
  }

  /// 把尚未合并的编辑立刻交给统一写队列，并等待直到最新状态落盘完成。
  ///
  /// 没有待写内容时不再假装成功：只有在途写入也结束、且没有未落盘改动时
  /// 才返回 true。失败后的重试走 [retrySave]，避免重复点击叠加多次写入。
  Future<bool> flushPendingPersist({bool waitForInFlight = false}) async {
    if (_pendingPersist == null && !waitForInFlight) {
      // 没有待写内容：不阻塞在后台 isolate 上（界面退后台钩子与 Widget 测试
      // 都不应被迫等待在途任务），但必须如实反映已知的失败状态。
      return _lastWriteOk;
    }
    for (var round = 0; round < 64; round++) {
      final pending = _pendingPersist;
      if (pending != null) {
        final version = _pendingVersion;
        _clearScheduledPersist();
        unawaited(_enqueuePersist(pending, version));
      }
      final tail = _saveTail;
      await tail;
      if (_pendingPersist == null && identical(tail, _saveTail)) break;
    }
    return !_dirty && _lastWriteOk;
  }

  Future<bool> _enqueuePersist(
    AppState snapshot,
    int version, {
    bool overrideQuarantine = false,
  }) {
    if (version > _latestEnqueuedVersion) _latestEnqueuedVersion = version;
    return _enqueueOperation(
      () => _writeDocument(
        snapshot,
        version,
        overrideQuarantine: overrideQuarantine,
      ),
    );
  }

  Future<bool> _enqueueOperation(Future<bool> Function() action) {
    _pendingOperations += 1;
    final prior = _saveTail;
    final completer = Completer<bool>();
    unawaited(
      prior.then((_) async {
        var ok = false;
        try {
          ok = await action();
        } on Object {
          ok = false;
        }
        if (!completer.isCompleted) completer.complete(ok);
        _pendingOperations -= 1;
      }),
    );
    _saveTail = completer.future;
    return completer.future;
  }

  /// 异步落盘：走后台 isolate 串行写队列，UI 线程不做 JSON 编码与文件轮转。
  Future<bool> _writeDocument(
    AppState next,
    int version, {
    bool overrideQuarantine = false,
  }) async {
    bool ok;
    try {
      ok = await _store.saveAsync(
        next.toDocument(),
        overrideQuarantine: overrideQuarantine,
      );
    } on Object {
      ok = false;
    }
    if (ok) _store.createDailySnapshot();
    return _applyWriteOutcome(ok, version);
  }

  bool _applyWriteOutcome(bool ok, int version) {
    _lastWriteOk = ok;
    if (ok) {
      if (version >= _editVersion && _pendingPersist == null) {
        _dirty = false;
      }
      if (ref.mounted && _initialized && !_dirty) {
        ref.read(saveFailureProvider.notifier).clear();
      }
      return true;
    }
    _dirty = true;
    if (ref.mounted) {
      final quarantined = _store.isQuarantined;
      _reportSaveFailure(
        quarantined: quarantined,
        message: quarantined
            ? '存档损坏，当前为只读。请先导入一份备份。'
            : '保存失败，本次改动仅在内存中。请检查存储空间后重试。',
      );
      debugPrint('[my-hours] 本地存储写入失败；本次改动仅在内存中生效');
    }
    return false;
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
    if (!ref.mounted) return;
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
  ///
  /// 始终针对最新的 [state]；如果同一版本已有写入在途，直接复用它，
  /// 连点重试不会叠加多次写盘。失败时错误条保持显示，成功后才解除。
  Future<bool> retrySave() {
    if (_store.isQuarantined) {
      _writeBlocked();
      return Future.value(false);
    }
    if (_pendingPersist != null) return flushPendingPersist();
    if (_pendingOperations > 0 && _latestEnqueuedVersion >= _editVersion) {
      return _saveTail;
    }
    _dirty = true;
    _lastOperationError = null;
    return _enqueuePersist(state, _editVersion);
  }

  // ---- 记工 ----

  /// 当前工作的有效时薪（0 视为未设置，返回 null）。
  double? _profileRateOf(String? workId) {
    final profile = getWorkById(state.workProfiles, workId ?? defaultWorkId);
    final rate = profile?.hourlyRate ?? 0;
    return rate > 0 ? roundMoney(rate) : null;
  }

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
    final existing = getRecordByDate(state.records, date);
    final safeHours = roundMoney(
      hours.isFinite ? hours.clamp(0.0, maxDailyHours).toDouble() : 0.0,
    );
    final safeRemark = remark.length <= maxRemarkLength
        ? remark
        : remark.substring(0, maxRemarkLength);
    var record = WorkDayRecord(
      date: date,
      hours: safeHours,
      remark: safeRemark,
    );
    final normalizedWorkId = workId?.trim();
    if (normalizedWorkId != null &&
        normalizedWorkId.isNotEmpty &&
        normalizedWorkId != defaultWorkId) {
      record = record.copyWith(workId: normalizedWorkId);
    }
    final targetWorkId = record.workId ?? defaultWorkId;
    final existingWorkId = existing?.workId ?? defaultWorkId;
    final sameWork = existing != null && existingWorkId == targetWorkId;
    final providedRate =
        rate != null && rate.isFinite && rate > 0 && rate <= maxHourlyRate
        ? roundMoney(rate)
        : null;
    final existingRate = existing?.rate;
    // 统一时薪快照口径（所有记工入口共用）：
    // - 同一工作的已有快照保留原值，编辑不会改动历史单价；
    // - 新建、切换工作、或历史无快照记录被再次保存时，固化该工作的
    //   当前有效时薪（优先读取工作档案，其次采用调用方给出的有效值）。
    final double? resolvedRate;
    if (sameWork && existingRate != null && existingRate > 0) {
      resolvedRate = existingRate;
    } else {
      // 新建、切换工作或历史无快照记录再次保存：固化目标工作当前有效时薪；
      // 工作未设置时薪时回退调用方给出的有效值（例如手动指定时薪的旧数据）。
      resolvedRate = _profileRateOf(targetWorkId) ?? providedRate;
    }
    if (resolvedRate != null) {
      record = record.copyWith(rate: resolvedRate);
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
              : record.copyWith(settled: false)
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
          record.settled ? record.copyWith(settled: false) : record
        else
          settled
              ? _pinRate(record).copyWith(settled: true)
              : record.copyWith(settled: false),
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
          if (item.id != profile.id) item,
        profile.copyWith(name: normalizedName),
      ]),
    );
    final nextEntries = kHoursOnly
        ? state.entries
        : syncWageEntries(nextRecords, state.entries, nextProfiles);
    final next = state.copyWith(
      records: nextRecords,
      entries: nextEntries,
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
    final nextEntries = kHoursOnly
        ? state.entries
        : syncWageEntries(nextRecords, state.entries, nextProfiles);
    final next = state.copyWith(
      records: nextRecords,
      entries: nextEntries,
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

  /// 清空全部本地数据并写入一份空存档。
  ///
  /// 与普通保存走同一条串行链：先等之前的异步写入全部完成，再清理文件，
  /// 避免在途的旧编辑写入把已清空的数据重新写回来。
  Future<bool> clearAll() {
    final hadPending = _pendingPersist != null;
    _clearScheduledPersist();
    _editVersion += 1;
    _dirty = true;
    final version = _editVersion;
    _lastOperationError = null;
    final next = AppState.empty.copyWith(
      workProfiles: ensureDefaultWorkProfile(const []),
    );
    state = next;

    Future<bool> perform({required bool asyncWrite}) async {
      _store.clear();
      if (asyncWrite) {
        final ok = await _store.saveAsync(next.toDocument());
        if (ok) _store.createDailySnapshot();
        return _applyWriteOutcome(ok, version);
      }
      final ok = _store.save(next.toDocument());
      if (ok) _store.createDailySnapshot();
      return _applyWriteOutcome(ok, version);
    }

    Future<bool> finish(Future<bool> future) => future.then((ok) {
      if (!ok) {
        _lastOperationError = '本地文件已清空，但新存档写入失败，请重试';
      }
      if (ref.mounted) ref.read(storageRevisionProvider.notifier).bump();
      return ok;
    });

    if (_pendingOperations == 0) {
      // 无在途写入：保持原同步体验，立即清盘并落新档。
      return finish(perform(asyncWrite: false));
    }
    // 有在途写入：排队到它们之后，防止旧数据覆盖清空结果。
    if (hadPending) _dirty = true;
    return finish(_enqueueOperation(() => perform(asyncWrite: true)));
  }

  /// 导入备份（调用方已通过 `parseBackupText` 严格校验），返回是否落盘成功。
  ///
  /// 覆盖前先把现有 main/.bak/.bak1 按时间戳各留一份：导入不可逆，
  /// 选错文件时这是唯一的回头路。现场备份失败时取消导入、原数据不动。
  /// 隔离态下导入是唯一恢复通道，因此允许写入全新内容（但仍不会轮转
  /// 那三份坏文件）。
  Future<bool> replaceAll(ParsedBackupData data) {
    final previous = state;
    final next = resolveImportedState(data);
    final hadPending = _pendingPersist != null;
    final wasDirty = _dirty;
    final wasLastWriteOk = _lastWriteOk;
    _clearScheduledPersist();
    _editVersion += 1;
    _dirty = true;
    final version = _editVersion;
    _lastOperationError = null;
    state = next;

    bool restoreOnPreserveFailure() {
      if (identical(state, next) && _editVersion == version) {
        state = previous;
        _dirty = wasDirty;
        _lastWriteOk = wasLastWriteOk;
        if (hadPending) _schedulePersist(previous);
      }
      _lastOperationError = '导入前现场备份失败，已取消导入，当前数据未改动。';
      return false;
    }

    Future<bool> perform({required bool asyncWrite}) async {
      // 若有尚未合并写盘的编辑，先尽力把它写下去，让现场副本包含最新有效数据。
      if (hadPending) {
        try {
          _store.save(previous.toDocument());
        } on Object {
          // 现场备份流程会继续判断是否需要中止导入。
        }
      }
      final preserve = _store.preserveSnapshotResult(snapshotStamp());
      if (!preserve.complete) return restoreOnPreserveFailure();
      if (asyncWrite) {
        final ok = await _writeDocument(
          next,
          version,
          overrideQuarantine: true,
        );
        if (!ok) {
          _lastOperationError = '数据已载入但写入本地失败（仅本次运行有效），请检查存储空间后重试';
        }
        return ok;
      }
      final ok = _store.save(next.toDocument(), overrideQuarantine: true);
      if (ok) _store.createDailySnapshot();
      final applied = _applyWriteOutcome(ok, version);
      if (!applied) {
        _lastOperationError = '数据已载入但写入本地失败（仅本次运行有效），请检查存储空间后重试';
      }
      return applied;
    }

    Future<bool> finish(Future<bool> future) => future.then((ok) {
      if (ref.mounted) ref.read(storageRevisionProvider.notifier).bump();
      return ok;
    });

    if (_pendingOperations == 0) {
      return finish(perform(asyncWrite: false));
    }
    return finish(_enqueueOperation(() => perform(asyncWrite: true)));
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
