/// 液态玻璃吸顶顶栏：渐进模糊、悬浮折射操作与水滴胶囊搜索。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/motion.dart';
import '../core/theme_tokens.dart';
import 'prism_scope.dart';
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
    if (PrismUiScope.availableOf(context)) {
      final topInset = MediaQuery.paddingOf(context).top;
      final total = totalHeight(
        context,
        height: height,
        hasBottom: bottom != null,
        bottomHeight: bottomHeight,
      );
      final scheme = pu.Theme.of(context).colorScheme;
      final onLongPress = onTitleLongPress;
      Widget titleWidget = Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      if (onLongPress != null) {
        titleWidget = Semantics(
          header: true,
          hint: titleHint,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPressStart: (details) {
              HapticFeedback.mediumImpact();
              onLongPress(details.globalPosition);
            },
            child: titleWidget,
          ),
        );
      }
      return SizedBox(
        height: total + _headerVeilTail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: topInset + height,
              child: ColoredBox(
                color: scheme.surface,
                child: pu.AppBar(
                  leading: leading,
                  title: titleWidget,
                  titleTextStyle: pu.AppTextStyle.largeTitle.of(context),
                  actions: actions ?? const <Widget>[],
                  toolbarHeight: height,
                ),
              ),
            ),
            if (bottom != null) SizedBox(height: bottomHeight, child: bottom!),
            const SizedBox(height: _headerVeilTail),
          ],
        ),
      );
    }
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
    final expandedSize = widget.compact ? 26.0 : 32.0;
    final inlineSize = widget.compact ? 20.0 : 21.0;
    final progress = widget.compactProgress.clamp(0.0, 1.0);
    final style = TextStyle(
      fontSize: expandedSize + (inlineSize - expandedSize) * progress,
      height: 1.18,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.45 + 0.25 * progress,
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
    if (PrismUiScope.availableOf(context)) {
      final scheme = pu.Theme.of(context).colorScheme;
      final total = totalHeight(context);
      return SizedBox(
        height: total + _headerVeilTail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: scheme.surface,
                child: pu.AppBar(
                  leading: pu.IconButton(
                    onPressed: onBack,
                    tooltip: '返回',
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  ),
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: actions ?? const <Widget>[],
                  toolbarHeight: Gaps.headerHeight,
                ),
              ),
            ),
            const SizedBox(height: _headerVeilTail),
          ],
        ),
      );
    }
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

