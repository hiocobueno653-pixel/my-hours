/// prism_ui 原生前端套件：页面骨架、卡片、分组列表、图标按钮与菜单。
///
/// 这一层只做「把时页的业务语义接到 prism_ui」的薄适配；视觉、间距、
/// 圆角、排版、按压反馈和动效全部由 prism_ui 组件提供。
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart'
    show Colors, Icon, IconData, Icons, Material, MaterialType;
import 'package:flutter/services.dart'
    show HapticFeedback, TextInputFormatter, TextInputAction, TextCapitalization;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart' as pg;
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/icons.dart' show Glyphs;
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';
import 'prism_l10n.dart';
import 'prism_scope.dart';

/// 控制当前子树内的页面卡片是否启用 `prism_ui.LiquidGlass` 液态玻璃。
///
/// 默认全站开启（受 `pu.LiquidGlassScope` 与减少动效/高对比度约束）；
/// 「我的」页面显式置为 `false`，保持纯净实色卡片表面；其他页面与弹层内卡片均使用液态玻璃。
class PrismCardGlassScope extends InheritedWidget {
  const PrismCardGlassScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  /// 只有「我的」页显式包裹 `PrismCardGlassScope(enabled: false)`，
  /// 其余所有位置（工时、账本、统计、所有二级页以及弹层）默认开启液态玻璃。
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PrismCardGlassScope>()
          ?.enabled ??
      true;

  @override
  bool updateShouldNotify(PrismCardGlassScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// 面向内容卡片调校的 `prism_ui.LiquidGlassStyle`：
/// 通透磨砂折射 + 清晰的玻璃高光棱边，同时保障深浅色模式下的正文对比度。
pu.LiquidGlassStyle prismCardGlassStyle(
  pu.ColorScheme scheme, {
  Color? fill,
  Color? tint,
  double tintWeight = 0,
}) {
  final dark = scheme.brightness == Brightness.dark;
  Color base =
      fill ??
      (dark
          ? Color.lerp(
              scheme.surfaceContainer,
              scheme.surfaceContainerHigh,
              0.42,
            )!
          : scheme.surfaceBright);
  if (tint != null && tintWeight > 0) {
    base = Color.lerp(base, tint, tintWeight.clamp(0.0, 0.45))!;
  }
  final alpha = fill != null
      ? (dark ? 0.74 : 0.78)
      : (dark ? 0.56 : 0.64);
  return dark
      ? pu.LiquidGlassStyle(
          tint: base.withValues(alpha: alpha),
          contrast: -0.35,
          blur: 0,
          haze: 0.68,
          hazeBlur: 16.0,
          refraction: 28,
          bevel: 18,
          saturation: 2.1,
          brightness: 1.08,
          rim: 0.30,
          rimWidth: 1.25,
          rimTail: 0.18,
          rimFocus: 1,
          rimAdded: 0.40,
          hairline: 0,
          hairlineSide: 0.75,
        )
      : pu.LiquidGlassStyle(
          tint: base.withValues(alpha: alpha),
          contrast: 0.35,
          blur: 0,
          haze: 0.68,
          hazeBlur: 16.0,
          refraction: 28,
          bevel: 18,
          saturation: 1.85,
          brightness: 1.02,
          rim: 0.36,
          rimWidth: 1.25,
          rimTail: 0.18,
          rimFocus: 1,
          rimAdded: 0.42,
          hairline: 0.22,
          hairlineSide: 0.65,
        );
}

/// 液态玻璃卡片外投影（由 `pu.LiquidGlass` 用 evenOdd 裁切只画在玻璃外部，不透底发脏）。
List<BoxShadow> prismCardGlassShadows(pu.ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return [
    BoxShadow(
      color: scheme.shadow.withValues(alpha: dark ? 0.24 : 0.055),
      blurRadius: dark ? 24 : 20,
      offset: Offset(0, dark ? 8 : 6),
    ),
    BoxShadow(
      color: scheme.shadow.withValues(alpha: dark ? 0.12 : 0.025),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
  ];
}

/// 全局统一的 `prism_ui` 弹性按压动画包装（基于 [pu.ElasticPress]）。
///
/// - 按下时按 prism 物理弹簧弹性膨起并轻微跟手拉伸，松手后完整回弹；
/// - 处于可滚动列表内时，一旦手指拖动超过 `kTouchSlop` 立即回正，绝不干扰滚动；
/// - 尊重 `MediaQuery.disableAnimations`，减少动效下自动关闭形变。
class PrismElasticPress extends StatelessWidget {
  const PrismElasticPress({
    super.key,
    required this.child,
    this.enabled = true,
    this.maxGrowth = 10,
    this.maxPull = 3.5,
  });

  final Widget child;
  final bool enabled;
  final double maxGrowth;
  final double maxPull;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final active = enabled && !disable;
    if (!active) return child;
    return pu.ElasticPress(
      enabled: true,
      maxGrowth: maxGrowth,
      maxPull: maxPull,
      child: _ScrollAwareElasticGuard(child: child),
    );
  }
}

class _ScrollAwareElasticGuard extends StatefulWidget {
  const _ScrollAwareElasticGuard({required this.child});

  final Widget child;

  @override
  State<_ScrollAwareElasticGuard> createState() =>
      _ScrollAwareElasticGuardState();
}

class _ScrollAwareElasticGuardState extends State<_ScrollAwareElasticGuard> {
  int? _pointer;
  Offset? _down;
  bool _released = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_pointer != null) return;
        _pointer = event.pointer;
        _down = event.position;
        _released = false;
      },
      onPointerMove: (event) {
        if (event.pointer != _pointer || _released || _down == null) return;
        if ((event.position - _down!).distance > kTouchSlop &&
            Scrollable.maybeOf(context) != null) {
          _released = true;
          pu.ElasticPress.maybeOf(context)?.release();
        }
      },
      onPointerUp: (event) {
        if (event.pointer == _pointer) {
          _pointer = null;
          _down = null;
          _released = false;
        }
      },
      onPointerCancel: (event) {
        if (event.pointer == _pointer) {
          _pointer = null;
          _down = null;
          _released = false;
        }
      },
      child: widget.child,
    );
  }
}

const _EmptyListenable _emptyListenable = _EmptyListenable();
const AlwaysStoppedAnimation<bool> _neverLoading = AlwaysStoppedAnimation<bool>(
  false,
);

pu.ScaffoldBar prismSheetBar({required WidgetBuilder builder}) {
  return pu.ScaffoldBar(
    isCompact: true,
    listenable: _emptyListenable,
    loading: _neverLoading,
    builder: builder,
  );
}

