/// 时页的 prism_ui 前端基础组件。
///
/// 旧的 fluid_glass / 自绘顶栏与卡片不再参与新页面；本文件提供与页面
/// 语义对齐的 prism 包装，页面层只组合这些组件与 [PrismPageScaffold]。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Colors, IconData, Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/formatters.dart';
import '../core/motion.dart';
import '../core/theme_tokens.dart';
import '../data/dates.dart';
import 'prism_kit.dart';
import 'status_bar.dart';
import 'toast.dart';

export 'prism_kit.dart';

/// prism 页面容器：正文铺满页面，顶栏等浮层由 [overlays] 叠在上方。
class LiquidBackdropScaffold extends StatelessWidget {
  const LiquidBackdropScaffold({
    super.key,
    required this.body,
    required this.overlays,
  });

  final Widget body;
  final List<Widget> overlays;

  @override
  Widget build(BuildContext context) {
    return PrismBridge(
      child: PrismAmbientBackground(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: pu.LiquidGlassGroup(child: body)),
            ...overlays,
          ],
        ),
      ),
    );
  }
}

/// prism 页面内容卡。
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = pu.AppCorner.listGroup,
    this.onTap,
    this.margin,
    this.bordered = false,
    this.flat = false,
    this.color,
    this.glass,
    this.glassTint,
    this.glassTintWeight = 0,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final bool bordered;
  final bool flat;
  final Color? color;
  final bool? glass;
  final Color? glassTint;
  final double glassTintWeight;

  @override
  Widget build(BuildContext context) {
    return PrismCard(
      padding: padding,
      radius: radius,
      onPressed: onTap,
      fill: color,
      margin: margin,
      glass: glass,
      glassTint: glassTint,
      glassTintWeight: glassTintWeight,
      child: child,
    );
  }
}

/// prism 风格主视觉卡：玻璃开启（且不在「我的」等禁用作用域内）时使用
/// 主题微染的 `pu.LiquidGlass` 液态玻璃材质；否则回退纯净渐变压光实色卡。
class PrismTonalCard extends StatefulWidget {
  const PrismTonalCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = pu.AppCorner.xxl,
    this.onTap,
    this.tint = 1.0,
    this.accent,
    this.shadow = true,
    this.glass,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final double tint;
  final Color? accent;
  final bool shadow;
  final bool? glass;

  @override
  State<PrismTonalCard> createState() => _PrismTonalCardState();
}

