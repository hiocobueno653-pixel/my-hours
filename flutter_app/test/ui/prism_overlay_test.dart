import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/ui/dialog.dart';
import 'package:my_hours/ui/prism_l10n.dart';
import 'package:my_hours/ui/prism_scope.dart';
import 'package:my_hours/ui/sheet.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

/// 在裸 MaterialApp 里搭一个 prism_ui 环境：主题、ViewScope、玻璃开关与
/// 本地化，足够让弹窗 / 弹层 / 路由走 prism 分支。
Widget prismHost(Widget child) {
  final colors = AppColors.light;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildAppTheme(colors, AppTokens.lightTokens),
    localizationsDelegates: const [
      ZhUiLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    builder: (context, navigator) {
      final size = MediaQuery.sizeOf(context);
      return pu.ViewScope(
        size: size,
        isMobile: size.width < 600,
        child: pu.Theme(
          data: prismThemeFor(colors),
          child: PrismUiScope(
            enabled: true,
            child: pu.LiquidGlassScope(
              enabled: true,
              child: pu.LiquidGlassHost(
                enabled: true,
                child: navigator ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
    },
    home: child,
  );
}

void main() {
  testWidgets('确认弹窗走 prism AlertDialog 并返回结果', (tester) async {
    bool? result;
    await tester.pumpWidget(
      prismHost(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                result = await showConfirmDialog(
                  context,
                  title: '删除这天的记录？',
                  description: '删除后 6 秒内可撤销。',
                  confirmLabel: '删除',
                  danger: true,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byType(pu.AlertDialog), findsOneWidget);
    expect(find.text('删除这天的记录？'), findsOneWidget);
    expect(find.text('删除后 6 秒内可撤销。'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(find.byType(pu.AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('弹层走 prism Sheet 并能关闭', (tester) async {
    await tester.pumpWidget(
      prismHost(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (sheetContext) => SheetScaffold(
                  title: '记一笔',
                  child: TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('关闭弹层'),
                  ),
                ),
              ),
              child: const Text('打开弹层'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开弹层'));
    await tester.pumpAndSettle();
    expect(find.text('记一笔'), findsOneWidget);
    expect(find.text('关闭弹层'), findsOneWidget);

    await tester.tap(find.text('关闭弹层'));
    await tester.pumpAndSettle();
    expect(find.text('记一笔'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissible:false 的弹层点遮罩与下拉都不关闭', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      prismHost(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showAppSheet<void>(
                context: context,
                dismissible: false,
                builder: (_) =>
                    const SheetScaffold(title: '锁定弹层', child: Text('表单正文')),
              ),
              child: const Text('打开表单'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开表单'));
    await tester.pumpAndSettle();
    expect(find.text('锁定弹层'), findsOneWidget);

    // 点遮罩不关闭。
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('锁定弹层'), findsOneWidget);

    // 下拉拖拽也不关闭。
    await tester.drag(find.text('锁定弹层'), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('锁定弹层'), findsOneWidget);

    // 顶部关闭键仍然可用。
    await tester.tap(find.byKey(const ValueKey('sheet-close-button')));
    await tester.pumpAndSettle();
    expect(find.text('锁定弹层'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