class _EmptyListenable implements Listenable {
  const _EmptyListenable();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// 全站柔光氛围底：页面色之上叠加两团随主题色呼吸的静态光晕，让
/// prism 卡片的层级浮起来，同时不挂载任何模糊层（减少动效 / 高对比关闭）。
class PrismAmbientBackground extends StatelessWidget {
  const PrismAmbientBackground({
    super.key,
    required this.child,
    this.baseColor,
    this.intensity = 1,
  });

  final Widget child;
  final Color? baseColor;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled =
        intensity > 0 &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
        !MediaQuery.highContrastOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: baseColor ?? colors.page),
        if (enabled)
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _AmbientGlowPainter(
                      primary: colors.primary,
                      secondary: colors.chart.length > 2
                          ? colors.chart[2]
                          : colors.primary,
                      tertiary: colors.income,
                      dark: colors.isDark,
                      intensity: intensity,
                    ),
                  ),
                ),
              ),
            ),
          ),
        child,
      ],
    );
  }
}

class _AmbientGlowPainter extends CustomPainter {
  _AmbientGlowPainter({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.dark,
    required this.intensity,
  });

  final Color primary;
  final Color secondary;
  final Color tertiary;
  final bool dark;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final strength = (dark ? 0.34 : 0.24) * intensity;
    void glow(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawRect(Rect.fromCircle(center: center, radius: radius), paint);
    }

    // 铺设上/中/下三组大半径柔光团，让整屏滚动的液态玻璃卡片均有柔和色泽可折射。
    glow(Offset(w * 0.12, math.min(120, h * 0.14)), w * 0.82, primary, strength);
    glow(
      Offset(w * 0.94, math.min(60, h * 0.08)),
      w * 0.68,
      secondary,
      strength * 0.66,
    );
    glow(Offset(w * 0.84, h * 0.48), w * 0.78, primary, strength * 0.44);
    glow(Offset(w * 0.16, h * 0.78), w * 0.82, tertiary, strength * 0.32);
  }

  @override
  bool shouldRepaint(covariant _AmbientGlowPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary ||
      oldDelegate.tertiary != tertiary ||
      oldDelegate.dark != dark ||
      oldDelegate.intensity != intensity;
}

/// 给裸 MaterialApp（例如旧单元测试）补上 prism 的 Theme 与 ViewScope。
class PrismBridge extends StatelessWidget {
  const PrismBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget result = child;
    if (!PrismUiScope.availableOf(context)) {
      final media = MediaQuery.of(context);
      final colors = context.colors;
      result = pu.ViewScope(
        size: media.size,
        isMobile: media.size.width < 600,
        child: pu.Theme(data: prismThemeFor(colors), child: result),
      );
      result = Localizations.override(
        context: context,
        delegates: const [ZhUiLocalizations.delegate],
        child: result,
      );
    }
    if (context.findAncestorWidgetOfExactType<pu.MeasureScope>() == null) {
      result = pu.MeasureScope(
        measure: pu.Measure.of(
          context,
          MediaQuery.textScalerOf(context).scale(1),
        ),
        child: result,
      );
    }
    if (context.findAncestorWidgetOfExactType<Material>() == null) {
      result = Material(type: MaterialType.transparency, child: result);
    }
    return result;
  }
}

/// 页面标题遵循 iOS 页级字号和系统列表边距。
class PrismPageBar extends StatelessWidget {
  const PrismPageBar({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.centerTitle = false,
    this.toolbarHeight,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final bool centerTitle;
  final double? toolbarHeight;

  @override
  Widget build(BuildContext context) {
    final margin = pu.ListInsets.of(context).margin;
    final scaler = MediaQuery.textScalerOf(context);
    final safeInsets = MediaQuery.paddingOf(context).horizontal;
    final hasBack = leading != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - safeInsets;
        final edgeInset = width >= 360 ? math.max(margin, 20.0) : margin;
        final titleGap = width >= 360 ? 12.0 : pu.barButtonGap;
        final type = hasBack
            ? pu.AppTextStyle.title3
            : pu.AppTextStyle.pageTitle;
        final titleWidth = scaler.scale(type.size) * 2;
        final actionWidth = math.max(
          0.0,
          width - edgeInset * 2 - titleGap - titleWidth,
        );
        return pu.AppBar(
          leading: hasBack
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(start: edgeInset),
                    child: pu.TonalButtonTheme(
                      glass: pu.LiquidGlassScope.of(context),
                      size: pu.TonalButtonSize.bar,
                      child: SizedBox.square(
                        dimension: pu.listRowMinHeight,
                        child: leading,
                      ),
                    ),
                  ),
                )
              : null,
          titleSpacing: 0,
          title: Padding(
            padding: EdgeInsetsDirectional.only(
              start: hasBack ? 0 : edgeInset,
              end: actions.isEmpty ? edgeInset : titleGap,
            ),
            child: !hasBack && actions.isNotEmpty
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: title,
                  )
                : title,
          ),
          titleTextStyle: type.of(context, emphasized: true),
          centerTitle: centerTitle,
          toolbarHeight: toolbarHeight,
          actions: actions.isEmpty
              ? const []
              : [
                  for (var index = 0; index < actions.length; index++) ...[
                    if (index > 0) const SizedBox(width: pu.barButtonGap),
                    if (!hasBack && actions.length == 1)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: actionWidth),
                        child: actions[index],
                      )
                    else
                      actions[index],
                  ],
                  SizedBox(width: edgeInset),
                ],
        );
      },
    );
  }
}

/// 应用统一页面骨架：prism_ui 的浮动大标题栏 + 原生滚动边缘渐隐。
class PrismPageScaffold extends StatelessWidget {
  const PrismPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.leading,
    this.actions = const [],
    this.titleWidget,
    this.header,
    this.foot,
    this.backgroundColor,
    this.centerTitle = false,
    this.toolbarHeight,
    this.resizeToAvoidBottomInset,
  });

  final String title;
  final Widget body;
  final Widget? leading;
  final List<Widget> actions;
  final Widget? titleWidget;
  final Widget? header;
  final Widget? foot;
  final Color? backgroundColor;
  final bool centerTitle;
  final double? toolbarHeight;
  final bool? resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final page = pu.PrismScaffold(
      bar: pu.ScaffoldBar(
        isCompact: false,
        listenable: _emptyListenable,
        loading: _neverLoading,
        backgroundColor: backgroundColor ?? colors.page,
        builder: (_) => PrismPageBar(
          leading: leading,
          title:
              titleWidget ??
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: actions,
          centerTitle: centerTitle,
          toolbarHeight: toolbarHeight,
        ),
      ),
      headerBuilder: header == null ? null : (_) => header!,
      foot: foot,
      body: PrismAmbientBackground(
        child: pu.LiquidGlassGroup(child: body),
      ),
      backgroundColor: backgroundColor ?? colors.page,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
    );
    return PrismBridge(child: page);
  }
}

