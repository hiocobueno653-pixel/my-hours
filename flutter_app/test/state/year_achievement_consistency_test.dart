import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/state/app_controller.dart';

/// 统计页「年度成就卡」与「年度汇总」必须同一口径：
/// - yearStatsProvider 走 lib/data/stats.dart 的 getYearSummary / getYearHoursTrend；
/// - yearAchievementProvider 在同一份记录上二次聚合。
/// 这里盯住两边的 totalHours / workDays / totalPay 不再各自漂移。
///
/// 已知口径差异（本测试记录、暂不改动 lib/data/ 与 provider，交产品拍板）：
/// yearAchievementProvider 对 hours <= 0 的记录整条跳过，
/// 而 getYearSummary 只按年份前缀累加 totalPay，不看工时，
/// 因此 hours == 0 且 fixedPay > 0 这类「只有日薪、没记工时」的记录
/// 会进 stats.summary.totalPay 却不进 achievement.totalPay。
void main() {
  late Directory directory;
  late ProviderContainer container;
  late AppController controller;

  setUp(() {
    directory = Directory.systemTemp.createTempSync(
      'my_hours_year_consistency_',
    );
    container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(directory))],
    );
    controller = container.read(appControllerProvider.notifier);
  });

  tearDown(() {
    container.dispose();
    directory.deleteSync(recursive: true);
  });

  void seedRecords(List<WorkDayRecord> records) {
    controller.replaceAll(
      ParsedBackupData(
        records: records,
        entries: const [],
        customCategories: const [],
        workProfiles: const [
          WorkProfile(id: 'work-default', name: '家教', hourlyRate: 20),
        ],
        budgetTargets: const BudgetTargets(),
      ),
    );
  }

  test('跨月工时记录：成就卡与年度汇总同口径', () {
    seedRecords(const [
      WorkDayRecord(date: '2026-01-05', hours: 2, rate: 10),
      WorkDayRecord(date: '2026-02-06', hours: 3, fixedPay: 45),
      WorkDayRecord(date: '2026-11-07', hours: 1.5, rate: 12),
      // 上一年 / 下一年的记录必须被两边一起排除
      WorkDayRecord(date: '2025-12-31', hours: 8, rate: 10),
      WorkDayRecord(date: '2027-01-01', hours: 4, rate: 10),
    ]);

    final stats = container.read(yearStatsProvider(2026));
    final achievement = container.read(yearAchievementProvider(2026));

    expect(stats.summary.totalHours, 6.5);
    expect(achievement.totalHours, stats.summary.totalHours);
    expect(achievement.workDays, stats.totalWorkDays);
    expect(achievement.workDays, 3);
    expect(achievement.totalPay, stats.summary.totalPay);
    expect(achievement.monthlyHours[0], 2);
    expect(achievement.monthlyHours[1], 3);
    expect(achievement.monthlyHours[10], 1.5);
  });

  test('0 工时无日薪记录：两边一致跳过，不影响任何口径', () {
    seedRecords(const [
      WorkDayRecord(date: '2026-03-01', hours: 4, rate: 10),
      WorkDayRecord(date: '2026-03-02', hours: 0),
    ]);

    final stats = container.read(yearStatsProvider(2026));
    final achievement = container.read(yearAchievementProvider(2026));

    expect(stats.summary.totalHours, 4);
    expect(achievement.totalHours, stats.summary.totalHours);
    expect(achievement.workDays, stats.totalWorkDays);
    expect(achievement.workDays, 1);
    expect(achievement.totalPay, stats.summary.totalPay);
  });

  test('hours == 0 且 fixedPay > 0：记录两边 totalPay 的口径差异', () {
    seedRecords(const [
      WorkDayRecord(date: '2026-04-01', hours: 5, rate: 10),
      WorkDayRecord(date: '2026-04-02', hours: 0, fixedPay: 200),
    ]);

    final stats = container.read(yearStatsProvider(2026));
    final achievement = container.read(yearAchievementProvider(2026));

    // 工时与出勤天数两边完全一致
    expect(stats.summary.totalHours, 5);
    expect(achievement.totalHours, stats.summary.totalHours);
    expect(achievement.workDays, stats.totalWorkDays);
    expect(achievement.workDays, 1);

    // 收入口径差异：stats 计入 0 工时记录的日薪，成就卡跳过。
    expect(stats.summary.totalPay, 250);
    expect(achievement.totalPay, 50);
    expect(
      achievement.totalPay,
      stats.summary.totalPay - 200,
      reason: '成就卡过滤 hours <= 0，年度汇总不过滤；差异恰为那条记录的 fixedPay。',
    );
  });
}
