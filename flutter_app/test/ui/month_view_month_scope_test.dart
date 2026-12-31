import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:my_hours/core/measure_unit.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/core/calendar.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/features/work/work_bento_header.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/state/timer_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 记工页的时间语境：只有当前月才渲染「今天」工作区。
void main() {
  for (final scenario in [
    (from: '2021-02', to: '2021-03', rows: 1, swipe: -240.0),
    (from: '2021-03', to: '2021-02', rows: -1, swipe: 240.0),
    (from: '2021-04', to: '2021-05', rows: 1, swipe: -240.0),
    (from: '2021-05', to: '2021-04', rows: -1, swipe: 240.0),
  ]) {
    testWidgets('日历 ${scenario.from} → ${scenario.to} 只改变可见高度', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final dir = Directory.systemTemp.createTempSync('my_hours_month_swipe_');
      final container = ProviderContainer(
        overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
      );
      addTearDown(container.dispose);
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      container.read(selectedMonthProvider.notifier).setMonth(scenario.from);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
            home: const Scaffold(body: MonthView()),
          ),
        ),
      );
      await tester.pump();

      final calendar = find.byKey(ValueKey('calendar-grid-${scenario.from}'));
      await tester.ensureVisible(find.text('本月日历'));
      await tester.pumpAndSettle();
      final gridHeight = tester.getSize(calendar).height;
      final legend = find.text('左右滑动切月 · 长按快记');
      final previousLegendOffset =
          tester.getTopLeft(legend).dy - tester.getTopLeft(calendar).dy;

      await tester.dragFrom(
        tester.getTopLeft(calendar) + const Offset(300, 32),
        Offset(scenario.swipe, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      expect(container.read(selectedMonthProvider), scenario.to);
      expect(find.byType(GridView), findsNWidgets(2));
      final legendOffset =
          tester.getTopLeft(legend).dy - tester.getTopLeft(calendar).dy;
      expect(
        (legendOffset - previousLegendOffset) * scenario.rows,
        greaterThan(0),
      );
      expect(tester.getSize(calendar).height, gridHeight);

      await tester.pumpAndSettle();
      expect(find.byType(GridView), findsOneWidget);
      expect(tester.getSize(find.byType(GridView)).height, gridHeight);
      final nextCalendar = find.byKey(ValueKey('calendar-grid-${scenario.to}'));
      final nextLegendOffset =
          tester.getTopLeft(legend).dy - tester.getTopLeft(nextCalendar).dy;
      // 每行节距 = 格高 40 + 行距 2。
      expect(
        nextLegendOffset - previousLegendOffset,
        closeTo(scenario.rows * 42.0, 0.01),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('开始计时时卡片高度平滑过渡，暂停后主读数可恢复', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_motion_');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: const Scaffold(body: MonthView()),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    final todayCard = find.byKey(const ValueKey('today-bento-card'));
    final initialHeight = tester.getSize(todayCard).height;
    final startButton = find.bySemanticsLabel('开始计时');
    // 计时胶囊是 Hero 卡底部的固定仪器：待机态与运行态的外框必须完全一致，
    // 运行态只是把左侧读数与右侧操作键在胶囊内部形变出来。
    final pill = find.byKey(const ValueKey('chronograph-pill'));
    final initialPillRect = tester.getRect(pill);
    await tester.tap(startButton);
    expect(container.read(timerProvider)?.running, isTrue);

    // 读数区换成计时器后，旧文案先淡出，卡片高度随后才收拢：
    // 采样整段过渡，确认是逐帧插值而不是一帧瞬跳。
    final heights = <double>[];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      heights.add(tester.getSize(todayCard).height);
    }
    final settledHeight = heights.last;
    expect(settledHeight, lessThan(initialHeight));
    expect(
      heights.any((height) => height < initialHeight && height > settledHeight),
      isTrue,
      reason: '卡片高度应逐帧收拢，而不是一次性跳变',
    );
    final pauseButton = find.bySemanticsLabel('暂停计时');
    expect(pauseButton, findsOneWidget);
    final pillRect = tester.getRect(pill);
    expect(
      pillRect.left,
      closeTo(initialPillRect.left, 0.5),
      reason: '计时胶囊进入运行态时不得被向左推动',
    );
    expect(pillRect.width, closeTo(initialPillRect.width, 0.5));
    expect(pillRect.height, closeTo(initialPillRect.height, 0.5));
    expect(find.text('完成'), findsOneWidget);

    await tester.tap(pauseButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(container.read(timerProvider)?.running, isFalse);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.bySemanticsLabel('继续计时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切到历史月份后不再渲染今天卡片，并给出回本月入口', (tester) async {
    final dir = Directory.systemTemp.createTempSync('my_hours_month_view_');
    final container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: const Scaffold(body: MonthView()),
        ),
      ),
    );
    await tester.pump();

    // 默认停在本月：今日 Bento 概览在场。
    expect(find.byType(WorkBentoHeader), findsOneWidget);
    expect(find.text('回到本月'), findsNothing);

    container
        .read(selectedMonthProvider.notifier)
        .setMonth(shiftMonth(currentMonthKey(), -1));
    await tester.pump();

    // 历史月份：Bento 结构保留（月工时 / 月工资仍在），只有「今天」卡片
    // 与「今日账目」让位给可点的回本月提示——这样切月份时上半屏不会整块消失，
    // 也不会在历史月份错误展示今天的账目。
    expect(find.byType(WorkBentoHeader), findsOneWidget);
    expect(find.byKey(const ValueKey('today-bento-card')), findsNothing);
    expect(find.text('今日账目'), findsNothing);
    expect(find.text('回到本月'), findsOneWidget);
  });

  testWidgets('启用今日账目指标卡时，切到历史月份仍不显示今日账目', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await settings.setDashboardCards(const [
      'month_quantity',
      'month_salary',
      'today_ledger',
    ]);
    final dir = Directory.systemTemp.createTempSync('my_hours_past_ledger_');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    container
        .read(selectedMonthProvider.notifier)
        .setMonth(shiftMonth(currentMonthKey(), -1));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: const Scaffold(body: MonthView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('今日账目'), findsNothing);
    expect(find.text('回到本月'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bento 快捷工时会写回今天记录', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('my_hours_quick_');
    final container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: const Scaffold(body: MonthView()),
        ),
      ),
    );
    await tester.pump();

    final readout = find.byKey(const ValueKey<String>('today-readout-hours'));
    expect(
      tester.getTopLeft(find.text('本月工时')).dy,
      greaterThan(tester.getTopLeft(readout).dy),
    );
    expect(
      tester.getTopLeft(find.text('本月工时')).dy,
      lessThan(tester.getTopLeft(find.text('本月日历')).dy),
    );
    final goal = find.descendant(
      of: readout,
      matching: find.byType(pu.LinearProgressIndicator),
    );
    expect(tester.widget<pu.LinearProgressIndicator>(goal).value, 0);

    // 累加型（+1h）与直接设定型（设8h）在文案上明确区分。
    await tester.tap(find.text('+1h'));
    await tester.pump();
    expect(container.read(appControllerProvider).records.single.hours, 1);
    expect(tester.widget<pu.LinearProgressIndicator>(goal).value, 1 / 8);
    expect(
      find.descendant(of: readout, matching: find.text('13%')),
      findsOneWidget,
    );

    await tester.tap(find.text('设8h'));
    await tester.pump();
    expect(container.read(appControllerProvider).records.single.hours, 8);
    expect(tester.widget<pu.LinearProgressIndicator>(goal).value, 1);
    expect(
      find.descendant(of: readout, matching: find.text('已达成')),
      findsOneWidget,
    );
    await tester.runAsync(
      () =>
          container.read(appControllerProvider.notifier).flushPendingPersist(),
    );
    await tester.pump();
  });

  testWidgets('首页指标随可用宽度重排，小屏大字仍能查看日期和打开记录', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('my_hours_dashboard_');
    final container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
    );
    addTearDown(container.dispose);
    addTearDown(() => dir.deleteSync(recursive: true));

    Widget home(double scale) => UncontrolledProviderScope(
      container: container,
      child: MeasureUnitScope(
        unit: MeasureUnit.kilometers,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const Scaffold(body: MonthView()),
        ),
      ),
    );

    await tester.pumpWidget(home(1));
    final quantity = find.text('本月里程');
    final wages = find.text(kHoursOnly ? '本月出勤' : '本月工资');
    await tester.ensureVisible(quantity);
    await tester.pump();
    expect(
      tester.getTopLeft(wages).dy,
      closeTo(tester.getTopLeft(quantity).dy, 1),
    );
    expect(
      tester.getTopLeft(wages).dx,
      greaterThan(tester.getTopLeft(quantity).dx),
    );

    tester.view.physicalSize = const Size(320, 720);
    await tester.pumpWidget(home(1.3));
    expect(
      tester.getTopLeft(wages).dy,
      greaterThan(tester.getBottomLeft(quantity).dy),
    );
    expect(
      tester.getTopLeft(wages).dx,
      closeTo(tester.getTopLeft(quantity).dx, 1),
    );

    final selectedDay = find.byKey(ValueKey('selected-day-${todayISO()}'));
    final empty = find.descendant(
      of: selectedDay,
      matching: find.text('这天还没有记录'),
    );
    final edit = find.descendant(of: selectedDay, matching: find.text('记录'));
    await tester.ensureVisible(edit);
    await tester.pump();
    expect(
      tester.getTopLeft(edit).dy,
      greaterThan(tester.getBottomLeft(empty).dy),
    );
    expect(edit.hitTestable(), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DayEditorSheet>(find.byType(DayEditorSheet)).date,
      todayISO(),
    );
    expect(tester.takeException(), isNull);
  });
}