/// 页面主滚动区：消费 prism scaffold 的顶栏高度，并给底部悬浮导航留出缓冲。
class PrismPageList extends StatelessWidget {
  const PrismPageList({
    super.key,
    required this.children,
    this.padding,
    this.physics,
    this.controller,
  });

  final List<Widget> children;
  final EdgeInsets? padding;
  final ScrollPhysics? physics;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 标题下方的 24dp 与浮动顶栏的渐隐尾段一致，首个卡片不落在遮罩里。
    final top = media.padding.top + Gaps.xl;
    return ListView(
      controller: controller,
      physics:
          physics ??
          const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding:
          padding ??
          EdgeInsets.only(top: top, bottom: pageBottomInset(context)),
      children: children,
    );
  }
}

/// prism 内容卡：全站默认走 `prism_ui.LiquidGlass` 液态玻璃材质，
/// 「我的」页面、纯色模式、减少动效与高对比度下自动退回 prism 实色表面。
class PrismCard extends StatelessWidget {
  const PrismCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = pu.AppCorner.listGroup,
    this.onPressed,
    this.fill,
    this.margin,
    this.enterAnimated = false,
    this.isSelected = false,
    this.fillsSelection = false,
    this.inert = false,
    this.glass,
    this.glassTint,
    this.glassTintWeight = 0,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onPressed;
  final Color? fill;
  final EdgeInsetsGeometry? margin;
  final bool enterAnimated;
  final bool isSelected;
  final bool fillsSelection;
  final bool inert;

  /// 为 null 时读取 [PrismCardGlassScope]（全站默认 true，「我的」页为 false）。
  final bool? glass;
  final Color? glassTint;
  final double glassTintWeight;

  @override
  Widget build(BuildContext context) {
    final resolvedPadding = padding.resolve(Directionality.of(context));
    final useGlass =
        (glass ?? PrismCardGlassScope.of(context)) &&
        pu.LiquidGlassScope.of(context);
    final interactive = onPressed != null && !inert;
    Widget card;
    if (useGlass) {
      card = _PrismGlassCard(
        radius: radius,
        padding: resolvedPadding,
        onPressed: interactive ? onPressed : null,
        fill: fill,
        tint: glassTint,
        tintWeight: glassTintWeight,
        selected: isSelected,
        fillsSelection: fillsSelection,
        child: child,
      );
      if (enterAnimated) {
        card = pu.FadeScaleEnterBox(child: card);
      }
    } else {
      card = pu.Card(
        onPressed: onPressed,
        radius: radius,
        padding: resolvedPadding,
        fill: fill,
        enterAnimated: enterAnimated,
        isSelected: isSelected,
        fillsSelection: fillsSelection,
        inert: inert,
        child: child,
      );
    }
    if (interactive) {
      card = PrismElasticPress(maxGrowth: 6, maxPull: 2, child: card);
    }
    return margin == null ? card : Padding(padding: margin!, child: card);
  }
}

class _PrismGlassCard extends StatefulWidget {
  const _PrismGlassCard({
    required this.radius,
    required this.padding,
    required this.onPressed,
    required this.fill,
    required this.tint,
    required this.tintWeight,
    required this.selected,
    required this.fillsSelection,
    required this.child,
  });

  final double radius;
  final EdgeInsets padding;
  final VoidCallback? onPressed;
  final Color? fill;
  final Color? tint;
  final double tintWeight;
  final bool selected;
  final bool fillsSelection;
  final Widget child;

  @override
  State<_PrismGlassCard> createState() => _PrismGlassCardState();
}

class _PrismGlassCardState extends State<_PrismGlassCard> {
  final WidgetStatesController _states = WidgetStatesController();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_onStateChanged);
  }

  void _onStateChanged() {
    final next = _states.value.contains(WidgetState.pressed);
    if (next != _pressed && mounted) {
      setState(() => _pressed = next);
    }
  }

  @override
  void dispose() {
    _states.removeListener(_onStateChanged);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final level = context.raisedSurfaceLevel;
    final filledSelected = widget.selected && widget.fillsSelection;
    final style = filledSelected
        ? pu.LiquidGlassStyle.tinted(scheme, scheme.primary)
        : prismCardGlassStyle(
            scheme,
            fill: widget.fill,
            tint: widget.tint,
            tintWeight: widget.tintWeight,
          );
    final shape = pu.AppShape.all(widget.radius);
    final scopedChild = pu.SurfaceScope(level: level, child: widget.child);
    final inner = widget.onPressed == null
        ? Padding(padding: widget.padding, child: scopedChild)
        : pu.PressSurface(
            fill: Colors.transparent,
            shape: shape,
            look: pu.PressLook.ink,
            inkColor: filledSelected ? scheme.onPrimary : null,
            padding: widget.padding,
            onPressed: widget.onPressed,
            selected: widget.selected,
            statesController: _states,
            childFills: true,
            clipsChild: true,
            child: scopedChild,
          );
    return pu.LiquidGlass(
      style: style,
      borderRadius: BorderRadius.circular(widget.radius),
      shadows: prismCardGlassShadows(scheme),
      pressed: _pressed,
      child: inner,
    );
  }
}

/// 全站统一 prism 原生文本输入框：替换 Material `TextField`，使用
/// `pu.TextField` 的平滑圆角输入框、原生选区/放大镜与聚焦渐变过渡。
class PrismTextField extends StatelessWidget {
  const PrismTextField({
    super.key,
    this.fieldKey,
    this.controller,
    this.focusNode,
    this.hintText,
    this.suffixText,
    this.style,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.autofocus = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.bare = false,
  });

