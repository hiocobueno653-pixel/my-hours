import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/motion.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/features/mine/stats_page.dart';
import 'package:my_hours/features/mine/year_achievement_card.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/prism_widgets.dart';

// 使用真实统计 provider；测试数据只在内存中，不打开本地存储。
class _StatsController extends AppController {
  @override
  AppState build() => AppState.empty.copyWith(
    records: [
      for (var i = 1; i <= 100; i++)
        WorkDayRecord(
          date: DateTime.utc(2026, 9, i).toIso8601String().substring(0, 10),
          hours: 10,
          fixedPay: 1234567.89,
        ),
    ],
    entries: const [
      LedgerEntry(
        id: 'expense',
        date: '2026-12-01',
        type: LedgerType.expense,
        amount: 999999999.99,
        category: '差旅与交通费用',
      ),
    ],
  );
}

Future<ProviderContainer> _pumpStats(
  WidgetTester tester, {
  Size size = const Size(360, 760),
  double scale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [appControllerProvider.overrideWith(_StatsController.new)],
  );
  addTearDown(container.dispose);
  container.read(selectedMonthProvider.notifier).setMonth('2026-12');
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: const Scaffold(body: StatsPage()),
      ),
    ),
  );
  await tester.pump(Timings.slow);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  final inline = find.byType(YearAchievementCard);
  final fullscreen = find.byKey(const ValueKey('achievement-fullscreen-card'));

  testWidgets('从成就卡起手竖拖可滚动统计，不误开全屏', (tester) async {
    await _pumpStats(tester, size: const Size(320, 450), scale: 1.3);
    final before = tester.getTopLeft(inline).dy;
    final drag = await tester.startGesture(tester.getCenter(inline));
    await drag.moveBy(const Offset(0, -56));
    await drag.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(tester.getTopLeft(inline).dy, lessThan(before - 40));
    await drag.up();
    await tester.pumpAndSettle();
    expect(fullscreen, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('嵌入卡横拖、全屏竖拖跟手并回正，点卡翻面', (tester) async {
    await _pumpStats(tester);
    Future<void> checkTilt(Finder card, Offset delta, int axis) async {
      final transform = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('achievement-tilt')),
      );
      double angle() =>
          tester.widget<Transform>(transform).transform.entry(axis, 2);
      final drag = await tester.startGesture(tester.getCenter(card));
      await drag.moveBy(delta);
      await drag.moveBy(delta);
      await tester.pump();
      expect(angle().abs(), greaterThan(0.01));
      await drag.up();
      await tester.pumpAndSettle();
      expect(angle(), closeTo(0, 0.001));
    }

    await checkTilt(inline, const Offset(50, 0), 0);
    await tester.tap(inline);
    await tester.pumpAndSettle();
    await checkTilt(fullscreen, const Offset(0, 50), 1);
    await tester.tap(fullscreen);
    await tester.pumpAndSettle();
    expect(find.text('年度档案'), findsOneWidget);
    await tester.longPress(find.text('时间建筑师'));
    await tester.pump();
    expect(find.textContaining('你把日子砌成了墙'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(fullscreen, findsNothing);
  });

  testWidgets('窄屏大字、减少动效：操作常驻，翻面即时且保留金额脱敏', (tester) async {
    await _pumpStats(
      tester,
      size: const Size(320, 430),
      scale: 1.3,
      reduceMotion: true,
    );
    await tester.tap(inline);
    await tester.pumpAndSettle();
    for (final label in ['翻面', if (!kHoursOnly) '隐藏金额', '保存卡片']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byType(Pressable),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      expect(button.hitTestable(), findsOneWidget);
    }
    if (!kHoursOnly) {
      await tester.tap(find.text('隐藏金额'));
      await tester.pump();
      expect(find.text('显示金额'), findsOneWidget);
    }
    await tester.tap(find.text('翻面'));
    await tester.pump();
    expect(find.text('年度档案'), findsOneWidget);
    await tester.tap(find.text('翻面'));
    await tester.pump();
    if (!kHoursOnly) {
      expect(
        find.descendant(of: fullscreen, matching: find.text('累计工资 ****')),
        findsOneWidget,
      );
    }
    final before = tester.getTopLeft(fullscreen).dy;
    await tester.drag(fullscreen, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(fullscreen).dy, lessThan(before));
    expect(find.text('翻面').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
  });

  if (!kHoursOnly) {
    testWidgets('分类图切月可跨年，年度卡和共享月份同步', (tester) async {
      final container = await _pumpStats(
        tester,
        size: const Size(320, 620),
        scale: 1.3,
      );
      await tester.ensureVisible(find.text('差旅与交通费用'));
      await tester.pumpAndSettle();
      final next = find.bySemanticsLabel('下个月');
      expect(tester.getSize(next).width, greaterThanOrEqualTo(44));
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(container.read(selectedMonthProvider), '2027-01');
      expect(
        find.byKey(const ValueKey('stats-year-card-2027')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换年份后共享月份同步，变现对照不再停留在旧年份', (tester) async {
      final container = await _pumpStats(tester, size: const Size(390, 844));
      expect(container.read(selectedMonthProvider), '2026-12');
      await tester.tap(find.bySemanticsLabel('上一年'));
      await tester.pumpAndSettle();
      expect(container.read(selectedMonthProvider), '2025-12');
      expect(
        find.byKey(const ValueKey('stats-year-card-2025')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
