import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';

/// 把时页的令牌接到 prism_ui 的主题与液态玻璃管线上。
///
/// 只负责「管线」：颜色种子、明暗、液态玻璃的启用状态。具体控件仍可按
/// 原样使用（`LiquidGlassSurface` 已改为经由 `LiquidGlass` 绘制）。
class PrismUiScope extends StatelessWidget {
  const PrismUiScope({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  static bool enabledOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PrismEnabled>()?.enabled ??
      false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = pu.seededColorScheme(
      seedColor: colors.primary,
      brightness: colors.isDark ? Brightness.dark : Brightness.light,
      style: colors.isDark ? pu.ColorStyle.soft : pu.ColorStyle.soft,
    );
    final data = pu.ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: colors.page,
    );
    return _PrismEnabled(
      enabled: enabled,
      child: pu.Theme(
        data: data,
        child: pu.LiquidGlassScope(
          enabled: enabled,
          quality: pu.LiquidGlassQuality.ultra,
          child: pu.LiquidGlassHost(enabled: enabled, child: child),
        ),
      ),
    );
  }
}

class _PrismEnabled extends InheritedWidget {
  const _PrismEnabled({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_PrismEnabled oldWidget) =>
      oldWidget.enabled != enabled;
}