  /// 传给内部 `pu.TextField` 的 Key（便于测试与表单定位真实输入控件）。
  final Key? fieldKey;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final String? suffixText;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final TextAlign textAlign;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final bool autofocus;
  final bool autocorrect;
  final bool enableSuggestions;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// 裸输入框模式：去除外框与填充，由外层胶囊/容器承载背景。
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final borderRadius = bare
        ? pu.AppRadius.none
        : pu.AppRadius.all(pu.AppCorner.lg);
    final borderSide = BorderSide(
      color: colors.cardBorder.withValues(alpha: 0.95),
      width: 0.8,
    );
    final shape = pu.AppShape.input.copyWith(
      borderRadius: borderRadius,
      borderSide: bare ? BorderSide.none : borderSide,
    );
    return pu.TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      textAlign: textAlign,
      maxLines: maxLines,
      minLines: minLines,
      maxLength: maxLength,
      autocorrect: autocorrect,
      enableSuggestions: enableSuggestions,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: style ??
          pu.AppTextStyle.subheadline
              .of(context)
              .copyWith(color: colors.text),
      decoration: pu.InputDecoration(
        isCollapsed: bare,
        constraints: bare ? const BoxConstraints() : null,
        hintText: hintText,
        hint: hintText == null
            ? null
            : Text(
                hintText!,
                style: (style ?? pu.AppTextStyle.subheadline.of(context))
                    .copyWith(color: colors.text3),
              ),
        suffixText: suffixText,
        counterText: '',
        filled: !bare,
        fillColor: bare ? Colors.transparent : colors.block,
        border: shape,
        enabledBorder: shape,
        focusedBorder: shape.copyWith(
          borderSide: BorderSide(
            color: colors.primary,
            width: bare ? 0 : 1.4,
          ),
        ),
        contentPadding: bare
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    );
  }
}

/// 分组卡片：内部 ListRow 共用一张超椭圆卡，用细发丝线分隔。
class PrismGroupCard extends StatelessWidget {
  const PrismGroupCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(vertical: 2),
    this.glass,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final bool? glass;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: pu.Divider(height: 1, thickness: 0.5),
          ),
        );
      }
      rows.add(children[i]);
    }
    return PrismCard(
      padding: EdgeInsets.zero,
      glass: glass,
      child: ClipRSuperellipse(
        borderRadius: pu.AppRadius.all(pu.AppCorner.listGroup),
        child: Padding(
          padding: padding,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

/// prism 原生行：统一使用 `PressSurface` 涟漪反馈与 `PrismElasticPress` 弹性触感。
class PrismRow extends StatelessWidget {
  const PrismRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.showChevron = false,
    this.danger = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final row = pu.ListRow(
      leading: leading,
      title: Text(
        title,
        style: danger
            ? TextStyle(color: scheme.error, fontWeight: FontWeight.w500)
            : null,
      ),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing == null && !showChevron
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?trailing,
                if (showChevron)
                  const GlyphIcon(Glyphs.chevronForward, size: 18),
              ],
            ),
    );
    if (onTap == null) return row;
    return PrismElasticPress(
      maxGrowth: 4.5,
      maxPull: 1.5,
      child: pu.PressSurface(
        fill: Colors.transparent,
        shape: pu.AppShape.all(pu.AppCorner.md),
        look: pu.PressLook.ink,
        onPressed: () {
          HapticFeedback.selectionClick();
          onTap!();
        },
        childFills: true,
        child: row,
      ),
    );
  }
}

/// prism 空状态插画：使用应用线描图标，保持原生 EmptyIllustration 的动画。
class PrismEmptyIllustration implements pu.Illustration {
  const PrismEmptyIllustration([this.glyph = _glyphs.box]);

  @override
  final pg.Glyph glyph;

  @override
  bool get isError => false;
}

/// 单色线性图标底托（轨道 A）：浅灰/深灰圆底，无彩色发光。
class PrismIconBadge extends StatelessWidget implements pu.ListLeadingSpace {
  const PrismIconBadge({
    super.key,
    this.icon,
    this.glyph,
    this.danger = false,
    this.size = 38,
  }) : assert(icon != null || glyph != null);

  @override
  pu.ListLeadingFit leadingFitIn(BuildContext context) =>
      const pu.ListLeadingFit.badge();

  final IconData? icon;
  final pg.Glyph? glyph;
  final bool danger;
  final double size;

  static const _tones = [
    pu.GlyphTone.connection,
    pu.GlyphTone.data,
    pu.GlyphTone.settings,
    pu.GlyphTone.system,
  ];

  @override
  Widget build(BuildContext context) {
    final resolved = glyph ?? prismGlyphFor(icon);
    // 非危险项直接使用 prism_ui 的 GlyphBadge：设置行同款着色底托，
    // 同时实现 ListLeadingSpace，使分组列表的标题与图标自动对齐。
    if (!danger && resolved != null) {
      final seed = icon?.codePoint ?? resolved.hashCode;
      return pu.GlyphBadge(
        glyph: resolved,
        tone: _tones[seed.abs() % _tones.length],
      );
    }
    final scheme = pu.Theme.of(context).colorScheme;
    if (!danger) {
      // 没有 prism 字形的 Material 图标也画在与 GlyphBadge 相同的着色底托上，
      // 让设置类列表的图标语言保持一致。
      final seed = icon?.codePoint ?? glyph.hashCode;
      final (plate, ink) = scheme.glyphFills.of(
        _tones[seed.abs() % _tones.length],
      );
      return Container(
        width: pu.listBadgeSize,
        height: pu.listBadgeSize,
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: plate, shape: pu.AppShape.sm),
        child: glyph != null
            ? GlyphIcon(glyph!, size: 20, color: ink, fill: 1)
            : Icon(icon, size: 18, color: ink),
      );
    }
    final color = scheme.error;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: scheme.errorContainer,
        shape: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(999)),
        ),
      ),
      child: glyph != null
          ? GlyphIcon(glyph!, size: size * 0.52, color: color)
          : Icon(icon, size: size * 0.50, color: color),
    );
  }
}

/// prism 顶栏动作按钮：44dp 触控区，统一 `PrismElasticPress` 弹性按压与聚焦环。
class PrismIconAction extends StatelessWidget {
  const PrismIconAction({
    super.key,
    this.icon,
    this.glyph,
    required this.onPressed,
    this.tooltip,
    this.selected = false,
    this.filled = false,
    this.size = 22,
  }) : assert(icon != null || glyph != null);

  final IconData? icon;
  final pg.Glyph? glyph;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool selected;
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final iconColor = filled
        ? scheme.onPrimary
        : (enabled
              ? (selected ? scheme.primary : scheme.onSurface)
              : scheme.onSurface.withValues(alpha: 0.38));
    final child = glyph != null
        ? GlyphIcon(glyph!, size: size, color: iconColor)
        : Icon(icon, size: size, color: iconColor);
    final button = filled
        ? pu.IconButton.filled(
            onPressed: onPressed,
            icon: child,
            tooltip: tooltip,
            style: pu.ButtonStyle.from(
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
            ),
          )
        : pu.IconButton(
            onPressed: onPressed,
            icon: child,
            tooltip: tooltip,
            isSelected: selected,
            style: selected
                ? pu.ButtonStyle.from(
                    foregroundColor: scheme.primary,
                    backgroundColor: scheme.primaryContainer,
                  )
                : null,
          );
    return PrismElasticPress(
      enabled: enabled,
      maxGrowth: 10,
      maxPull: 3.5,
      child: button,
    );
  }
}

