import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/constants.dart';
import 'package:my_hours/data/dates.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/data/records.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/state/timer_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(ProviderContainer, Directory, AppSettings)> _pumpMonth(
  WidgetTester tester, {
  String? timerSnapshot,
}) async {
  final timerActive = timerSnapshot != null;
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  if (timerSnapshot != null) {
    await settings.setTimerSnapshot(timerSnapshot);
  }
  final dir = Directory.systemTemp.createTempSync('my_hours_timer_work_');
  final container = ProviderContainer(
    overrides: [
      storeProvider.overrideWithValue(LocalStore(dir)),
      settingsProvider.overrideWithValue(settings),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(settings.dispose);
  addTearDown(() {
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on FileSystemException {
      // 后台 isolate 收尾写盘时可能短暂锁住临时目录。
    }
  });
  final controller = container.read(appControllerProvider.notifier);
  controller.saveWorkProfile(
    const WorkProfile(id: defaultWorkId, name: '工地', hourlyRate: 30),
  );
  controller.saveWorkProfile(
    const WorkProfile(id: 'w2', name: '家教', hourlyRate: 90),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        home: const Scaffold(body: MonthView()),
      ),
    ),
  );
  if (timerActive) {
    // 运行中的计时状态点有循环脉冲动画，不能等所有动画静止。
    await tester.pump(const Duration(milliseconds: 600));
  } else {
    await tester.pumpAndSettle();
  }
  return (container, dir, settings);
}

void main() {
  testWidgets(
    '开始计时前可在今日卡切换归属工作，并写入计时状态',
    skip: kHoursOnly,
    (tester) async {
    final (container, _, _) = await _pumpMonth(tester);
    expect(find.text('工地 · ¥30/时'), findsOneWidget);

    await tester.tap(find.text('工地 · ¥30/时'));
    await tester.pumpAndSettle();
    expect(find.text('家教 · ¥90/时'), findsOneWidget);
    await tester.tap(find.text('家教 · ¥90/时'));
    await tester.pumpAndSettle();
    expect(find.text('家教 · ¥90/时'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('开始计时'));
    await tester.pump();
    final timer = container.read(timerProvider);
    expect(timer, isNotNull);
    expect(timer!.workId, 'w2');
    expect(timer.running, isTrue);

    container.read(timerProvider.notifier).discard();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  },
  );

  testWidgets(
    '结束计时按所选工作落账并计算对应时薪',
    skip: kHoursOnly,
    (tester) async {
    final today = todayISO();
    final snapshot = jsonEncode({
      'date': today,
      'workId': 'w2',
      'startedAt': DateTime.now()
          .subtract(const Duration(hours: 2))
          .toIso8601String(),
      'accumulatedMs': 0,
    });
    final (container, _, _) = await _pumpMonth(tester, timerSnapshot: snapshot);
    expect(container.read(timerProvider)?.workId, 'w2');
    expect(find.textContaining('家教'), findsWidgets);

    await tester.tap(find.bySemanticsLabel('收工完成'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    final record = container
        .read(appControllerProvider)
        .records
        .singleWhere((r) => r.date == today);
    expect(record.workId, 'w2');
    expect(record.hours, greaterThanOrEqualTo(1.9));
    final profiles = container.read(appControllerProvider).workProfiles;
    expect(recordPay(record, profiles), closeTo(record.hours * 90, 0.01));
    expect(container.read(timerProvider), isNull);
    expect(tester.takeException(), isNull);
  },
  );
}
