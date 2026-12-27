import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/features/ledger/ledger_view.dart';
import 'package:my_hours/features/mine/my_view.dart';
import 'package:my_hours/features/mine/settings_page.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/prism_l10n.dart';
import 'package:my_hours/ui/prism_scope.dart';
import 'package:my_hours/ui/prism_widgets.dart';
import 'package:my_hours/ui/sheet.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(
  Widget child, {
  bool glass = true,
  AppColors colors = AppColors.light,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(colors, AppTokens.lightTokens.copyWith(colors: colors)),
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
                child: navigator ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
    },
    home: Scaffold(body: child),
  );
}

Future<ProviderContainer> _container(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double scale = 1,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final dir = Directory.systemTemp.createTempSync('glass_card_test_');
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
      // 后台 isolate 收尾时目录可能被短暂占用。
    }
  });
  final controller = container.read(appControllerProvider.notifier);
  controller.saveDay('2026-12-20', 8, '测试工时');
  controller.saveLedgerEntry(
    const LedgerEntry(
      id: 'e1',
      date: '2026-12-20',
      type: LedgerType.expense,
      amount: 32,
      category: '餐饮',
    ),
  );
  // 让种子写入的 300ms 合并落盘定时器先触发完，避免用例结束仍有 pending Timer。
  await tester.pump(const Duration(milliseconds: 350));
  return container;
}

void _noop() {}

void main() {
  testWidgets('工时与账本页的 PrismCard 在玻璃模式下渲染 pu.LiquidGlass', (tester) async {
    final container = await _container(tester);
    for (final page in const <Widget>[
      MonthView(),
      LedgerView(),
    ]) {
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
        reason: '${page.runtimeType} 应包含液态玻璃卡片',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('「我的」页在任何玻璃档位下都不渲染液态玻璃卡片', (tester) async {
    final container = await _container(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(const MyView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(pu.LiquidGlass), findsNothing);
    expect(find.byType(pu.Card), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从「我的」进入「使用设置」后页面内卡片与列表行统一使用玻璃与弹性动画', (
    tester,
  ) async {
    final container = await _container(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(const SettingsPage(onBack: _noop)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(pu.LiquidGlass), findsWidgets);
    expect(find.byType(pu.ElasticPress), findsWidgets);
    expect(find.byType(pu.Switch), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('纯色与减少动效模式下卡片自动退回无模糊实色且不溢出', (tester) async {
    final container = await _container(
      tester,
      size: const Size(320, 640),
      scale: 1.3,
      disableAnimations: true,
    );
    for (final page in const <Widget>[
      MonthView(),
      LedgerView(),
      MyView(),
      SettingsPage(onBack: _noop),
    ]) {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _host(page, glass: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(pu.LiquidGlass), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('弹层内卡片默认开启液态玻璃，且短屏大字不溢出', (tester) async {
    final container = await _container(
      tester,
      size: const Size(320, 640),
      scale: 1.3,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _host(
          Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    builder: (_) => const SheetScaffold(
                      title: '测试弹层',
                      child: PrismCard(child: Text('玻璃内容卡')),
                    ),
                  ),
                  child: const Text('打开普通弹层'),
                ),
                TextButton(
                  onPressed: () => showLedgerEditor(context),
                  child: const Text('打开记一笔'),
                ),
                TextButton(
                  onPressed: () =>
                      showDayEditor(context, '2026-12-20'),
                  child: const Text('打开日编辑'),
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
    Navigator.of(tester.element(find.text('测试弹层'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开记一笔'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-key-ok')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(LedgerEditorSheet))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开日编辑'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('PrimaryButton / GhostButton / 列表行统一具备 prism 弹性按压', (tester) async {
    var primaryTaps = 0;
    await tester.pumpWidget(
      _host(
        PrismBridge(
          child: Column(
          children: [
            PrimaryButton(label: '主按钮', onPressed: () => primaryTaps++),
            const SizedBox(height: 12),
            GhostButton(label: '次按钮', onPressed: () {}),
            PrismGroupCard(
              children: [
                ListRow(title: '设置项', onTap: () {}),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final buttons = find.byType(PrimaryButton).evaluate().length +
        find.byType(GhostButton).evaluate().length;
    expect(buttons, 2);
    expect(find.byType(pu.ElasticPress), findsWidgets);

    // 按下主按钮后弹簧膨起，松手后回位且只触发一次点击。
    final center = tester.getCenter(find.text('主按钮'));
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(primaryTaps, 1);
    expect(tester.takeException(), isNull);
  });
}
