import 'package:flutter/material.dart' show Colors;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';

/// AppColors 的 prism_ui 主题（全局根主题也会用它）。
pu.ColorScheme prismSchemeFor(
  AppColors colors, {
  AppColorStyle style = AppColorStyle.soft,
}) {
  final prismStyle = switch (style) {
    AppColorStyle.vivid => pu.ColorStyle.vivid,
    AppColorStyle.atmospheric => pu.ColorStyle.tinted,
    AppColorStyle.soft => pu.ColorStyle.soft,
    AppColorStyle.monochrome => pu.ColorStyle.monochrome,
  };
  final seeded = pu.seededColorScheme(
    seedColor: colors.primary,
    brightness: colors.isDark ? Brightness.dark : Brightness.light,
    style: prismStyle,
  );
  final light = !colors.isDark;
  return seeded.copyWith(
    primary: colors.primary,
    onPrimary: colors.onPrimary,
    primaryContainer: colors.primaryContainer,
    onPrimaryContainer: colors.onPrimaryContainer,
    primaryFixed: colors.primaryContainer,
    tertiary: colors.warning,
    tertiaryContainer: colors.warningSoft,
    onTertiaryContainer: colors.warning,
    error: colors.expense,
    onError: Colors.white,
    errorContainer: colors.expenseSoft,
    onErrorContainer: colors.expense,
    surface: colors.page,
    onSurface: colors.text,
    onSurfaceVariant: colors.text2,
    surfaceBright: colors.card,
    surfaceContainerLowest: colors.page,
    surfaceContainerLow: Color.lerp(colors.page, colors.card, 0.5)!,
    // prism 的 page 与 block 在浅色下都取 surfaceContainer；页面底色由
    // scaffoldBackgroundColor 兜底，这里让分组内嵌块更接近 page/block。
    surfaceContainer: light ? colors.page : colors.card,
    surfaceContainerHigh: colors.block,
    surfaceContainerHighest: colors.inset,
    outline: colors.outline,
    outlineVariant: colors.divider,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: colors.text,
    onInverseSurface: colors.page,
    inversePrimary: colors.primary,
  );
}

pu.ThemeData prismThemeFor(
  AppColors colors, {
  AppColorStyle style = AppColorStyle.soft,
  String? fontFamily,
}) {
  final family = (fontFamily != null && fontFamily.isNotEmpty)
      ? fontFamily
      : kDisplayFont;
  return pu.ThemeData(
    colorScheme: prismSchemeFor(colors, style: style),
    scaffoldBackgroundColor: colors.page,
    fontFamily: family,
    // 拉丁与数字使用品牌几何字体，中文回落到系统字体。
    fontFamilyFallback: family == kDisplayFont
        ? const ['Roboto', 'Noto Sans SC', 'Microsoft YaHei UI']
        : null,
  );
}

/// 标记当前子树处于 prism_ui 环境。
///
/// 应用根已经是 `prism_ui.PrismApp`，主题与 `LiquidGlassHost` 都由它提供；
/// 这里只留开关，供各控件决定走 prism 组件还是走降级实现，避免再套一层
/// 玻璃宿主（两层宿主会让每帧整屏采样两次）。
class PrismUiScope extends StatelessWidget {
  const PrismUiScope({super.key, required this.enabled, required this.child});

  /// 液态玻璃是否开启（纯色 / 减少动效时为 false）。
  final bool enabled;
  final Widget child;

  /// 是否处于 prism_ui 环境。结构类组件（卡片、分段、开关、按钮、弹层、
  /// 路由）只看这个；没有它时（单元测试里的裸 MaterialApp）走旧实现。
  static bool availableOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PrismEnabled>() != null;

  /// 液态玻璃是否可用。只有玻璃材质看这个。
  static bool enabledOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PrismEnabled>()?.enabled ??
      false;

  @override
  Widget build(BuildContext context) =>
      _PrismEnabled(enabled: enabled, child: child);
}

class _PrismEnabled extends InheritedWidget {
  const _PrismEnabled({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_PrismEnabled oldWidget) =>
      oldWidget.enabled != enabled;
}
