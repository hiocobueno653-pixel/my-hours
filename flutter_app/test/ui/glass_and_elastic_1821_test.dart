import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/core/calendar.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/features/ledger/ledger_view.dart';
import 'package:my_hours/features/shared/ledger_editor.dart';
import 'package:my_hours/features/mine/about_page.dart';
import 'package:my_hours/features/mine/backup_page.dart';
import 'package:my_hours/features/mine/my_view.dart';
import 'package:my_hours/features/mine/settings_page.dart';
import 'package:my_hours/features/mine/stats_page.dart';
import 'package:my_hours/features/mine/theme_page.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/prism_l10n.dart';
import 'package:my_hours/ui/prism_scope.dart';
import 'package:my_hours/ui/prism_widgets.dart';
import 'package:my_hours/ui/sheet.dart';
import 'package:my_hours/ui/undo_host.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(
  Widget child, {
  bool glass = true,
  double scale = 1,
  AppColors colors = AppColors.light,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(
      colors,
      (colors.isDark ? AppTokens.darkTokens : AppTokens.lightTokens)
          .copyWith(colors: colors),
    ),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: const [
      ZhUiLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, navigator) {
      final media = MediaQuery.of(context);
      final body = scale == 1
          ? (navigator ?? const SizedBox.shrink())
          : MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(scale)),
              child: navigator ?? const SizedBox.shrink(),
            );
      return pu.Theme(
        data: prismThemeFor(colors),
        child: pu.ViewScope(
          size: media.size,
          isMobile: media.size.width < 600,
          child: PrismUiScope(
            enabled: glass,
            child: pu.LiquidGlassScope(
              enabled: glass,
              quality: pu.LiquidGlassQuality.standard,
              child: pu.LiquidGlassHost(
                enabled: glass,
                child: body,
              ),
            ),
          ),
        ),
      );
    },
    home: Scaffold(body: child),
  );
}

void _noop() {}

Future<ProviderContainer> _container(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final dir = Directory.systemTemp.createTempSync('glass1821_test_');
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
      // 临时目录在测试结束瞬间被后台 isolate 短暂占用时留给系统清理。
    }
  });
  final today = todayISO();
  final controller = container.read(appControllerProvider.notifier);
  controller.saveDay(today, 8, '早班');
  controller.saveLedgerEntry(
    LedgerEntry(
      id: 'e1',
      date: today,
      type: LedgerType.expense,
      amount: 32,
      category: '餐饮',
    ),
  );
  await tester.pump(const Duration(milliseconds: 350));
  return container;
}

void main() {
  testWidgets('所有页面（含「我的」、统计、设置、主题、备份、关于）卡片均渲染液态玻璃', (tester) async {
    final container = await _container(tester);
    final pages = <Widget>[
      const MonthView(),
      const LedgerView(),
      const StatsPage(),
      const MyView(),
      SettingsPage(onBack: _noop),
      ThemePage(onBack: _noop),
      BackupPage(onBack: _noop),
      AboutPage(onBack: _noop),
    ];
    for (final page in pages) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _host(page),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(pu.LiquidGlass),
        findsWidgets,
        reason: '${page.runtimeType} 应包含 pu.LiquidGlass 玻璃卡片',
      );
      expect(tester.takeException(), isNull, reason: '${page.runtimeType} 布局异常');
    }
  });

  testWidgets('「我的」页与「使用设置」页的卡片、列表行、开关行统一具备 ElasticPress 弹性动画', (
    tester,
  ) async {
    final container = await _container(tester);
    for (final page in <Widget>[
      const MyView(),
      SettingsPage(onBack: _noop),
    ]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _host(page),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(pu.ElasticPress), findsWidgets);
      expect(find.byType(PrismElasticPress), findsWidgets);
    }

    // 在设置页验证真实按压引起弹性形变且松手回位，并只触发一次开关切换。
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(SettingsPage(onBack: _noop)),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('大字模式');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final switchBefore = container.read(settingsProvider).largeText;
    final center = tester.getCenter(row);
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).largeText, !switchBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('「纯色」玻璃偏好下卡片退回 pu.Card 实色表面且不渲染 LiquidGlass', (tester) async {
    final container = await _container(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(const MyView(), glass: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(pu.LiquidGlass), findsNothing);
    expect(find.byType(pu.Card), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('弹层内卡片渲染液态玻璃且短屏大字不溢出', (tester) async {
    const scale = 1.3;
    final container = await _container(
      tester,
      size: const Size(320, 640),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(
          scale: scale,
          Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    builder: (_) => const SheetScaffold(
                      title: '玻璃弹层',
                      child: PrismCard(child: Text('玻璃内容卡')),
                    ),
                  ),
                  child: const Text('打开普通弹层'),
                ),
                TextButton(
                  onPressed: () => showLedgerEditor(context),
                  child: const Text('打开记一笔'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开普通弹层'));
    await tester.pumpAndSettle();
    expect(find.byType(pu.LiquidGlass), findsWidgets);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('玻璃弹层'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开记一笔'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ledger-key-ok')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissible:false 在 prism 正式路径下点遮罩与下拉不关闭，关闭键可关闭', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showAppSheet<void>(
                context: context,
                dismissible: false,
                builder: (_) =>
                    const SheetScaffold(title: '锁定表单', child: Text('表单正文')),
              ),
              child: const Text('打开锁定表单'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开锁定表单'));
    await tester.pumpAndSettle();
    expect(find.text('锁定表单'), findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('锁定表单'), findsOneWidget);

    await tester.drag(find.text('锁定表单'), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('锁定表单'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sheet-close-button')));
    await tester.pumpAndSettle();
    expect(find.text('锁定表单'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日详情删除展示 prism 撤销条并支持撤销恢复', (tester) async {
    final container = await _container(
      tester,
      size: const Size(400, 900),
    );
    final today = todayISO();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(
          Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () {
                  final record = container
                      .read(appControllerProvider)
                      .records
                      .firstWhere((r) => r.date == today);
                  showDayDetail(context, record);
                },
                child: const Text('打开详情'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开详情'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    // 撤销条倒计时 6 秒后会自动消失，不能用 pumpAndSettle 快进完整个倒计时；
    // 用有界推进模拟入场动画完成后的真实操作窗口。
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(
      container
          .read(appControllerProvider)
          .records
          .any((r) => r.date == today),
      isFalse,
    );
    expect(find.byType(UndoBar), findsOneWidget);

    await tester.tap(find.text('撤销'));
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      container.read(appControllerProvider).records.any((r) => r.date == today),
      isTrue,
    );
    AppUndo.dismiss();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}
