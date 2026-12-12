/// 液态玻璃吸顶顶栏：渐进模糊、悬浮折射操作与水滴胶囊搜索。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/motion.dart';
import '../core/theme_tokens.dart';
import 'widgets.dart';

/// 顶栏渐变遮罩在标题行之下继续淡出的尾段高度。
const double _headerVeilTail = kHeaderVeilTail;

/// 首行卡片与渐变遮罩透明端之间的安全留白。
const double _headerContentGap = 4;

/// 顶栏材质层：恒定 sigma 的轻度模糊 + 页面底色覆盖 + 尾段淡出，不拦截手势。
class _HeaderScrim extends StatelessWidget {
  const _HeaderScrim({required this.chromeExtent});

  final double chromeExtent;

  @override
  Widget build(BuildContext context) {
    return HeaderChrome(chromeExtent: chromeExtent);
  }
}

/// 从页面主滚动控制器读取一个 0~1 的紧凑进度，供顶栏标题与遮罩滚动动态使用。
class _HeaderScrollProgress extends StatelessWidget {
  const _HeaderScrollProgress({required this.builder});

  final Widget Function(BuildContext context, double progress) builder;

  /// 标题收紧动画的滚动行程。
  static const double range = 72;

  double _smoothProgress(double pixels) {
    final raw = (pixels / range).clamp(0.0, 1.0);
    return raw * raw * (3 - 2 * raw);
  }

  double _resolve(ScrollController controller) {
    if (!controller.hasClients || controller.positions.length != 1) return 0;
    return _smoothProgress(controller.offset);
  }

  @override
  Widget build(BuildContext context) {
    final pageOffset = PageScrollOffsetScope.maybeOf(context);
    if (pageOffset != null) {
      return ValueListenableBuilder<double>(
        valueListenable: pageOffset,
        builder: (context, pixels, _) =>
            builder(context, _smoothProgress(pixels)),
      );
    }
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

  /// 主滚动列表应使用的顶部内边距：顶栏总高度 + 羽化尾段 + 安全留白，
  /// 保证初始未滚动时第一行卡片完全落在清晰区。
  static double contentTopPadding(
    BuildContext context, {
    double height = Gaps.headerHeight,
    bool hasBottom = false,
    double bottomHeight = 48,
  }) =>
      totalHeight(
        context,
        height: height,
        hasBottom: hasBottom,
        bottomHeight: bottomHeight,
      ) +
      _headerVeilTail +
      _headerContentGap;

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
    final scrimHeight = total + _headerVeilTail;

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
            child: IgnorePointer(child: _HeaderScrim(chromeExtent: total)),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: height,
            child: HeaderGlassScope(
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

  /// 主滚动列表应使用的顶部内边距。
  static double contentTopPadding(BuildContext context) =>
      totalHeight(context) + _headerVeilTail + _headerContentGap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final total = totalHeight(context);
    final scrimHeight = total + _headerVeilTail;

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
            child: IgnorePointer(child: _HeaderScrim(chromeExtent: total)),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: Gaps.headerHeight,
            child: HeaderGlassScope(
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

  /// 主滚动列表应使用的顶部内边距。
  static double contentTopPadding(
    BuildContext context, {
    double height = Gaps.headerHeight,
  }) =>
      totalHeight(context, height: height) +
      _headerVeilTail +
      _headerContentGap;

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
    final scrimHeight = total + _headerVeilTail;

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
            child: IgnorePointer(child: _HeaderScrim(chromeExtent: total)),
          ),
          Positioned(
            top: topInset,
            left: 0,
            right: 0,
            height: widget.height,
            child: HeaderGlassScope(
              child: Padding(
                padding: EdgeInsets.only(
                  left: compact ? 16 : 20,
                  right: compact ? 12 : Gaps.lg,
                ),
                child: AnimatedSwitcher(
                duration: motionDuration(
                  Timings.base,
                  disableAnimations: disable,
                ),
                reverseDuration: motionDuration(
                  Timings.base,
                  disableAnimations: disable,
                ),
                switchInCurve: Curves2.linear,
                switchOutCurve: Curves2.linear,
                transitionBuilder: (child, animation) {
                  if (disable) return child;
                  final entering = widget.searching
                      ? child.key == const ValueKey('header-search-active')
                      : child.key == const ValueKey('header-search-idle');
                  if (!entering) {
                    // 退场层在前半段（1.0 → 0.58）彻底归零，杜绝与标题/胶囊正面对撞叠字。
                    final outFade = animation.drive(
                      CurveTween(
                        curve: const Interval(0.58, 1.0, curve: Curves2.out),
                      ),
                    );
                    return FadeTransition(opacity: outFade, child: child);
                  }
                  final inFade = animation.drive(
                    CurveTween(
                      curve: const Interval(0.46, 1.0, curve: Curves2.out),
                    ),
                  );
                  final inScale = Tween<double>(begin: 0.96, end: 1.0).animate(
                    animation.drive(
                      CurveTween(
                        curve: const Interval(0.46, 1.0, curve: Curves2.out),
                      ),
                    ),
                  );
                  return FadeTransition(
                    opacity: inFade,
                    child: ScaleTransition(
                      scale: inScale,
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
                              height: 44,
                              radius: Radii.pill,
                              interactive: false,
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
                                      focusNode: widget.searching
                                          ? _focusNode
                                          : null,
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
                                  ValueListenableBuilder<TextEditingValue>(
                                    valueListenable: widget.controller,
                                    builder: (context, value, _) {
                                      if (value.text.isEmpty) {
                                        return const SizedBox.shrink();
                                      }
                                      return Pressable(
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
                                      );
                                    },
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
          ),
        ],
      ),
    );
  }
}
