import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/constants.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/data/records.dart';
import 'package:my_hours/state/app_controller.dart';

/// 可控存储：异步写入可被门闩挂起，现场备份可被强制失败。
class _ControllableStore extends LocalStore {
  _ControllableStore(super.directory);

  Completer<void>? gate;
  bool failPreserve = false;
  int saveAsyncCalls = 0;

  @override
  Future<bool> saveAsync(
    StoreDocument document, {
    bool overrideQuarantine = false,
  }) async {
    saveAsyncCalls++;
    final current = gate;
    if (current != null) await current.future;
    return super.saveAsync(document, overrideQuarantine: overrideQuarantine);
  }

  @override
  PreserveResult preserveSnapshotResult(String stamp) {
    if (failPreserve) {
      return const PreserveResult(saved: [], complete: false);
    }
    return super.preserveSnapshotResult(stamp);
  }
}

ParsedBackupData _backup({
  List<WorkDayRecord> records = const [],
  List<LedgerEntry> entries = const [],
  List<WorkProfile> profiles = const [
    WorkProfile(id: defaultWorkId, name: defaultWorkName, hourlyRate: 20),
  ],
}) => ParsedBackupData(
  records: records,
  entries: entries,
  customCategories: const [],
  workProfiles: profiles,
  budgetTargets: const BudgetTargets(),
);