class _PrismTonalCardState extends State<PrismTonalCard> {
  final WidgetStatesController _states = WidgetStatesController();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_syncPressed);
  }

  void _syncPressed() {
    final next = _states.value.contains(WidgetState.pressed);
    if (next != _pressed && mounted) {
      setState(() => _pressed = next);
    }
  }

  @override
  void dispose() {
    _states.removeListener(_syncPressed);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = pu.Theme.of(context).colorScheme;
    final tone = widget.accent ?? colors.primary;
    final useGlass =
        (widget.glass ?? PrismCardGlassScope.of(context)) &&
        pu.LiquidGlassScope.of(context);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.all(Radius.circular(widget.radius)),
      side: BorderSide(
        color: Color.lerp(colors.cardBorder, tone, 0.16)!,
        width: 0.8,
      ),
    );
    final glowLayer = Stack(
      children: [
        Positioned(
          top: -90,
          right: -60,
          child: IgnorePointer(
            child: Container(
              width: 230,
              height: 230,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    tone.withValues(
                      alpha: useGlass
                          ? (colors.isDark ? 0.22 : 0.15)
                          : (colors.isDark ? 0.2 : 0.14),
                    ),
                    tone.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(padding: widget.padding, child: widget.child),
      ],
    );

    if (useGlass) {
      final level = context.raisedSurfaceLevel;
      final scoped = pu.SurfaceScope(level: level, child: glowLayer);
      final body = widget.onTap == null
          ? ClipRSuperellipse(
              borderRadius: BorderRadius.circular(widget.radius),
              child: scoped,
            )
          : pu.PressSurface(
              fill: Colors.transparent,
              shape: pu.AppShape.all(widget.radius),
              look: pu.PressLook.ink,
              onPressed: () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
              statesController: _states,
              childFills: true,
              clipsChild: true,
              child: scoped,
            );
      final glassCard = pu.LiquidGlass(
        style: prismCardGlassStyle(
          scheme,
          tint: tone,
          tintWeight: (colors.isDark ? 0.18 : 0.12) * widget.tint,
        ),
        borderRadius: BorderRadius.circular(widget.radius),
        shadows: widget.shadow ? prismCardGlassShadows(scheme) : const [],
        pressed: _pressed,
        child: body,
      );
      if (widget.onTap == null) return glassCard;
      return PrismElasticPress(maxGrowth: 6, maxPull: 2, child: glassCard);
    }

    final top = Color.lerp(
      colors.card,
      tone,
      (colors.isDark ? 0.15 : 0.11) * widget.tint,
    )!;
    final bottom = Color.lerp(
      colors.card,
      tone,
      (colors.isDark ? 0.04 : 0.025) * widget.tint,
    )!;
    final content = ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: glowLayer,
    );
    final surface = DecoratedBox(
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
        shape: shape,
        shadows: widget.shadow
            ? [
                BoxShadow(
                  color: Color.lerp(Colors.black, tone, 0.45)!.withValues(
                    alpha: colors.isDark ? 0.16 : 0.045,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: content,
    );
    if (widget.onTap == null) return surface;
    return PrismElasticPress(
      maxGrowth: 6,
      maxPull: 2,
      child: pu.PressSurface(
        fill: Colors.transparent,
        shape: pu.AppShape.all(widget.radius),
        look: pu.PressLook.ink,
        onPressed: () {
          HapticFeedback.selectionClick();
          widget.onTap!();
        },
        childFills: true,
        clipsChild: true,
        child: surface,
      ),
    );
  }
}

/// 通用可按压区域：统一使用 prism 原生 [pu.PressSurface]（涟漪/高光/滚动防误触）
/// 与 [PrismElasticPress] 物理弹簧弹性动效。
class Pressable extends StatelessWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.haptic = true,
    this.shape,
    this.radius = 12,
    this.pressedScale = 1,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool haptic;
  final ShapeBorder? shape;
  final double radius;
  final double pressedScale;

  @override
  Widget build(BuildContext context) {
    final outlined = shape is OutlinedBorder
        ? shape! as OutlinedBorder
        : pu.AppShape.all(radius);
    final interactive = onTap != null;
    final surface = pu.PressSurface(
      fill: Colors.transparent,
      shape: outlined,
      look: pu.PressLook.ink,
      onPressed: !interactive
          ? null
          : () {
              if (haptic) HapticFeedback.selectionClick();
              onTap!();
            },
      childFills: true,
      child: child,
    );
    if (!interactive) return surface;
    // 按原先 pressedScale 的幅度折算 prism 弹性膨起量：普通按钮轻快回弹，
    // 全宽卡片克制微弹，视觉语言与 prism_ui 完全统一。
    final strength = (1.0 - pressedScale).clamp(0.0, 0.14);
    final maxGrowth = pressedScale == 1 ? 6.0 : (5.0 + strength * 60.0);
    final maxPull = pressedScale == 1 ? 2.0 : (2.0 + strength * 25.0);
    return PrismElasticPress(
      maxGrowth: maxGrowth,
      maxPull: maxPull,
      child: surface,
    );
  }
}

/// 数字滚动文本：数值变化时按终值精度量化插值，避免闪现假小数。
class AnimatedNumericText extends StatefulWidget {
  const AnimatedNumericText({
    super.key,
    required this.value,
    required this.formatter,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.softWrap = false,
    this.duration = const Duration(milliseconds: 320),
    this.curve,
  });

  final num value;
  final String Function(num value) formatter;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool softWrap;
  final Duration duration;
  final Curve? curve;

  @override
  State<AnimatedNumericText> createState() => _AnimatedNumericTextState();
}

class _AnimatedNumericTextState extends State<AnimatedNumericText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late double _from = widget.value.toDouble();
  late double _to = widget.value.toDouble();
  late double _shown = _to;

  @override
  void didUpdateWidget(covariant AnimatedNumericText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _controller.duration = motionDuration(
      widget.duration,
      disableAnimations: disable,
    );
    setState(() {
      _from = _shown;
      _to = widget.value.toDouble();
    });
    if (disable) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _quantize(double value) {
    final integral =
        _from == _from.roundToDouble() && _to == _to.roundToDouble();
    if (integral) return value.roundToDouble();
    final match = RegExp(r'\.(\d+)').firstMatch(widget.formatter(_to));
    final decimals = (match?.group(1)?.length ?? 0).clamp(0, 6);
    if (decimals == 0) return value.roundToDouble();
    final factor = math.pow(10, decimals).toDouble();
    return (value * factor).round() / factor;
  }

  @override
  Widget build(BuildContext context) {
    final resolved = (widget.style ?? DefaultTextStyle.of(context).style)
        .copyWith(fontFeatures: tabularFigures);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        final t = (widget.curve ?? Curves.easeOutCubic).transform(
          _controller.value,
        );
        final raw = _from + (_to - _from) * t;
        _shown = _controller.isAnimating ? raw : _to;
        return Text(
          widget.formatter(disable ? _to : _quantize(_shown)),
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          softWrap: widget.softWrap,
          style: resolved,
        );
      },
    );
  }
}