/// prism 胶囊按钮（主操作）。
class PrismPrimaryButton extends StatelessWidget {
  const PrismPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.glyph,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final pg.Glyph? glyph;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final button = PrismElasticPress(
      enabled: onPressed != null,
      maxGrowth: 9,
      maxPull: 3.5,
      child: glyph != null
          ? pu.FilledButton.icon(
              onPressed: onPressed,
              icon: GlyphIcon(glyph!, size: 20),
              label: labelWidget,
            )
          : icon != null
          ? pu.FilledButton.icon(
              onPressed: onPressed,
              icon: PrismGlyphOrIcon(icon!, size: 20),
              label: labelWidget,
            )
          : pu.FilledButton(onPressed: onPressed, child: labelWidget),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// prism 次级胶囊按钮。
class PrismSecondaryButton extends StatelessWidget {
  const PrismSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.glyph,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final pg.Glyph? glyph;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final button = PrismElasticPress(
      enabled: onPressed != null,
      maxGrowth: 9,
      maxPull: 3.5,
      child: glyph != null
          ? pu.OutlinedButton.icon(
              onPressed: onPressed,
              icon: GlyphIcon(glyph!, size: 20),
              label: labelWidget,
            )
          : icon != null
          ? pu.OutlinedButton.icon(
              onPressed: onPressed,
              icon: PrismGlyphOrIcon(icon!, size: 20),
              label: labelWidget,
            )
          : pu.OutlinedButton(onPressed: onPressed, child: labelWidget),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 通用 prism 线描字形表；没有映射的图标由调用方退回 Material Icon。
pg.Glyph? prismGlyphFor(IconData? icon) {
  if (icon == null) return null;
  if (icon == Icons.search_rounded || icon == Icons.search) {
    return _glyphs.search;
  }
  if (icon == Icons.close_rounded || icon == Icons.close) return _glyphs.close;
  if (icon == Icons.more_horiz_rounded || icon == Icons.more_horiz) {
    return _glyphs.more;
  }
  if (icon == Icons.add_rounded || icon == Icons.add) return _glyphs.plus;
  if (icon == Icons.chevron_left_rounded) return _glyphs.chevronBack;
  if (icon == Icons.chevron_right_rounded) return _glyphs.chevronForward;
  if (icon == Icons.arrow_back_ios_new_rounded) return _glyphs.chevronBack;
  if (icon == Icons.check_rounded) return _glyphs.check;
  if (icon == Icons.download_rounded || icon == Icons.save_alt_rounded) {
    return _glyphs.download;
  }
  if (icon == Icons.edit_outlined || icon == Icons.edit_rounded) {
    return _glyphs.edit;
  }
  if (icon == Icons.delete_outline_rounded || icon == Icons.delete_outline) {
    return _glyphs.delete;
  }
  if (icon == Icons.undo_rounded) return _glyphs.undo;
  if (icon == Icons.copy_rounded) return _glyphs.copy;
  if (icon == Icons.info_outline_rounded) return _glyphs.info;
  if (icon == Icons.work_outline_rounded || icon == Icons.work_outline) {
    return _glyphs.work;
  }
  if (icon == Icons.payments_outlined) return _glyphs.payments;
  if (icon == Icons.track_changes_rounded) return _glyphs.target;
  if (icon == Icons.dashboard_customize_outlined) return _glyphs.dashboard;
  if (icon == Icons.drag_indicator_rounded) return _glyphs.drag;
  if (icon == Icons.tune_rounded) return _glyphs.tune;
  if (icon == Icons.sell_outlined || icon == Icons.local_offer_outlined) {
    return _glyphs.tag;
  }
  if (icon == Icons.shield_outlined) return _glyphs.shield;
  if (icon == Icons.cloud_off_rounded) return _glyphs.cloudOff;
  if (icon == Icons.palette_outlined) return _glyphs.palette;
  if (icon == Icons.notifications_active_outlined) return _glyphs.bell;
  if (icon == Icons.straighten_rounded) return _glyphs.ruler;
  if (icon == Icons.motion_photos_off_outlined) return _glyphs.eyeOff;
  if (icon == Icons.visibility_outlined) return _glyphs.eye;
  if (icon == Icons.visibility_off_outlined) return _glyphs.eyeOff;
  if (icon == Icons.history_rounded) return _glyphs.history;
  if (icon == Icons.receipt_long_rounded ||
      icon == Icons.receipt_long_outlined) {
    return _glyphs.receipt;
  }
  if (icon == Icons.play_arrow_rounded) return _glyphs.play;
  if (icon == Icons.pause_rounded) return _glyphs.pause;
  if (icon == Icons.lock_outline_rounded) return _glyphs.lock;
  if (icon == Icons.calendar_today_outlined || icon == Icons.today_rounded) {
    return _glyphs.calendar;
  }
  if (icon == Icons.flag_outlined) return _glyphs.flag;
  if (icon == Icons.table_rows_rounded) return _glyphs.rows;
  if (icon == Icons.backspace_outlined) return _glyphs.backspace;
  if (icon == Icons.home_outlined) return _glyphs.home;
  if (icon == Icons.emoji_events_rounded ||
      icon == Icons.workspace_premium_rounded) {
    return _glyphs.medal;
  }
  if (icon == Icons.bar_chart_rounded) return _glyphs.bars;
  if (icon == Icons.show_chart_rounded || icon == Icons.auto_graph_rounded) {
    return _glyphs.lineChart;
  }
  if (icon == Icons.pie_chart_rounded ||
      icon == Icons.pie_chart_outline_rounded) {
    return _glyphs.pie;
  }
  if (icon == Icons.schedule_rounded || icon == Icons.schedule_outlined) {
    return _glyphs.clock;
  }
  if (icon == Icons.account_circle_rounded ||
      icon == Icons.account_circle_outlined) {
    return _glyphs.person;
  }
  if (icon == Icons.account_balance_wallet_rounded ||
      icon == Icons.account_balance_wallet_outlined) {
    return _glyphs.wallet;
  }
  if (icon == Icons.add_card_rounded) return _glyphs.addCard;
  if (icon == Icons.inventory_2_outlined) return _glyphs.box;
  if (icon == Icons.add_rounded) return _glyphs.plus;
  if (icon == Icons.arrow_forward_rounded) return _glyphs.chevronForward;
  if (icon == Icons.expand_more_rounded || icon == Icons.unfold_more_rounded) {
    return _glyphs.chevronDown;
  }
  if (icon == Icons.check_circle_rounded ||
      icon == Icons.check_circle_outline_rounded) {
    return _glyphs.checkCircle;
  }
  if (icon == Icons.error_outline_rounded) return _glyphs.info;
  if (icon == Icons.filter_alt_off_rounded) return _glyphs.close;
  if (icon == Icons.restore_rounded) return _glyphs.history;
  if (icon == Icons.verified_rounded) return _glyphs.medal;
  if (icon == Icons.fullscreen_rounded) return _glyphs.fullscreen;
  return null;
}

/// prism 风格的图标组件：有字形走线描，没有则退回 Material Icon。
class PrismGlyphOrIcon extends StatelessWidget {
  const PrismGlyphOrIcon(this.icon, {super.key, this.size = 22, this.color});

  final IconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final glyph = prismGlyphFor(icon);
    final tint = color ?? pu.Theme.of(context).colorScheme.onSurface;
    if (glyph != null) {
      return GlyphIcon(glyph, size: size, color: tint);
    }
    return Icon(icon, size: size, color: tint);
  }
}

// ignore: camel_case_types
abstract final class _glyphs {
  static const plus = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 5),
      pg.GlyphVertex(12, 19),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(5, 12),
      pg.GlyphVertex(19, 12),
    ], role: pg.GlyphRole.line),
  ]);

  static const chevronBack = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(15.25, 5.5),
      pg.GlyphVertex(8.75, 12, 0.4),
      pg.GlyphVertex(15.25, 18.5),
    ], role: pg.GlyphRole.line),
  ], matchTextDirection: true);

  static const chevronForward = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(8.75, 5.5),
      pg.GlyphVertex(15.25, 12, 0.4),
      pg.GlyphVertex(8.75, 18.5),
    ], role: pg.GlyphRole.line),
  ], matchTextDirection: true);

  static const chevronDown = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(5.5, 8.75),
      pg.GlyphVertex(12, 15.25, 0.4),
      pg.GlyphVertex(18.5, 8.75),
    ], role: pg.GlyphRole.line),
  ]);

  static const search = pg.Glyph([
    pg.GlyphCircle(10.3, 10.3, 6.9, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(15.18, 15.18),
      pg.GlyphVertex(20.6, 20.6),
    ], role: pg.GlyphRole.line),
  ]);

  static const close = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(6, 6),
      pg.GlyphVertex(18, 18),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(18, 6),
      pg.GlyphVertex(6, 18),
    ], role: pg.GlyphRole.line),
  ]);

  static const more = pg.Glyph([
    pg.GlyphCircle(12, 4.2, 1.65, role: pg.GlyphRole.line, solid: true),
    pg.GlyphCircle(12, 12, 1.65, role: pg.GlyphRole.line, solid: true),
    pg.GlyphCircle(12, 19.8, 1.65, role: pg.GlyphRole.line, solid: true),
  ]);

  static const check = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4.8, 12.5),
      pg.GlyphVertex(9.6, 17.3),
      pg.GlyphVertex(19.4, 6.7),
    ], role: pg.GlyphRole.line),
  ]);

  static const checkCircle = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.8, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(7.8, 12.2),
      pg.GlyphVertex(10.7, 15.1),
      pg.GlyphVertex(16.3, 9.2),
    ], role: pg.GlyphRole.line),
  ]);

  static const download = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 3.5),
      pg.GlyphVertex(12, 15.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(7.2, 10.8),
      pg.GlyphVertex(12, 15.6, 0.4),
      pg.GlyphVertex(16.8, 10.8),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4.5, 16.5),
      pg.GlyphVertex(4.5, 20),
      pg.GlyphVertex(19.5, 20),
      pg.GlyphVertex(19.5, 16.5),
    ], role: pg.GlyphRole.line),
  ]);

  static const edit = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(4.5, 19.5),
        pg.GlyphVertex(5.2, 15.3),
        pg.GlyphVertex(16.2, 4.3),
        pg.GlyphVertex(19.7, 7.8),
        pg.GlyphVertex(8.7, 18.8),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
  ]);

  static const delete = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4.5, 6.5),
      pg.GlyphVertex(19.5, 6.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(9.5, 6.5),
      pg.GlyphVertex(9.5, 4.5),
      pg.GlyphVertex(14.5, 4.5),
      pg.GlyphVertex(14.5, 6.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(6.5, 6.5),
      pg.GlyphVertex(7.5, 20),
      pg.GlyphVertex(16.5, 20),
      pg.GlyphVertex(17.5, 6.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(10, 10),
      pg.GlyphVertex(10, 16.5),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(14, 10),
      pg.GlyphVertex(14, 16.5),
    ], role: pg.GlyphRole.detail),
  ]);

  static const undo = pg.Glyph([
    pg.GlyphPath('M8 6L4 10L8 14', role: pg.GlyphRole.line),
    pg.GlyphPath(
      'M4.5 10H14.5A5.5 5.5 0 0 1 14.5 21H9',
      role: pg.GlyphRole.line,
    ),
  ]);

  static const copy = pg.Glyph([
    pg.GlyphBox(8.5, 7.5, 20.5, 21, 2.5),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 16.5),
      pg.GlyphVertex(4, 3, 2.5),
      pg.GlyphVertex(16, 3),
    ], role: pg.GlyphRole.line),
  ]);

  static const info = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.8, role: pg.GlyphRole.line),
    pg.GlyphCircle(12, 7.6, 1.1, role: pg.GlyphRole.line, solid: true),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 10.8),
      pg.GlyphVertex(12, 16.6),
    ], role: pg.GlyphRole.line),
  ]);

  static const work = pg.Glyph([
    pg.GlyphBox(3.5, 7.5, 20.5, 19.5, 2.5),
    pg.GlyphPolyline([
      pg.GlyphVertex(9, 7.5),
      pg.GlyphVertex(9, 5.2),
      pg.GlyphVertex(15, 5.2),
      pg.GlyphVertex(15, 7.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(3.8, 12.5),
      pg.GlyphVertex(20.2, 12.5),
    ], role: pg.GlyphRole.detail),
  ]);

  static const payments = pg.Glyph([
    pg.GlyphBox(3.5, 6, 20.5, 18, 2.5),
    pg.GlyphCircle(12, 12, 2.8, role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(6.5, 12),
      pg.GlyphVertex(7.5, 12),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(16.5, 12),
      pg.GlyphVertex(17.5, 12),
    ], role: pg.GlyphRole.detail),
  ]);

  static const target = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.8, role: pg.GlyphRole.line),
    pg.GlyphCircle(12, 12, 5.1, role: pg.GlyphRole.line),
    pg.GlyphCircle(12, 12, 1.6, role: pg.GlyphRole.line, solid: true),
  ]);

  static const dashboard = pg.Glyph([
    pg.GlyphBox(4, 4, 10.5, 10.5, 2.2, role: pg.GlyphRole.line),
    pg.GlyphBox(13.5, 4, 20, 10.5, 2.2, role: pg.GlyphRole.line),
    pg.GlyphBox(4, 13.5, 10.5, 20, 2.2, role: pg.GlyphRole.line),
    pg.GlyphBox(13.5, 13.5, 20, 20, 2.2, role: pg.GlyphRole.line),
  ]);

  static final drag = pg.Glyph([
    for (final y in [7.0, 12.0, 17.0]) ...[
      pg.GlyphCircle(8.5, y, 1.25, role: pg.GlyphRole.line, solid: true),
      pg.GlyphCircle(15.5, y, 1.25, role: pg.GlyphRole.line, solid: true),
    ],
  ]);

  static const tune = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 7),
      pg.GlyphVertex(20, 7),
    ], role: pg.GlyphRole.line),
    pg.GlyphCircle(9, 7, 2.1, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 12),
      pg.GlyphVertex(20, 12),
    ], role: pg.GlyphRole.line),
    pg.GlyphCircle(15, 12, 2.1, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 17),
      pg.GlyphVertex(20, 17),
    ], role: pg.GlyphRole.line),
    pg.GlyphCircle(8, 17, 2.1, role: pg.GlyphRole.line),
  ]);

  static const tag = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(4, 5),
        pg.GlyphVertex(12, 5),
        pg.GlyphVertex(20, 13),
        pg.GlyphVertex(12.5, 20.5),
        pg.GlyphVertex(4, 12),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
    pg.GlyphCircle(8.5, 9.2, 1.35, role: pg.GlyphRole.line, solid: true),
  ]);

  static const shield = pg.Glyph([
    pg.GlyphPath(
      'M12 3.5L19 6.5V12C19 16.2 16.1 19.3 12 21C7.9 19.3 5 16.2 5 12V6.5Z',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(9, 12.2),
      pg.GlyphVertex(11.2, 14.4),
      pg.GlyphVertex(15.2, 10.2),
    ], role: pg.GlyphRole.line),
  ]);

  static const cloudOff = pg.Glyph([
    pg.GlyphPath(
      'M7.2 18.5H17.5A3.8 3.8 0 0 0 18.2 11A5.8 5.8 0 0 0 9 9.5',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 4),
      pg.GlyphVertex(20, 20),
    ], role: pg.GlyphRole.line),
  ]);

  static const palette = pg.Glyph([
    pg.GlyphPath(
      'M12 3.8C7.2 3.8 3.8 7.2 3.8 12C3.8 16.8 7.2 20.2 12 20.2C13.5 20.2 14.3 19.4 14.3 18.2C14.3 17.5 14 16.9 14 16.2C14 15.3 14.8 14.6 15.8 14.6H17.4C19.1 14.6 20.2 13.5 20.2 11.8C20.2 7.3 16.6 3.8 12 3.8Z',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphCircle(8.2, 10.2, 1.25, role: pg.GlyphRole.line, solid: true),
    pg.GlyphCircle(11.5, 7.5, 1.25, role: pg.GlyphRole.line, solid: true),
    pg.GlyphCircle(15.2, 8.7, 1.25, role: pg.GlyphRole.line, solid: true),
    pg.GlyphCircle(8.6, 14.6, 1.25, role: pg.GlyphRole.line, solid: true),
  ]);

  static const bell = pg.Glyph([
    pg.GlyphPath(
      'M6 17.5H18L16.8 15.8V10.8C16.8 7.8 14.6 5.5 12 5.5C9.4 5.5 7.2 7.8 7.2 10.8V15.8Z',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphArc(12, 18.3, 1.7, 0.15, 2.85, role: pg.GlyphRole.line),
  ]);

  static const ruler = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(4, 15.5),
        pg.GlyphVertex(15.5, 4),
        pg.GlyphVertex(20, 8.5),
        pg.GlyphVertex(8.5, 20),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(8, 11.5),
      pg.GlyphVertex(10, 13.5),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(11, 8.5),
      pg.GlyphVertex(13, 10.5),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(14, 5.5),
      pg.GlyphVertex(16, 7.5),
    ], role: pg.GlyphRole.detail),
  ]);

  static const eye = pg.Glyph([
    pg.GlyphPath(
      'M3.01 11.32A10.08 10.08 0 0 1 20.99 11.32A1.5 1.5 0 0 1 20.99 12.68A10.08 10.08 0 0 1 3.01 12.68A1.5 1.5 0 0 1 3.01 11.32Z',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphCircle(12, 12, 2.8, role: pg.GlyphRole.detail),
  ]);

  static const eyeOff = pg.Glyph([
    pg.GlyphPath(
      'M10.95 5.86A10.08 10.08 0 0 1 20.99 11.32A1.5 1.5 0 0 1 20.99 12.68A10.08 10.08 0 0 1 19.71 14.62',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPath(
      'M16.92 16.92A10.08 10.08 0 0 1 3.01 12.68A1.5 1.5 0 0 1 3.01 11.32A10.08 10.08 0 0 1 7.08 7.08',
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 4),
      pg.GlyphVertex(20, 20),
    ], role: pg.GlyphRole.line),
  ]);

  static const history = pg.Glyph([
    pg.GlyphArc(12, 12, 8.5, -0.35, 5.95, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 7.5),
      pg.GlyphVertex(12, 12),
      pg.GlyphVertex(15.3, 14),
    ], role: pg.GlyphRole.line),
  ]);

  static const receipt = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(5.5, 3.8),
        pg.GlyphVertex(18.5, 3.8),
        pg.GlyphVertex(18.5, 20.2),
        pg.GlyphVertex(15.5, 18.2),
        pg.GlyphVertex(12, 20.2),
        pg.GlyphVertex(8.5, 18.2),
        pg.GlyphVertex(5.5, 20.2),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(8.5, 8),
      pg.GlyphVertex(15.5, 8),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(8.5, 12),
      pg.GlyphVertex(15.5, 12),
    ], role: pg.GlyphRole.detail),
  ]);

  static const play = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(8, 5.5),
        pg.GlyphVertex(18.5, 12),
        pg.GlyphVertex(8, 18.5),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
  ]);

  static const pause = pg.Glyph([
    pg.GlyphBox(7, 5, 10.3, 19, 1.2, role: pg.GlyphRole.line),
    pg.GlyphBox(13.7, 5, 17, 19, 1.2, role: pg.GlyphRole.line),
  ]);

  static const lock = pg.Glyph([
    pg.GlyphBox(5.5, 10.5, 18.5, 20.5, 2.8, role: pg.GlyphRole.line),
    pg.GlyphArc(12, 10.5, 4.2, 3.14, 3.14, role: pg.GlyphRole.line),
    pg.GlyphCircle(12, 15.5, 1.2, role: pg.GlyphRole.line, solid: true),
  ]);

  static const calendar = pg.Glyph([
    pg.GlyphBox(4, 5.5, 20, 20, 2.5, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4.5, 10),
      pg.GlyphVertex(19.5, 10),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(8, 3.5),
      pg.GlyphVertex(8, 7),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(16, 3.5),
      pg.GlyphVertex(16, 7),
    ], role: pg.GlyphRole.line),
  ]);

  static const flag = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(6, 20),
      pg.GlyphVertex(6, 4),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(6, 4.5),
      pg.GlyphVertex(18.5, 4.5),
      pg.GlyphVertex(15.5, 8.8),
      pg.GlyphVertex(18.5, 13.2),
      pg.GlyphVertex(6, 13.2),
    ], role: pg.GlyphRole.line),
  ]);

  static const rows = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 7),
      pg.GlyphVertex(20, 7),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 12),
      pg.GlyphVertex(20, 12),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 17),
      pg.GlyphVertex(20, 17),
    ], role: pg.GlyphRole.line),
  ]);

  static const backspace = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(8.5, 5.5),
        pg.GlyphVertex(20, 5.5),
        pg.GlyphVertex(20, 18.5),
        pg.GlyphVertex(8.5, 18.5),
        pg.GlyphVertex(3.5, 12),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 9.5),
      pg.GlyphVertex(16.5, 14.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(16.5, 9.5),
      pg.GlyphVertex(12, 14.5),
    ], role: pg.GlyphRole.line),
  ]);

  static const home = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 11),
      pg.GlyphVertex(12, 4),
      pg.GlyphVertex(20, 11),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(6, 9.8),
      pg.GlyphVertex(6, 20),
      pg.GlyphVertex(18, 20),
      pg.GlyphVertex(18, 9.8),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(10, 20),
      pg.GlyphVertex(10, 14),
      pg.GlyphVertex(14, 14),
      pg.GlyphVertex(14, 20),
    ], role: pg.GlyphRole.line),
  ]);

  static const medal = pg.Glyph([
    pg.GlyphCircle(12, 9.5, 5.2, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(8.2, 14),
      pg.GlyphVertex(6.5, 20.5),
      pg.GlyphVertex(12, 17.8),
      pg.GlyphVertex(17.5, 20.5),
      pg.GlyphVertex(15.8, 14),
    ], role: pg.GlyphRole.line),
  ]);

  static const bars = pg.Glyph([
    pg.GlyphBox(4, 13.5, 8.2, 20, 1.3, role: pg.GlyphRole.line),
    pg.GlyphBox(9.9, 9, 14.1, 20, 1.3, role: pg.GlyphRole.line),
    pg.GlyphBox(15.8, 4.5, 20, 20, 1.3, role: pg.GlyphRole.line),
  ]);

  static const lineChart = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 17.5),
      pg.GlyphVertex(9, 12),
      pg.GlyphVertex(13, 14.5),
      pg.GlyphVertex(20, 6),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 20),
      pg.GlyphVertex(20, 20),
    ], role: pg.GlyphRole.detail),
  ]);

  static const pie = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.6, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 3.4),
      pg.GlyphVertex(12, 12),
      pg.GlyphVertex(20.6, 12),
    ], role: pg.GlyphRole.line),
  ]);

  static const clock = pg.Glyph([
    pg.GlyphCircle(12, 12, 8.4, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 7.2),
      pg.GlyphVertex(12, 12),
      pg.GlyphVertex(15.6, 14.2),
    ], role: pg.GlyphRole.line),
  ]);

  static const person = pg.Glyph([
    pg.GlyphCircle(12, 8.2, 3.5, role: pg.GlyphRole.line),
    pg.GlyphArc(12, 20.3, 6.4, 3.55, 2.35, role: pg.GlyphRole.line),
  ]);

  static const wallet = pg.Glyph([
    pg.GlyphBox(3.5, 6, 20.5, 18.5, 3, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(3.8, 10),
      pg.GlyphVertex(20.2, 10),
    ], role: pg.GlyphRole.line),
    pg.GlyphCircle(16.2, 14.2, 1.4, role: pg.GlyphRole.line, solid: true),
  ]);

  static const addCard = pg.Glyph([
    pg.GlyphBox(3.5, 6, 18.5, 18, 2.5, role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(3.8, 10),
      pg.GlyphVertex(18.2, 10),
    ], role: pg.GlyphRole.detail),
    pg.GlyphPolyline([
      pg.GlyphVertex(18.5, 14.5),
      pg.GlyphVertex(22, 14.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(20.25, 12.75),
      pg.GlyphVertex(20.25, 16.25),
    ], role: pg.GlyphRole.line),
  ]);

  static const box = pg.Glyph([
    pg.GlyphPolyline(
      [
        pg.GlyphVertex(4, 7.5),
        pg.GlyphVertex(12, 4),
        pg.GlyphVertex(20, 7.5),
        pg.GlyphVertex(20, 16.5),
        pg.GlyphVertex(12, 20),
        pg.GlyphVertex(4, 16.5),
      ],
      closed: true,
      role: pg.GlyphRole.line,
    ),
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 7.5),
      pg.GlyphVertex(12, 11.2),
      pg.GlyphVertex(20, 7.5),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(12, 11.2),
      pg.GlyphVertex(12, 20),
    ], role: pg.GlyphRole.line),
  ]);

  static const fullscreen = pg.Glyph([
    pg.GlyphPolyline([
      pg.GlyphVertex(4, 9),
      pg.GlyphVertex(4, 4),
      pg.GlyphVertex(9, 4),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(15, 4),
      pg.GlyphVertex(20, 4),
      pg.GlyphVertex(20, 9),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(20, 15),
      pg.GlyphVertex(20, 20),
      pg.GlyphVertex(15, 20),
    ], role: pg.GlyphRole.line),
    pg.GlyphPolyline([
      pg.GlyphVertex(9, 20),
      pg.GlyphVertex(4, 20),
      pg.GlyphVertex(4, 15),
    ], role: pg.GlyphRole.line),
  ]);
}
