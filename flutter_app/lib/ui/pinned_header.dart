/// 液态玻璃吸顶顶栏：渐进模糊、悬浮折射操作与水滴胶囊搜索。
library;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/motion.dart';
import '../core/theme_tokens.dart';
import 'widgets.dart';

const double _headerFadeOverhang = 12;

/// 顶部渐进式可变模糊遮罩：
/// 严格按系统状态栏实际高度（[topInset]）锚定顶部清晰保护区，向下以多段平滑缓出曲线
/// 自然融化进背景，避免阶梯断层、折痕或静止时遮盖首张卡片。
class _HeaderScrim extends StatelessWidget {
  const _HeaderScrim({
    required this.topInset,
    required this.scrimHeight,
    this.scrollProgress = 0,
  });

  final double topInset;
  final double scrimHeight;
  final double scrollProgress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.maybeOf(context);
    final highContrast = media?.highContrast ?? false;
    if (highContrast) return ColoredBox(color: colors.page);

    final disable = media?.disableAnimations ?? false;
    final backdrop = AppBackdropScope.of(context);
    final quality =
        GlassQualityScope.maybeOf(context) ?? GlassDeviceTier.instance.quality;
    final useLiveBlur =
        backdrop != nativeBackdrop &&
        !disable &&
        quality == GlassQuality.liquid;

    final base = colors.page;
    final safeHeight = scrimHeight > 0 ? scrimHeight : 1.0;
    final statusEnd = (topInset / safeHeight).clamp(0.16, 0.52);
    final fadeSpan = 1.0 - statusEnd;

    // 静止在页面顶部时保持轻盈通透，滚动后平滑增强状态栏对比保护。
    final progress = scrollProgress.clamp(0.0, 1.0);
    final topAlpha = useLiveBlur
        ? (colors.isDark ? 0.78 : 0.74) + 0.14 * progress
        : (colors.isDark ? 0.86 : 0.84) + 0.10 * progress;
    final tailScale = 0.76 + 0.24 * progress;

    final stops = <double>[
      0.0,
      statusEnd,
      statusEnd + fadeSpan * 0.22,
      statusEnd + fadeSpan * 0.44,
      statusEnd + fadeSpan * 0.66,
      statusEnd + fadeSpan * 0.84,
      1.0,
    ];
    final gradientColors = <Color>[
      base.withValues(alpha: topAlpha.clamp(0.0, 1.0)),
      base.withValues(alpha: (topAlpha * 0.92).clamp(0.0, 1.0)),
      base.withValues(alpha: (topAlpha * 0.72 * tailScale).clamp(0.0, 1.0)),
      base.withValues(alpha: (topAlpha * 0.46 * tailScale).clamp(0.0, 1.0)),
      base.withValues(alpha: (topAlpha * 0.22 * tailScale).clamp(0.0, 1.0)),
      base.withValues(alpha: (topAlpha * 0.06 * tailScale).clamp(0.0, 1.0)),
      base.withValues(alpha: 0.0),
    ];

    final tintOverlay = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: gradientColors,
          stops: stops,
        ),
      ),
    );

    if (!useLiveBlur) return tintOverlay;
    return ProgressiveBlur(
      maxBlurRadius: 16,
      direction: ProgressiveBlurDirection.blurredTopClearBottom,
      startOffset: statusEnd,
      bands: 14,
      backdrop: backdrop,
      child: tintOverlay,
    );
  }
}

/// 从页面主滚动控制器读取一个 0~1 的紧凑进度，供顶栏标题与遮罩滚动动态使用。
class _HeaderScrollProgress extends StatelessWidget {
  const _HeaderScrollProgress({required this.builder});

  final Widget Function(BuildContext context, double progress) builder;

  static double _resolve(ScrollController controller) {
    if (!controller.hasClients) return 0;
    final raw = (controller.offset / 72).clamp(0.0, 1.0);
    return raw * raw * (3 - 2 * raw);
  }

  @override
  Widget build(BuildContext context) {
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller == null) return builder(context, 0);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => builder(context, _resolve(controller)),
    );
  }
}

class PinnedHeader extends StatelessWidget {
  const PinnedHeader({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.height = Gaps.headerHeight,
    this.bottom,
    this.bottomHeight = 48,
    this.animateTitle = false,
    this.onTitleLongPress,
    this.titleHint,
  });

  final String title;
  final List<Widget>? actions;
  final Widget? leading;
  final double height;
  final Widget? bottom;
  final double bottomHeight;
  final bool animateTitle;
  final void Function(Offset globalPosition)? onTitleLongPress;
  final String? titleHint;

  /// 顶栏占据的总高度（状态栏 + 标题行 + 可选副行）。
  static double totalHeight(
    BuildContext context, {
    double height = Gaps.headerHeight,
    bool hasBottom = false,
    double bottomHeight = 48,
  }) =>
      MediaQuery.paddingOf(context).top +
      height +
      (hasBottom ? bottomHeight : 0);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final compact = MediaQuery.sizeOf(context).width < 360;
    final total = totalHeight(
      context,
      height: height,
      hasBottom: bottom != null,
      bottomHeight: bottomHeight,
    );
    final scrimHeight = total + _headerFadeOverhang;