void main() {
  late Directory dir;
  late _ControllableStore store;
  late ProviderContainer container;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('my_hours_persist_p0_');
    store = _ControllableStore(dir);
    container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(store)],
    );
    addTearDown(() {
      container.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  AppController ctrl() => container.read(appControllerProvider.notifier);
  AppState st() => container.read(appControllerProvider);
  SaveFailureController failures() =>
      container.read(saveFailureProvider.notifier);

  test('保存失败后 flush 不再误报成功；重试失败保留错误，恢复后重试成功并解除提示', () async {
    ctrl().saveDay('2026-08-15', 8, '重要记录');
    final obstacle = Directory('${store.mainFile.path}.tmp')..createSync();

    expect(await ctrl().flushPendingPersist(), isFalse);
    expect(container.read(saveFailureProvider), isNotNull);
    // 没有待写内容时，失败状态不能被当成成功。
    expect(await ctrl().flushPendingPersist(), isFalse);
    // 重试再次失败：错误提示不能提前清除，数据仍仅在内存中。
    expect(await ctrl().retrySave(), isFalse);
    expect(container.read(saveFailureProvider), isNotNull);
    expect(LocalStore(dir).load().status, LoadStatus.missing);

    obstacle.deleteSync();
    expect(await ctrl().retrySave(), isTrue);
    expect(container.read(saveFailureProvider), isNull);
    expect(await ctrl().flushPendingPersist(), isTrue);

    final saved = LocalStore(dir).load();
    expect(saved.status, LoadStatus.ok);
    expect(saved.document!.records.single.remark, '重要记录');
  });

  test('失败期间的连续编辑以最新状态为准，最新落盘成功后才清除错误', () async {
    ctrl().saveDay('2026-08-15', 1, '第一次');
    final obstacle = Directory('${store.mainFile.path}.tmp')..createSync();
    expect(await ctrl().flushPendingPersist(), isFalse);
    expect(container.read(saveFailureProvider), isNotNull);

    obstacle.deleteSync();
    ctrl().saveDay('2026-08-15', 2, '第二次');
    expect(await ctrl().flushPendingPersist(), isTrue);
    expect(container.read(saveFailureProvider), isNull);
    final saved = LocalStore(dir).load().document!;
    expect(saved.records.single.hours, 2);
    expect(saved.records.single.remark, '第二次');
  });

  test('连续点击重试只产生一次写盘，结果同时返回给所有等待者', () async {
    ctrl().saveDay('2026-08-15', 8, '防重复');
    final obstacle = Directory('${store.mainFile.path}.tmp')..createSync();
    expect(await ctrl().flushPendingPersist(), isFalse);
    obstacle.deleteSync();
    failures().clear();

    final before = store.saveAsyncCalls;
    store.gate = Completer<void>();
    final first = ctrl().retrySave();
    await Future<void>.delayed(Duration.zero);
    final second = ctrl().retrySave();
    final third = ctrl().retrySave();
    expect(identical(first, second), isTrue);
    expect(identical(first, third), isTrue);
    expect(store.saveAsyncCalls - before, 1);

    store.gate!.complete();
    store.gate = null;
    expect(await Future.wait([first, second, third]), everyElement(isTrue));
    expect(container.read(saveFailureProvider), isNull);
  });

  test('慢异步写入不会被随后的导入覆盖，导入后磁盘为最新数据', () async {
    ctrl().saveDay('2026-08-15', 1, '旧数据');
    store.gate = Completer<void>();
    final slow = ctrl().flushPendingPersist();
    await Future<void>.delayed(Duration.zero);
    expect(store.saveAsyncCalls, 1);

    final importing = ctrl().replaceAll(
      _backup(records: const [WorkDayRecord(date: '2026-08-16', hours: 3)]),
    );
    await Future<void>.delayed(Duration.zero);
    store.gate!.complete();
    store.gate = null;

    expect(await slow, isTrue);
    expect(await importing, isTrue);
    final disk = LocalStore(dir).load().document!;
    expect(disk.records, hasLength(1));
    expect(disk.records.single.date, '2026-08-16');
    expect(disk.records.single.hours, 3);
    // 现场备份里应保留导入前的旧数据，作为回头路。
    final preserved = dir
        .listSync()
        .whereType<File>()
        .where(
          (f) => f.path.contains('my-hours.main.') && f.path.endsWith('.json'),
        )
        .toList();
    expect(preserved, isNotEmpty);
    expect(preserved.first.readAsStringSync(), contains('旧数据'));
  });

  test('慢异步写入不会把已清空的数据重新写回来', () async {
    ctrl().saveDay('2026-08-15', 1, '将被清空');
    store.gate = Completer<void>();
    final slow = ctrl().flushPendingPersist();
    await Future<void>.delayed(Duration.zero);

    final clearing = ctrl().clearAll();
    await Future<void>.delayed(Duration.zero);
    store.gate!.complete();
    store.gate = null;

    expect(await slow, isTrue);
    expect(await clearing, isTrue);
    expect(st().records, isEmpty);
    final disk = LocalStore(dir).load();
    expect(disk.status, LoadStatus.ok);
    expect(disk.document!.records, isEmpty);
  });

  test('导入前现场备份失败时取消导入，内存与磁盘原数据均保持不变', () async {
    ctrl().saveDay('2026-08-15', 8, '当前数据');
    expect(await ctrl().flushPendingPersist(), isTrue);
    store.failPreserve = true;

    final ok = await ctrl().replaceAll(
      _backup(records: const [WorkDayRecord(date: '2026-08-16', hours: 2)]),
    );

    expect(ok, isFalse);
    expect(ctrl().lastOperationError, contains('现场备份失败'));
    expect(st().records.single.remark, '当前数据');
    final disk = LocalStore(dir).load().document!;
    expect(disk.records.single.date, '2026-08-15');
    expect(disk.records.single.remark, '当前数据');
    // 原数据完好时恢复正常状态，不应误报未保存。
    expect(await ctrl().flushPendingPersist(), isTrue);
  });

  test('导入成功后回读磁盘与内存一致', () async {
    final ok = await ctrl().replaceAll(
      _backup(
        records: const [WorkDayRecord(date: '2026-08-16', hours: 4)],
        entries: const [
          LedgerEntry(
            id: 'entry-1',
            date: '2026-08-16',
            type: LedgerType.expense,
            amount: 12.5,
            category: '餐饮',
          ),
        ],
      ),
    );
    expect(ok, isTrue);
    final disk = LocalStore(dir).load().document!;
    expect(disk.records.single.hours, 4);
    expect(disk.entries.single.amount, 12.5);
    expect(st().workProfiles.single.hourlyRate, 20);
  });

  test('清空数据后磁盘为合法空存档且自动快照/现场副本一并清理', () async {
    ctrl().saveDay('2026-08-15', 8, '待清空');
    expect(await ctrl().flushPendingPersist(), isTrue);
    store.createDailySnapshot(now: DateTime(2026, 8, 15));
    expect(store.listAutoSnapshots(), isNotEmpty);

    final cleared = await ctrl().clearAll();
    expect(cleared, isTrue);
    expect(st().records, isEmpty);
    expect(store.listAutoSnapshots(), isEmpty);
    final disk = LocalStore(dir).load();
    expect(disk.status, LoadStatus.ok);
    expect(disk.document!.records, isEmpty);
  });

  group('时薪快照统一口径', () {
    test('新建记录自动保存当前工作有效时薪快照', () async {
      await ctrl().replaceAll(_backup());
      ctrl().saveDay('2026-08-15', 8, '新建');
      expect(st().records.single.rate, 20);
      expect(recordPay(st().records.single, st().workProfiles), 160);
    });

    test('切换工作使用新工作的有效时薪，忽略旧快照值', () async {
      await ctrl().replaceAll(
        _backup(
          records: const [
            WorkDayRecord(
              date: '2026-08-15',
              hours: 8,
              workId: defaultWorkId,
              rate: 20,
            ),
          ],
          profiles: const [
            WorkProfile(id: defaultWorkId, name: '默认工作', hourlyRate: 20),
            WorkProfile(id: 'work-b', name: '兼职', hourlyRate: 50),
          ],
        ),
      );
      ctrl().saveDay('2026-08-15', 8, '', workId: 'work-b', rate: 20);
      final record = st().records.single;
      expect(record.workId, 'work-b');
      expect(record.rate, 50);
      expect(recordPay(record, st().workProfiles), 400);
    });

    test('编辑同一工作保留原时薪快照，不被新时薪覆盖', () async {
      await ctrl().replaceAll(
        _backup(
          records: const [
            WorkDayRecord(date: '2026-08-15', hours: 8, rate: 20),
          ],
          profiles: const [
            WorkProfile(id: defaultWorkId, name: '默认工作', hourlyRate: 35),
          ],
        ),
      );
      ctrl().saveDay('2026-08-15', 8, '改备注', rate: 35);
      final record = st().records.single;
      expect(record.rate, 20);
      expect(recordPay(record, st().workProfiles), 160);
    });

    test('历史无快照记录再次保存时补齐当前快照', () async {
      await ctrl().replaceAll(
        _backup(
          records: const [WorkDayRecord(date: '2026-08-15', hours: 8)],
          profiles: const [
            WorkProfile(id: defaultWorkId, name: '默认工作', hourlyRate: 25),
          ],
        ),
      );
      ctrl().saveDay('2026-08-15', 8, '');
      expect(st().records.single.rate, 25);
      expect(recordPay(st().records.single, st().workProfiles), 200);
    });

    test('固定日薪优先于时薪，同时仍记录时薪快照', () async {
      await ctrl().replaceAll(_backup());
      ctrl().saveDay('2026-08-15', 8, '', fixedPay: 300);
      final record = st().records.single;
      expect(record.fixedPay, 300);
      expect(record.rate, 20);
      expect(recordPay(record, st().workProfiles), 300);
    });

    test('工作未设置时薪时新记录不写入 0 或无效快照', () async {
      await ctrl().replaceAll(
        _backup(
          profiles: const [
            WorkProfile(id: defaultWorkId, name: '默认工作', hourlyRate: 0),
          ],
        ),
      );
      ctrl().saveDay('2026-08-15', 8, '');
      final record = st().records.single;
      expect(record.rate, isNull);
      expect(recordPay(record, st().workProfiles), 0);
    });
  });
}