/// 逐位滚轮数字文本。
class RollingDigitsText extends StatelessWidget {
  const RollingDigitsText({
    super.key,
    required this.text,
    required this.style,
    this.ascending = true,
    this.duration = const Duration(milliseconds: 180),
  });

  final String text;
  final TextStyle style;
  final bool ascending;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final resolved = style.copyWith(fontFeatures: tabularFigures);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Text(text, maxLines: 1, style: resolved),
    );
  }
}

/// prism 主按钮。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = danger
        ? pu.ButtonStyle.from(
            backgroundColor: colors.expense,
            foregroundColor: Colors.white,
          )
        : null;
    final button = PrismElasticPress(
      enabled: onPressed != null,
      maxGrowth: 9,
      maxPull: 3.5,
      child: pu.FilledButton(
        onPressed: onPressed,
        style: style,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              PrismGlyphOrIcon(icon!, size: 20),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// prism 次级按钮。
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = danger
        ? pu.ButtonStyle.from(foregroundColor: colors.expense)
        : null;
    final button = PrismElasticPress(
      enabled: onPressed != null,
      maxGrowth: 9,
      maxPull: 3.5,
      child: pu.OutlinedButton(
        onPressed: onPressed,
        style: style,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              PrismGlyphOrIcon(icon!, size: 20),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 顶栏/浮层玻璃胶囊。
class HeaderGlassSurface extends StatelessWidget {
  const HeaderGlassSurface({
    super.key,
    required this.child,
    this.height = 36,
    this.radius = pu.AppCorner.full,
    this.padding = EdgeInsets.zero,
    this.selected = false,
    this.bright = false,
    this.interactive = false,
  });

  final Widget child;
  final double height;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool selected;
  final bool bright;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final glassEnabled = pu.LiquidGlassScope.of(context);
    final content = Padding(padding: padding, child: child);
    final surface = glassEnabled
        ? pu.LiquidGlass(
            style: selected
                ? pu.LiquidGlassStyle.tinted(scheme, scheme.primary)
                : pu.LiquidGlassStyle.regular(scheme),
            borderRadius: BorderRadius.circular(radius >= 999 ? 999 : radius),
            shadows: pu.dockShadows(scheme),
            child: SizedBox(height: height, child: content),
          )
        : pu.Card(
            radius: radius >= 999 ? 999 : radius,
            padding: EdgeInsets.zero,
            fill: context.colors.block,
            child: SizedBox(height: height, child: content),
          );
    if (!interactive) return surface;
    return PrismElasticPress(maxGrowth: 8, maxPull: 3.5, child: surface);
  }
}

/// 顶栏图标动作。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.selected = false,
    this.iconSize = 18,
    this.size = 44,
    this.radius = pu.AppCorner.full,
    this.bright = true,
    this.iconOffset = Offset.zero,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool selected;
  final double iconSize;
  final double size;
  final double radius;
  final bool bright;
  final Offset iconOffset;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: PrismIconAction(
        icon: icon,
        onPressed: onTap,
        tooltip: tooltip,
        selected: selected,
        size: iconSize,
      ),
    );
  }
}