    return SizedBox(
      height: scrimHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: scrimHeight,
            child: IgnorePointer(
              child: _HeaderScrollProgress(
                builder: (context, progress) => _HeaderScrim(
                  topInset: topInset,
                  scrimHeight: scrimHeight,
                  scrollProgress: progress,
                ),
              ),
            ),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: height,
            child: Padding(
              padding: EdgeInsets.only(
                left: compact ? 16 : 20,
                right: compact ? 12 : Gaps.lg,
              ),
              child: Row(
                children: [
                  if (leading != null) ...[
                    leading!,
                    const SizedBox(width: Gaps.sm),
                  ],
                  Expanded(
                    child: _HeaderScrollProgress(
                      builder: (context, progress) => _HeaderTitle(
                        title: title,
                        compact: compact,
                        compactProgress: progress,
                        animate: animateTitle,
                        onLongPress: onTitleLongPress,
                        hint: titleHint,
                        color: colors.text,
                      ),
                    ),
                  ),
                  if (actions != null) ...[
                    const SizedBox(width: Gaps.sm),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: compact ? 6 : 8,
                      children: actions!,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (bottom != null)
            Positioned(
              top: topInset + height,
              left: 0,
              right: 0,
              height: bottomHeight,
              child: bottom!,
            ),
        ],
      ),
    );
  }
}

class _HeaderTitle extends StatefulWidget {
  const _HeaderTitle({
    required this.title,
    required this.compact,
    required this.compactProgress,
    required this.animate,
    required this.onLongPress,
    required this.hint,
    required this.color,
  });

  final String title;
  final bool compact;
  final double compactProgress;
  final bool animate;
  final void Function(Offset globalPosition)? onLongPress;
  final String? hint;
  final Color color;

  @override
  State<_HeaderTitle> createState() => _HeaderTitleState();
}

class _HeaderTitleState extends State<_HeaderTitle> {
  bool _holding = false;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final expandedSize = widget.compact ? 21.0 : 25.0;
    final inlineSize = widget.compact ? 20.0 : 21.0;
    final progress = widget.compactProgress.clamp(0.0, 1.0);
    final style = TextStyle(
      fontSize: expandedSize + (inlineSize - expandedSize) * progress,
      height: 1.18,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2 * progress,
      color: widget.color,
    );
    final textWidget = widget.animate
        ? AnimatedMonthLabel(label: widget.title, style: style)
        : Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
    final onLongPress = widget.onLongPress;
    return Semantics(
      header: true,
      hint: widget.hint,
      child: onLongPress == null
          ? Align(alignment: Alignment.centerLeft, child: textWidget)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _holding = true),
              onTapUp: (_) => setState(() => _holding = false),
              onTapCancel: () => setState(() => _holding = false),
              onLongPressStart: (details) {
                setState(() => _holding = false);
                HapticFeedback.mediumImpact();
                onLongPress(details.globalPosition);
              },
              child: AnimatedScale(
                scale: _holding && !disable ? 0.95 : 1.0,
                duration: motionDuration(
                  Timings.press,
                  disableAnimations: disable,
                ),
                curve: LiquidSprings.snappyCurve,
                alignment: Alignment.centerLeft,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: textWidget,
                ),
              ),
            ),
    );
  }
}