class _MorphingSearchHeaderState extends State<MorphingSearchHeader>
    with SingleTickerProviderStateMixin {
  final FocusNode _focusNode = FocusNode();
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: Timings.panel,
    reverseDuration: Timings.base,
    value: widget.searching ? 1.0 : 0.0,
  )..addStatusListener(_onMorphStatus);

  void _onMorphStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && widget.searching) {
      _focusAfterLayout();
    }
  }

  void _focusAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.searching ||
          _focusNode.context == null ||
          !_focusNode.canRequestFocus ||
          ModalRoute.isCurrentOf(context) == false) {
        return;
      }
      _focusNode.requestFocus();
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.searching) _focusAfterLayout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _morph.value = widget.searching ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant MorphingSearchHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.searching && !oldWidget.searching) {
      if (disable) {
        _morph.value = 1.0;
      } else {
        unawaited(_morph.forward());
      }
    } else if (!widget.searching && oldWidget.searching) {
      _focusNode.unfocus();
      if (disable) {
        _morph.value = 0.0;
      } else {
        unawaited(_morph.reverse());
      }
    }
  }

  @override
  void dispose() {
    _morph.removeStatusListener(_onMorphStatus);
    _morph.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _closeSearch() {
    HapticFeedback.selectionClick();
    widget.onClearQuery();
    widget.onSearchingChanged(false);
  }

  Widget _buildIdleRow(AppColors colors, bool compact) {
    return Row(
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
    );
  }

  Widget _buildSearchInputInner(AppColors colors, {required bool activeFocus}) {
    return Padding(
      padding: const EdgeInsets.only(left: 14, right: 4),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 19, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: widget.controller,
              canRequestFocus: activeFocus,
              focusNode: activeFocus ? _focusNode : null,
              onChanged: widget.onQueryChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 14.5, color: colors.text),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: widget.hintText,
                hintStyle: TextStyle(fontSize: 14, color: colors.text3),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: widget.controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) {
                return const SizedBox.shrink();
              }
              return Tooltip(
                message: '清空搜索词',
                child: Pressable(
                  onTap: widget.onClearQuery,
                  shape: Radii.pillShape,
                  child: SizedBox.square(
                    dimension: 44,
                    child: Icon(
                      Icons.cancel_rounded,
                      size: 18,
                      color: colors.text3,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActiveRow(AppColors colors) {
    return Row(
      key: const ValueKey('header-search-active'),
      children: [
        Expanded(
          child: LiquidGlassSurface(
            height: 44,
            radius: Radii.pill,
            interactive: false,
            padding: EdgeInsets.zero,
            child: _buildSearchInputInner(
              colors,
              activeFocus: widget.searching,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final topInset = media.padding.top;
    final compact = media.size.width < 360;
    final disable = media.disableAnimations;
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
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final rowWidth = constraints.maxWidth;
                    // 在每次布局而不是动画的每一帧创建稳定的背景和输入预览。
                    final backdrop = CanvasBackdrop((canvas, size) {
                      canvas.drawRect(
                        Offset.zero & size,
                        Paint()..color = colors.page,
                      );
                    });
                    final preview = IgnorePointer(
                      child: ExcludeSemantics(
                        child: _buildSearchInputInner(
                          colors,
                          activeFocus: false,
                        ),
                      ),
                    );
                    return AnimatedBuilder(
                      animation: _morph,
                      builder: (context, _) {
                        final t = disable
                            ? (widget.searching ? 1.0 : 0.0)
                            : _morph.value.clamp(0.0, 1.0);
                        // 静止态直接走原生轻量布局，零额外着色器或模糊开销。
                        if (t <= 0.001 && !widget.searching) {
                          return _buildIdleRow(colors, compact);
                        }
                        if (t >= 0.999 && widget.searching) {
                          return _buildActiveRow(colors);
                        }

                        // 窄屏安全降级：非重叠纯淡入淡出。
                        if (rowWidth < 110 || media.highContrast) {
                          final showSearch = t >= 0.5;
                          final op = showSearch
                              ? ((t - 0.5) / 0.5).clamp(0.0, 1.0)
                              : ((0.5 - t) / 0.5).clamp(0.0, 1.0);
                          return Opacity(
                            opacity: Curves2.out.transform(op),
                            child: showSearch
                                ? _buildActiveRow(colors)
                                : _buildIdleRow(colors, compact),
                          );
                        }

                        final reversing =
                            _morph.status == AnimationStatus.reverse;
                        const pillH = 44.0;
                        const gap = 8.0;
                        final pillTop = math.max(
                          0.0,
                          (widget.height - pillH) / 2,
                        );
                        final finalSearchRight = math.max(
                          pillH,
                          rowWidth - pillH - gap,
                        );
                        final originLeft = math.max(
                          0.0,
                          finalSearchRight - pillH,
                        );

                        // 1. 待机标题与按钮组在前 28% 退净，杜绝与搜索框叠字。
                        final idleFadeCut = reversing ? 0.34 : 0.28;
                        final idleOpacity =
                            (1.0 -
                                    Curves2.out.transform(
                                      (t / idleFadeCut).clamp(0.0, 1.0),
                                    ))
                                .clamp(0.0, 1.0);

                        // 2. 苹果水平水滴细胞分裂形变：
                        //    - blob0：从 🔍 位置向左拉伸成满宽搜索胶囊，右缘锚定在 finalSearchRight；
                        //    - blob1：从 blob0 右端吐芽分裂出独立圆形 × 按钮，中段拉出凹面玻璃水桥并绷断。
                        final expandRaw = ((t - 0.06) / 0.94).clamp(0.0, 1.0);
                        final expandT = reversing
                            ? Curves2.out.transform(t)
                            : LiquidSprings.dropletCurve.transform(expandRaw);
                        final searchLeft = lerpDouble(
                          originLeft,
                          0.0,
                          expandT,
                        )!.clamp(0.0, originLeft);
                        final searchRight = finalSearchRight;
                        final searchRect = Rect.fromLTRB(
                          searchLeft,
                          pillTop,
                          searchRight,
                          pillTop + pillH,
                        );

                        final fissionRaw = ((t - 0.14) / 0.68).clamp(0.0, 1.0);
                        final fissionT = Curves2.out.transform(fissionRaw);
                        final closeSize = lerpDouble(26.0, pillH, fissionT)!;
                        final closeCenter = Offset.lerp(
                          Offset(searchRight - 14.0, pillTop + pillH / 2),
                          Offset(rowWidth - pillH / 2, pillTop + pillH / 2),
                          fissionT,
                        )!;
                        final closeRect = Rect.fromCenter(
                          center: closeCenter,
                          width: closeSize,
                          height: closeSize,
                        );

                        final smoothing = t < 0.86
                            ? 15.0
                            : lerpDouble(
                                15.0,
                                0.0,
                                ((t - 0.86) / 0.14).clamp(0.0, 1.0),
                              )!;
                        final fusionOpacity = (t / 0.14).clamp(0.0, 1.0);

                        // 3. 搜索文案与 × 图标动态高斯去模糊（sigma 7.5 → 0）。
                        final contentRaw = ((t - 0.32) / 0.56).clamp(0.0, 1.0);
                        final contentT = Curves2.out.transform(contentRaw);
                        final blurSigma =
                            (1.0 - contentT) * (1.0 - contentT) * 7.5;

                        final isDark = colors.isDark;
                        final surfaceColor = AppGlassTokens.chromeFill(colors);
                        final rimColor = AppGlassTokens.outerStroke(colors);

                        Widget searchInner = preview;
                        Widget closeGlyph = Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colors.text,
                        );
                        if (blurSigma > 0.15) {
                          final filter = ImageFilter.blur(
                            sigmaX: blurSigma,
                            sigmaY: blurSigma,
                          );
                          searchInner = ImageFiltered(
                            imageFilter: filter,
                            child: searchInner,
                          );
                          closeGlyph = ImageFiltered(
                            imageFilter: filter,
                            child: closeGlyph,
                          );
                        }

                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            if (idleOpacity > 0.005)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Opacity(
                                    opacity: idleOpacity,
                                    child: _buildIdleRow(colors, compact),
                                  ),
                                ),
                              ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: fusionOpacity,
                                  child: LiquidFusion(
                                    backdrop: backdrop,
                                    blobs: [
                                      LiquidBlob(searchRect, radius: pillH / 2),
                                      if (fissionRaw > 0.01)
                                        LiquidBlob(
                                          closeRect,
                                          radius: closeSize / 2,
                                        ),
                                    ],
                                    smoothing: smoothing,
                                    quality: GlassQuality.liquid,
                                    surfaceColor: surfaceColor,
                                    saturation: 1.0,
                                    blurRadius: 0.0,
                                    refractionHeight: 0.0,
                                    refractionAmount: 0.0,
                                    rimColor: rimColor,
                                    rimWidth: 0.85,
                                    shadowColor: Colors.black.withValues(
                                      alpha: isDark ? 0.24 : 0.045,
                                    ),
                                    shadowOffset: const Offset(0, 5),
                                    shadowBlur: 16,
                                  ),
                                ),
                              ),
                            ),
                            if (contentT > 0.005) ...[
                              Positioned.fromRect(
                                rect: searchRect,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    pillH / 2,
                                  ),
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: finalSearchRight,
                                    maxWidth: finalSearchRight,
                                    minHeight: pillH,
                                    maxHeight: pillH,
                                    child: Opacity(
                                      opacity: contentT,
                                      child: searchInner,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fromRect(
                                rect: closeRect,
                                child: IgnorePointer(
                                  ignoring: reversing,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _closeSearch,
                                    child: Center(
                                      child: Opacity(
                                        opacity: contentT,
                                        child: closeGlyph,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