/// 顶栏动作组：prism 玻璃/表面胶囊内排列多个 44dp 图标按钮。
class GlassActionGroup extends StatelessWidget {
  const GlassActionGroup({super.key, required this.children, this.height = 44});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) {
    return HeaderGlassSurface(
      height: height,
      radius: pu.AppCorner.full,
      interactive: true,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasMonth =
              children.isNotEmpty && children.first is MonthSwitchPill;
          final fixedSlots = hasMonth ? children.length + 1 : children.length;
          final minNeeded =
              fixedSlots * pu.listRowMinHeight + (hasMonth ? 44.0 : 0.0);
          if (constraints.hasBoundedWidth && constraints.maxWidth < minNeeded) {
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in children)
                    if (item is MonthSwitchPill)
                      item
                    else
                      SizedBox.square(
                        dimension: pu.listRowMinHeight,
                        child: item,
                      ),
                ],
              ),
            );
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, item) in children.indexed)
                if (index == 0 && item is MonthSwitchPill)
                  Flexible(child: item)
                else
                  SizedBox.square(dimension: pu.listRowMinHeight, child: item),
            ],
          );
        },
      ),
    );
  }
}

class GlassGroupIconAction extends StatelessWidget {
  const GlassGroupIconAction({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.selected = false,
    this.iconSize = 20,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool selected;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 44,
      child: PrismIconAction(
        icon: icon,
        onPressed: onTap,
        tooltip: tooltip,
        selected: selected,
        size: iconSize,
      ),
    );
  }
}

class BarActionButton extends GlassIconButton {
  const BarActionButton({
    super.key,
    required super.icon,
    super.onTap,
    super.tooltip,
    super.selected,
    super.iconSize,
    super.size,
    super.radius,
    super.bright,
  });
}

/// 撤销条：prism 卡片 + 主色文字按钮（倒计时由调用方负责移除）。
class UndoBar extends StatelessWidget {
  const UndoBar({
    super.key,
    required this.message,
    required this.onUndo,
    this.seconds = 6,
  });

  final String message;
  final VoidCallback onUndo;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
        radius: pu.AppCorner.full,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: pu.AppTextStyle.subheadline.of(context),
                ),
              ),
            ),
            TextActionButton(label: '撤销', onPressed: onUndo),
          ],
        ),
      ),
    );
  }
}

/// 设置/导航行：prism ListRow + 统一弹性按压与表面涟漪。
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
    this.onTap,
    this.showChevron = false,
    this.danger = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return PrismRow(
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      leading: leading,
      onTap: onTap,
      showChevron: showChevron,
      danger: danger,
    );
  }
}

class TextActionButton extends StatelessWidget {
  const TextActionButton({super.key, required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return PrismElasticPress(
      enabled: onPressed != null,
      maxGrowth: 8,
      maxPull: 3,
      child: pu.TextButton(
        onPressed: onPressed,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// prism 分段选择控件。
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
    required this.labelOf,
    this.accentActive = false,
  });

  final List<T> values;
  final T selected;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;
  final bool accentActive;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    return pu.SegmentedControl<T>(
      segments: [for (final value in values) (value, labelOf(value))],
      value: selected,
      onChanged: onChanged,
    );
  }
}

/// 页面画布：prism Surface 的页面层颜色 + 状态栏样式。
class AppPageBackground extends StatelessWidget {
  const AppPageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return StatusBarScope(
      child: PrismAmbientBackground(child: child),
    );
  }
}

/// prism 开关行。
class LiquidSwitchRow extends StatelessWidget {
  const LiquidSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.onDisabledTap,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onDisabledTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return PrismRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      onTap: enabled ? () => onChanged!(!value) : onDisabledTap,
      trailing: IgnorePointer(
        ignoring: !enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: pu.Switch(
            value: value,
            onChanged: onChanged,
            semanticLabel: title,
          ),
        ),
      ),
    );
  }
}

/// prism 分组标题：InfoHeader 的 headline + 页面内边距。
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return pu.InfoHeader(
      info: pu.Info(label: title),
      actions: trailing == null ? const [] : [trailing!],
    );
  }
}