/// 二级页顶栏：悬浮圆形液态玻璃返回钮 + 标题 + 可选右侧玻璃操作。
class PinnedSubHeader extends StatelessWidget {
  const PinnedSubHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.actions,
  });

  final String title;
  final VoidCallback onBack;
  final List<Widget>? actions;

  static double totalHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + Gaps.headerHeight;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final scrimHeight = totalHeight(context) + _headerFadeOverhang;

    return SizedBox(
      height: scrimHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: scrimHeight,
            child: IgnorePointer(
              child: _HeaderScrollProgress(
                builder: (context, progress) => _HeaderScrim(
                  topInset: topInset,
                  scrimHeight: scrimHeight,
                  scrollProgress: progress,
                ),
              ),
            ),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: Gaps.headerHeight,
            child: Padding(
              padding: const EdgeInsets.only(left: Gaps.lg, right: Gaps.lg),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: onBack,
                    tooltip: '返回',
                    iconSize: 16.5,
                    iconOffset: const Offset(-1.0, 0),
                    bright: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0,
                          color: colors.text,
                        ),
                      ),
                    ),
                  ),
                  if (actions != null) ...[
                    const SizedBox(width: Gaps.sm),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: actions!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// FlClash 风格液态玻璃胶囊变形搜索顶栏：
/// 常态为「标题 + 中间胶囊 + 右侧玻璃按钮组」；点击放大镜后，玻璃胶囊弹性展开为
/// 全宽搜索框，右侧图标平滑切为圆形关闭钮，并伴随轻度高斯模糊过渡。
class MorphingSearchHeader extends StatefulWidget {
  const MorphingSearchHeader({
    super.key,
    required this.title,
    required this.searching,
    required this.controller,
    required this.hintText,
    required this.onSearchingChanged,
    required this.onQueryChanged,
    required this.onClearQuery,
    this.idleActionCluster,
    this.middleAction,
    this.trailingAction,
    this.height = Gaps.headerHeight,
  });

  final String title;
  final bool searching;
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<bool> onSearchingChanged;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final Widget? idleActionCluster;
  final Widget? middleAction;
  final Widget? trailingAction;
  final double height;

  static double totalHeight(
    BuildContext context, {
    double height = Gaps.headerHeight,
  }) => MediaQuery.paddingOf(context).top + height;

  @override
  State<MorphingSearchHeader> createState() => _MorphingSearchHeaderState();
}

class _MorphingSearchHeaderState extends State<MorphingSearchHeader> {
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(covariant MorphingSearchHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searching && !oldWidget.searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    } else if (!widget.searching && oldWidget.searching) {
      _focusNode.unfocus();
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _closeSearch() {
    HapticFeedback.selectionClick();
    widget.onClearQuery();
    widget.onSearchingChanged(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final compact = MediaQuery.sizeOf(context).width < 360;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final total = MorphingSearchHeader.totalHeight(
      context,
      height: widget.height,
    );
    final scrimHeight = total + _headerFadeOverhang;

    return SizedBox(
      height: scrimHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: scrimHeight,
            child: IgnorePointer(
              child: _HeaderScrollProgress(
                builder: (context, progress) => _HeaderScrim(
                  topInset: topInset,
                  scrimHeight: scrimHeight,
                  scrollProgress: progress,
                ),
              ),
            ),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: widget.height,
            child: Padding(
              padding: EdgeInsets.only(
                left: compact ? 16 : 20,
                right: compact ? 12 : Gaps.lg,
              ),
              child: AnimatedSwitcher(
                duration: motionDuration(
                  Timings.toast,
                  disableAnimations: disable,
                ),
                reverseDuration: motionDuration(
                  Timings.base,
                  disableAnimations: disable,
                ),
                switchInCurve: LiquidSprings.bouncyCurve,
                switchOutCurve: LiquidSprings.snappyCurve,
                transitionBuilder: (child, animation) {
                  if (disable) return child;
                  final fade = animation.drive(CurveTween(curve: Curves2.out));
                  final scale = Tween<double>(
                    begin: 0.92,
                    end: 1.0,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: fade,
                    child: ScaleTransition(
                      scale: scale,
                      alignment: Alignment.centerRight,
                      child: child,
                    ),
                  );
                },
                child: widget.searching
                    ? Row(
                        key: const ValueKey('header-search-active'),
                        children: [
                          Expanded(
                            child: LiquidGlassSurface(
                              height: 42,
                              radius: Radii.pill,
                              interactive: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    size: 19,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: widget.controller,
                                      focusNode: _focusNode,
                                      onChanged: widget.onQueryChanged,
                                      textInputAction: TextInputAction.search,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        color: colors.text,
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        filled: false,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding: EdgeInsets.zero,
                                        hintText: widget.hintText,
                                        hintStyle: TextStyle(
                                          fontSize: 14,
                                          color: colors.text3,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (widget.controller.text.isNotEmpty)
                                    Pressable(
                                      onTap: widget.onClearQuery,
                                      shape: Radii.pillShape,
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.cancel_rounded,
                                          size: 18,
                                          color: colors.text3,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GlassIconButton(
                            icon: Icons.close_rounded,
                            tooltip: '关闭搜索',
                            onTap: _closeSearch,
                          ),
                        ],
                      )
                    : Row(
                        key: const ValueKey('header-search-idle'),
                        children: [
                          Expanded(
                            child: _HeaderScrollProgress(
                              builder: (context, progress) => Semantics(
                                header: true,
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize:
                                        (compact ? 21.0 : 25.0) -
                                        (compact ? 1.0 : 4.0) * progress,
                                    height: 1.18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2 * progress,
                                    color: colors.text,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.idleActionCluster != null)
                            widget.idleActionCluster!
                          else ...[
                            if (widget.middleAction != null) ...[
                              const SizedBox(width: 6),
                              widget.middleAction!,
                            ],
                            const SizedBox(width: 6),
                            GlassIconButton(
                              icon: Icons.search_rounded,
                              tooltip: '搜索',
                              onTap: () {
                                HapticFeedback.selectionClick();
                                widget.onSearchingChanged(true);
                              },
                            ),
                            if (widget.trailingAction != null) ...[
                              const SizedBox(width: 6),
                              widget.trailingAction!,
                            ],
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
