import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/constants.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/data/records.dart';
import 'package:my_hours/state/app_controller.dart';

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
  late ProviderContainer container;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('my_hours_wage_');
    container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
    );
    addTearDown(() {
      container.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
  });

  AppController ctrl() => container.read(appControllerProvider.notifier);
  AppState st() => container.read(appControllerProvider);

  List<LedgerEntry> wageEntries() => [
    for (final entry in st().entries)
      if (entry.id == 'wage-2026-08-15') entry,
  ];

  test(
    '单日结算、编辑、撤销、删除与撤销恢复始终只有一条正确的工资账目',
    skip: kHoursOnly ? '只记工时变体不生成工资账目' : false,
    () async {
      await ctrl().replaceAll(
        _backup(
          records: const [WorkDayRecord(date: '2026-08-15', hours: 8)],
          entries: const [
            LedgerEntry(
              id: 'manual-income',
              date: '2026-08-15',
              type: LedgerType.income,
              amount: 88,
              category: '工资',
              remark: '手工收入',
            ),
          ],
        ),
      );
      // 结算前不会生成工资账目，手工收入保留。
      expect(wageEntries(), isEmpty);
      expect(st().entries.any((e) => e.id == 'manual-income'), isTrue);

      expect(ctrl().setRecordSettled('2026-08-15', true), isTrue);
      expect(wageEntries(), hasLength(1));
      expect(wageEntries().single.amount, 160);
      expect(st().records.single.rate, 20);
      expect(st().entries.any((e) => e.id == 'manual-income'), isTrue);

      // 重复结算幂等。
      expect(ctrl().setRecordSettled('2026-08-15', true), isFalse);
      expect(wageEntries(), hasLength(1));

      // 已结算后编辑工时：仍保留原时薪快照，账目金额同步更新且仍只有一条。
      ctrl().saveDay('2026-08-15', 10, '加班', settled: true);
      expect(wageEntries(), hasLength(1));
      expect(wageEntries().single.amount, 200);
      expect(st().records.single.rate, 20);

      // 撤销结算：工资账目移除，快照保留，手工收入不受影响。
      expect(ctrl().setRecordSettled('2026-08-15', false), isTrue);
      expect(wageEntries(), isEmpty);
      expect(st().records.single.rate, 20);
      expect(st().entries.any((e) => e.id == 'manual-income'), isTrue);

      // 重新结算并删除，撤销恢复后不双计。
      expect(ctrl().setRecordSettled('2026-08-15', true), isTrue);
      final removed = ctrl().deleteDay('2026-08-15');
      expect(removed, isNotNull);
      expect(removed!.id, 'wage-2026-08-15');
      expect(wageEntries(), isEmpty);
      expect(st().records, isEmpty);

      ctrl().saveDay(
        removed.date,
        10,
        '加班',
        workId: null,
        rate: 20,
        fixedPay: null,
        settled: true,
      );
      expect(wageEntries(), hasLength(1));
      expect(wageEntries().single.amount, 200);
      expect(st().entries.any((e) => e.id == 'manual-income'), isTrue);
    },
  );

  test(
    '整月结算重复执行幂等，撤销后无残留工资账目且快照不变',
    skip: kHoursOnly ? '只记工时变体不生成工资账目' : false,
    () async {
      await ctrl().replaceAll(
        _backup(
          records: const [
            WorkDayRecord(date: '2026-08-15', hours: 8),
            WorkDayRecord(date: '2026-08-16', hours: 4, fixedPay: 300),
            WorkDayRecord(date: '2026-08-17', hours: 0),
          ],
        ),
      );
      ctrl().settleMonth('2026-08', true);
      final first = st().entries;
      expect(
        first.where((e) => e.id.startsWith(wageEntryIdPrefix)),
        hasLength(2),
      );
      expect(first.firstWhere((e) => e.id == 'wage-2026-08-15').amount, 160);
      expect(first.firstWhere((e) => e.id == 'wage-2026-08-16').amount, 300);

      ctrl().settleMonth('2026-08', true);
      final second = st().entries;
      expect(
        second.where((e) => e.id.startsWith(wageEntryIdPrefix)),
        hasLength(2),
      );
      expect(second.length, first.length);

      ctrl().settleMonth('2026-08', false);
      expect(
        st().entries.where((e) => e.id.startsWith(wageEntryIdPrefix)),
        isEmpty,
      );
      expect(st().records.firstWhere((r) => r.date == '2026-08-15').rate, 20);
    },
  );

  test(
    '调薪后已结算记录与账本金额稳定，账本工资与已结算金额一致',
    skip: kHoursOnly ? '只记工时变体不生成工资账目' : false,
    () async {
      await ctrl().replaceAll(
        _backup(records: const [WorkDayRecord(date: '2026-08-15', hours: 8)]),
      );
      ctrl().setRecordSettled('2026-08-15', true);
      ctrl().saveWorkProfile(
        const WorkProfile(
          id: defaultWorkId,
          name: defaultWorkName,
          hourlyRate: 99,
        ),
      );
      expect(wageEntries().single.amount, 160);
      expect(recordPay(st().records.single, st().workProfiles), 160);
      // 未结算日期跟随新时薪；新建记录也使用新时薪快照。
      ctrl().saveDay('2026-08-18', 8, '');
      final newRecord = st().records.firstWhere((r) => r.date == '2026-08-18');
      expect(newRecord.rate, 99);
      ctrl().setRecordSettled('2026-08-18', true);
      expect(
        st().entries.firstWhere((e) => e.id == 'wage-2026-08-18').amount,
        792,
      );
    },
  );

  test(
    '启动自动对账幂等：重复重启不会重复生成工资账目',
    skip: kHoursOnly ? '只记工时变体不生成工资账目' : false,
    () async {
      final store = container.read(storeProvider);
      store.save(
        const StoreDocument(
          records: [
            WorkDayRecord(
              date: '2026-08-15',
              hours: 8,
              rate: 20,
              settled: true,
            ),
          ],
          entries: [],
          customCategories: [],
          workProfiles: [
            WorkProfile(
              id: defaultWorkId,
              name: defaultWorkName,
              hourlyRate: 20,
            ),
          ],
          budgetTargets: BudgetTargets(),
        ),
      );

      for (var i = 0; i < 3; i++) {
        final restarted = ProviderContainer(
          overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
        );
        final controller = restarted.read(appControllerProvider.notifier);
        await controller.flushPendingPersist();
        final entries = restarted.read(appControllerProvider).entries;
        expect(entries, hasLength(1));
        expect(entries.single.id, 'wage-2026-08-15');
        expect(entries.single.amount, 160);
        restarted.dispose();
      }
    },
  );

  test('纯工时变体不生成工资账目（完整版保持账本工资条目）', () async {
    await ctrl().replaceAll(
      _backup(records: const [WorkDayRecord(date: '2026-08-15', hours: 8)]),
    );
    ctrl().setRecordSettled('2026-08-15', true);
    final hasWage = st().entries.any((e) => e.id.startsWith(wageEntryIdPrefix));
    expect(hasWage, kHoursOnly ? isFalse : isTrue);
  });
}