/// 月份切换胶囊：prism 图标按钮 + 连续超椭圆表面。
class MonthSwitchPill extends StatelessWidget {
  const MonthSwitchPill({
    super.key,
    required this.month,
    required this.onChanged,
    required this.onPick,
    this.embedded = false,
  });

  final String month;
  final ValueChanged<String> onChanged;
  final VoidCallback onPick;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final parsed = parseMonthKey(month);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.15;
    final currentYear = DateTime.now().year;
    final label = parsed == null
        ? formatMonthLabel(month)
        : parsed.year == currentYear
        ? '${parsed.month}月'
        : compact
        ? '${parsed.year % 100}/${parsed.month}'
        : '${parsed.year}年${parsed.month}月';
    final prev = shiftMonth(month, -1);
    final next = shiftMonth(month, 1);
    final canGoPrev = parseMonthKey(prev) != null;
    final canGoNext = parseMonthKey(next) != null;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 44,
          child: PrismIconAction(
            glyph: prismGlyphFor(Icons.chevron_left_rounded),
            tooltip: '上个月',
            onPressed: canGoPrev ? () => onChanged(prev) : null,
          ),
        ),
        Flexible(
          child: Semantics(
            button: true,
            label: '${formatMonthLabel(month)}，选择月份',
            child: PrismElasticPress(
              maxGrowth: 8,
              maxPull: 3,
              child: pu.PressSurface(
                fill: Colors.transparent,
                shape: pu.AppShape.full,
                look: pu.PressLook.ink,
                onPressed: onPick,
                childFills: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: pu.listRowMinHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: SizedBox(
                      height: pu.listRowMinHeight,
                      child: Center(
                        widthFactor: 1,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: AnimatedMonthLabel(
                            label: label,
                            style: pu.AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox.square(
          dimension: 44,
          child: PrismIconAction(
            glyph: prismGlyphFor(Icons.chevron_right_rounded),
            tooltip: '下个月',
            onPressed: canGoNext ? () => onChanged(next) : null,
          ),
        ),
      ],
    );
    if (embedded) return SizedBox(height: 44, child: content);
    return HeaderGlassSurface(
      height: 44,
      radius: pu.AppCorner.full,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: content,
    );
  }
}

/// 零时长动画直接排版，避免布局期间启动零时长动画。
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.duration,
    required this.child,
    this.curve = Curves.easeOutCubic,
    this.alignment = Alignment.topCenter,
  });

  final Duration duration;
  final Widget child;
  final Curve curve;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      duration: duration,
      curve: curve,
      alignment: alignment,
      child: child,
    );
  }
}

/// 月份文本两段式交叉切换：同一时刻只显示一份，杜绝重叠。
class AnimatedMonthLabel extends StatefulWidget {
  const AnimatedMonthLabel({
    super.key,
    required this.label,
    required this.style,
    this.alignment = Alignment.centerLeft,
    this.textAlign = TextAlign.start,
  });

  final String label;
  final TextStyle style;
  final Alignment alignment;
  final TextAlign textAlign;

  @override
  State<AnimatedMonthLabel> createState() => _AnimatedMonthLabelState();
}

class _AnimatedMonthLabelState extends State<AnimatedMonthLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late String _current = widget.label;
  String? _previous;

  @override
  void didUpdateWidget(covariant AnimatedMonthLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label == widget.label) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      setState(() {
        _previous = null;
        _current = widget.label;
      });
      _controller.value = 1;
      return;
    }
    setState(() {
      _previous = _current;
      _current = widget.label;
    });
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return MotionSize(
      duration: disable ? Duration.zero : const Duration(milliseconds: 220),
      alignment: widget.alignment,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final previousVisible = !disable && _previous != null && t < 0.45;
          final opacity = previousVisible
              ? (1 - t / 0.45).clamp(0.0, 1.0)
              : ((t - 0.45) / 0.55).clamp(0.0, 1.0);
          final text = previousVisible ? _previous! : _current;
          return Opacity(
            opacity: disable ? 1 : opacity,
            child: Text(
              text,
              key: ValueKey(previousVisible ? 'prev-$text' : 'cur-$text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: widget.textAlign,
              style: widget.style,
            ),
          );
        },
      ),
    );
  }
}

