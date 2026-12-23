import 'dart:io';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as pu;
import 'package:my_hours/app.dart';
import 'package:my_hours/core/glass_policy.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/glass_menu.dart';
import 'package:my_hours/ui/widgets.dart';

Widget _app({required bool opaque, required bool dark, required Widget child}) {
  return MaterialApp(
    theme: buildAppTheme(
      dark ? AppColors.dark : AppColors.light,
      dark ? AppTokens.darkTokens : AppTokens.lightTokens,
    ),
    builder: (context, navigator) => GlassMaterialScope(
      opaque: opaque,
      child: GlassQualityScope(quality: GlassQuality.plain, child: navigator!),
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

LinearGradient _surfaceGradient(WidgetTester tester) {
  final decorations = tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(LiquidGlassSurface),
      matching: find.byType(DecoratedBox),
    ),
  );
  return decorations
      .map((box) => box.decoration)
      .whereType<ShapeDecoration>()
      .map((decoration) => decoration.gradient)
      .whereType<LinearGradient>()
      .single;
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('${dark ? '深色' : '浅色'}纯色与标准共享渲染档位但分别保留实底与磨砂', (tester) async {
      const content = LiquidGlassSurface(
        padding: EdgeInsets.all(16),
        child: Text('玻璃控件'),
      );
      await tester.pumpWidget(_app(opaque: false, dark: dark, child: content));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(_surfaceGradient(tester).colors.first.a, lessThan(1));

      await tester.pumpWidget(_app(opaque: true, dark: dark, child: content));
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        _surfaceGradient(tester).colors.every((color) => color.a == 1),
        isTrue,
      );
      expect(find.text('玻璃控件'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final hoursOnly in [false, true]) {
    testWidgets('${hoursOnly ? '工时版' : '完整版'}纯色与减少动效底栏不创建模糊且可切换页面', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final dir = Directory.systemTemp.createTempSync('timepage_solid_dock_');
      final container = ProviderContainer(
        overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
      );
      addTearDown(() {
        container.dispose();
        dir.deleteSync(recursive: true);
      });

      Future<void> pumpShell({required bool reduced}) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
              builder: (context, navigator) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: navigator!,
              ),
              home: AppShell(
                hoursOnly: hoursOnly,
                largeText: false,
                glassPreference: reduced
                    ? AppGlassPreference.extreme
                    : AppGlassPreference.none,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final dock = find.byKey(const ValueKey('app-dock'));
      for (final reduced in [false, true]) {
        await pumpShell(reduced: reduced);
        expect(
          find.descendant(of: dock, matching: find.byType(DrawBackdrop)),
          findsNothing,
        );
        expect(
          find.descendant(of: dock, matching: find.byType(BackdropFilter)),
          findsNothing,
        );
        expect(
          find.descendant(of: dock, matching: find.byType(pu.NavigationDock)),
          reduced ? findsNothing : findsOneWidget,
        );
        expect(find.byKey(const ValueKey('quick-add')), findsOneWidget);
        if (!reduced) {
          final screenWidth = tester.getSize(find.byType(Scaffold).first).width;
          final quickAddRect = tester.getRect(
            find.byKey(const ValueKey('quick-add')),
          );
          expect(screenWidth - quickAddRect.right, closeTo(21.0, 0.5));
        }
        expect(
          find.descendant(of: dock, matching: find.text('账本')),
          hoursOnly ? findsNothing : findsOneWidget,
        );
        await tester.tap(find.descendant(of: dock, matching: find.text('统计')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('stats-year-hero')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('纯色模式菜单无折射和模糊且仍可选择', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      _app(
        opaque: true,
        dark: false,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDropletGlassMenu(
              context,
              anchorRect: const Rect.fromLTWH(200, 30, 80, 44),
              items: [
                GlassMenuAction(
                  label: '设置预算',
                  onSelected: () => selected = true,
                ),
              ],
            ),
            child: const Text('打开菜单'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();
    expect(find.byType(LiquidFusion), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(pu.PopupMenu), findsOneWidget);
    await tester.tap(find.text('设置预算'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(find.text('设置预算'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
