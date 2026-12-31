import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/features/shared/ledger_editor.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('内置数字键盘可直接算账并保存，且默认不拉起系统键盘', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_keypad_');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      settings.dispose();
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on FileSystemException {
        // 测试结束瞬间后台 isolate 可能仍在写盘，临时目录留给系统清理。
      }
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showLedgerEditor(context),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // 分类网格与内置键盘都在场，备注输入框未聚焦（不拉起系统输入法）。
    expect(find.byKey(const ValueKey('ledger-key-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('ledger-key-ok')), findsOneWidget);
    expect(
      tester
          .widget<pu.TextField>(find.byKey(const ValueKey('ledger-remark-field')))
          .focusNode
          ?.hasFocus,
      isNot(true),
    );

    await tester.tap(find.byKey(const ValueKey('ledger-category-交通')));
    await tester.pumpAndSettle();
    for (final key in <String>['1', '2', 'dot', '5', '+', '3']) {
      await tester.tap(find.byKey(ValueKey('ledger-key-$key')));
      await tester.pump();
    }
    expect(find.text('3'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ledger-key-ok')));
    await tester.pumpAndSettle();

    final entries = container.read(appControllerProvider).entries;
    expect(entries, hasLength(1));
    expect(entries.single.amount, closeTo(15.5, 0.001));
    expect(entries.single.type, LedgerType.expense);
    expect(entries.single.category, '交通');
    expect(tester.takeException(), isNull);
  });

  testWidgets('退格可撤销运算符并恢复左操作数', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_keypad_back_');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      settings.dispose();
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on FileSystemException {
        // 测试结束瞬间后台 isolate 可能仍在写盘，临时目录留给系统清理。
      }
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showLedgerEditor(context),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    for (final key in <String>['2', '0', '+']) {
      await tester.tap(find.byKey(ValueKey('ledger-key-$key')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('ledger-key-back')));
    await tester.pump();
    expect(find.text('20'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ledger-key-ok')));
    await tester.pumpAndSettle();

    final entries = container.read(appControllerProvider).entries;
    expect(entries, hasLength(1));
    expect(entries.single.amount, closeTo(20, 0.001));
  });

  testWidgets('点击备注栏收起数字键盘但保留备注输入框，可正常录入备注并保存', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_keypad_remark_');
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      settings.dispose();
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on FileSystemException {
        // 测试结束瞬间后台 isolate 可能仍在写盘，临时目录留给系统清理。
      }
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showLedgerEditor(context),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ledger-key-5')));
    await tester.tap(find.byKey(const ValueKey('ledger-key-0')));
    await tester.pump();

    // 聚焦备注输入框：内置数字键盘收起，但备注框必须保留在树中可输入。
    final remarkFinder = find.byKey(const ValueKey('ledger-remark-field'));
    await tester.tap(remarkFinder);
    await tester.pumpAndSettle();
    expect(remarkFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('ledger-key-ok')), findsNothing);
    expect(find.text('完成'), findsOneWidget);

    await tester.enterText(remarkFinder, '午饭便当');
    await tester.pump();

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-key-ok')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ledger-key-ok')));
    await tester.pumpAndSettle();

    final entries = container.read(appControllerProvider).entries;
    expect(entries, hasLength(1));
    expect(entries.single.amount, closeTo(50, 0.001));
    expect(entries.single.remark, '午饭便当');
    expect(tester.takeException(), isNull);
  });
}