/// 首屏区块入场：prism 的淡入 + 轻位移。
class RevealOnMount extends StatefulWidget {
  const RevealOnMount({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 280),
    this.offset = 12,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offset;

  @override
  State<RevealOnMount> createState() => _RevealOnMountState();
}

class _RevealOnMountState extends State<RevealOnMount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _controller.value = 1;
      return;
    }
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) return widget.child;
    return pu.FadeSlideEnterTransition(
      animation: _controller,
      distance: widget.offset,
      axis: Axis.vertical,
      child: widget.child,
    );
  }
}

void showArchiveReadOnlyMessage(BuildContext context) {
  AppToast.show(
    context,
    '存档损坏，当前为只读，请到「我的 → 数据与备份」导入备份',
    tone: AppToastTone.warning,
    duration: const Duration(seconds: 3),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.description,
    this.action,
  });

  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return pu.NullStatus(
      label: title,
      description: description,
      action: action,
      illustration: const PrismEmptyIllustration(),
    );
  }
}

/// 数字输入：prism TextField + 圆角输入表面，保留旧输入清洗规则。
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.controller,
    this.hintText,
    this.suffixText,
    this.autofocus = false,
    this.focusNode,
    this.onSubmitted,
    this.allowDecimal = true,
    this.fontSize = 22,
    this.textAlign = TextAlign.start,
  });

  final TextEditingController controller;
  final String? hintText;
  final String? suffixText;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final bool allowDecimal;
  final double fontSize;
  final TextAlign textAlign;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = pu.AppShape.input.copyWith(
      borderRadius: pu.AppRadius.lg,
      borderSide: BorderSide(color: colors.cardBorder, width: 0.8),
    );
    return pu.TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onSubmitted: widget.onSubmitted,
      textAlign: widget.textAlign,
      keyboardType: TextInputType.numberWithOptions(
        decimal: widget.allowDecimal,
      ),
      inputFormatters: [
        if (widget.allowDecimal)
          TextInputFormatter.withFunction((oldValue, newValue) {
            final raw = newValue.text;
            final text = raw.replaceAll(RegExp(r'[,\s，]'), '');
            if (text.isEmpty) {
              return newValue.copyWith(
                text: '',
                selection: const TextSelection.collapsed(offset: 0),
              );
            }
            if ('.'.allMatches(text).length > 1) return oldValue;
            final match = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(text);
            if (match == null) return oldValue;
            final integerPart = match.group(1) ?? '';
            final decimalPart = match.group(2);
            final cappedInteger = integerPart.length > 9
                ? integerPart.substring(0, 9)
                : integerPart;
            final cappedDecimal = decimalPart == null
                ? null
                : (decimalPart.length > 2
                      ? decimalPart.substring(0, 2)
                      : decimalPart);
            final cleaned = cappedDecimal == null
                ? cappedInteger
                : '$cappedInteger.$cappedDecimal';
            if (cleaned == raw) return newValue;
            return newValue.copyWith(
              text: cleaned,
              selection: TextSelection.collapsed(offset: cleaned.length),
            );
          })
        else
          FilteringTextInputFormatter.digitsOnly,
      ],
      autocorrect: false,
      enableSuggestions: false,
      style: pu.AppTextStyle.custom(
        context,
        size: widget.fontSize,
        leading: widget.fontSize * 1.25,
        weight: FontWeight.w600,
      ).copyWith(color: colors.text, fontFeatures: tabularFigures),
      decoration: pu.InputDecoration(
        hint: widget.hintText == null
            ? null
            : Text(
                widget.hintText!,
                style: pu.AppTextStyle.title3
                    .of(context)
                    .copyWith(color: colors.text3),
              ),
        suffixText: widget.suffixText,
        suffix: widget.suffixText == null
            ? null
            : Text(
                widget.suffixText!,
                style: pu.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: colors.text2),
              ),
        filled: true,
        fillColor: colors.block,
        border: shape,
        enabledBorder: shape,
        focusedBorder: shape.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
    );
  }
}
