/// FlClash 风格液态水滴形变玻璃菜单：
/// - 从点击锚点或长按指尖位置以水滴形态弹性展开，带瞬时模糊过渡与超椭圆高光玻璃描边；
/// - 支持分组小标题、勾选态、破坏性红项；
/// - 支持二级折叠子菜单（展开时主菜单轻缩退后，子菜单以独立液态玻璃卡片叠加展开）。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/motion.dart';
import '../core/theme_tokens.dart';
import 'widgets.dart';

/// 液态玻璃菜单项：既兼容扁平动作，也支持分组标题与二级折叠子菜单。
class GlassMenuAction {
  const GlassMenuAction({
    required this.label,
    this.onSelected,
    this.icon,
    this.subtitle,
    this.danger = false,
    this.selected = false,
    this.dividerBefore = false,
    this.sectionTitle,
    this.children,
  });

  final String label;
  final VoidCallback? onSelected;
  final IconData? icon;
  final String? subtitle;
  final bool danger;
  final bool selected;
  final bool dividerBefore;
  final String? sectionTitle;
  final List<GlassMenuAction>? children;

  bool get isSubmenu => children != null && children!.isNotEmpty;
}

/// 从指定锚点矩形或触控坐标，以 FlClash 液态水滴形变动画展开玻璃菜单。
Future<void> showDropletGlassMenu(
  BuildContext context, {
  required List<GlassMenuAction> items,
  Rect? anchorRect,
  Offset? anchorOffset,
  double panelWidth = 188,
  bool preferRightAlign = true,
}) async {
  if (items.isEmpty || !context.mounted) return;
  final sourceRoute = ModalRoute.of(context);
  if (sourceRoute?.isCurrent == false) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final media = MediaQuery.of(context);
  final screenSize = overlay != null
      ? (overlay.context.findRenderObject() as RenderBox?)?.size ?? media.size
      : media.size;
  final resolvedAnchor =
      anchorRect ??
      (anchorOffset != null
          ? Rect.fromCenter(center: anchorOffset, width: 32, height: 32)
          : Rect.fromCenter(
              center: Offset(screenSize.width - 40, media.padding.top + 48),
              width: 42,
              height: 42,
            ));
  final disable = media.disableAnimations || media.highContrast;
  final liveBackdrop = OverlayBackdropScope.maybeOf(context);

  final route = _DropletGlassMenuRoute(
    items: items,
    anchorRect: resolvedAnchor,
    panelWidth: panelWidth,
    preferRightAlign: preferRightAlign,
    disableAnimations: disable,
    liveBackdrop: liveBackdrop,
  );
  final action = await Navigator.of(context, rootNavigator: true).push(route);
  if (action?.onSelected == null) return;
  // 必须检查触发按钮所在的页面，而不是退场后已经销毁的菜单。
  await route.completed;
  if (context.mounted && sourceRoute?.isCurrent != false) {
    action!.onSelected!();
  }
}

class _DropletGlassMenuRoute extends PopupRoute<GlassMenuAction> {
  _DropletGlassMenuRoute({
    required this.items,
    required this.anchorRect,
    required this.panelWidth,
    required this.preferRightAlign,
    required this.disableAnimations,
    this.liveBackdrop,
  });

  final List<GlassMenuAction> items;
  final Rect anchorRect;
  final double panelWidth;
  final bool preferRightAlign;
  final bool disableAnimations;
  final LayerBackdrop? liveBackdrop;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭菜单';

  @override
  Duration get transitionDuration =>
      motionDuration(Timings.panel, disableAnimations: disableAnimations);

  @override
  Duration get reverseTransitionDuration =>
      motionDuration(Timings.base, disableAnimations: disableAnimations);

  @override
  AnimationController createAnimationController() {
    if (disableAnimations) {
      return AnimationController(
        vsync: navigator!,
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      );
    }
    // 逐帧对齐苹果液态水滴时序：360ms 水滴出芽拉丝绽放，260ms 模糊起雾倒吸回锚点。
    return AnimationController(
      vsync: navigator!,
      duration: Timings.panel,
      reverseDuration: Timings.base,
    );
  }

  @override
  Simulation? createSimulation({required bool forward}) => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _DropletGlassMenuOverlay(
      animation: animation,
      items: items,
      anchorRect: anchorRect,
      panelWidth: panelWidth,
      preferRightAlign: preferRightAlign,
      disableAnimations: disableAnimations,
      liveBackdrop: liveBackdrop,
    );
  }
}

class _DropletGlassMenuOverlay extends StatefulWidget {
  const _DropletGlassMenuOverlay({
    required this.animation,
    required this.items,
    required this.anchorRect,
    required this.panelWidth,
    required this.preferRightAlign,
    required this.disableAnimations,
    this.liveBackdrop,
  });

  final Animation<double> animation;
  final List<GlassMenuAction> items;
  final Rect anchorRect;
  final double panelWidth;
  final bool preferRightAlign;
  final bool disableAnimations;
  final LayerBackdrop? liveBackdrop;

  @override
  State<_DropletGlassMenuOverlay> createState() =>
      _DropletGlassMenuOverlayState();
}

class _DropletGlassMenuOverlayState extends State<_DropletGlassMenuOverlay> {
  int? _expandedSubmenuIndex;
  bool _closing = false;
  double? _measuredHeight;

  void _closeMenu() {
    if (_closing || ModalRoute.isCurrentOf(context) != true) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  void _selectAction(GlassMenuAction action) {
    if (_closing || ModalRoute.isCurrentOf(context) != true) return;
    _closing = true;
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(action);
  }

  void _onMeasuredHeight(double height) {
    if (!mounted || height <= 0) return;
    if (_measuredHeight != null && (_measuredHeight! - height).abs() < 0.5) {
      return;
    }
    setState(() => _measuredHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final screen = media.size;
    final safeTop = media.padding.top + 12;
    final bottomInset =
        math.max(media.viewInsets.bottom, media.padding.bottom) + 20;
    final safeBottom = math.max(safeTop, screen.height - bottomInset);
    // 首帧视口可能为 0：宽度与高度约束均做安全下界，避免 clamp 抛 ArgumentError。
    final width = math.min(
      widget.panelWidth *
          media.textScaler.scale(13.5).clamp(13.5, 17.55) /
          13.5,
      math.max(0.0, screen.width - 40),
    );
    final maxPanelH = math.max(
      0.0,
      math.min(screen.height * 0.68, safeBottom - safeTop),
    );
    final estimatedHeight = _estimateMenuHeight(widget.items)
        .clamp(math.min(80.0, maxPanelH), maxPanelH)
        .toDouble();
    final panelHeight = (_measuredHeight ?? estimatedHeight)
        .clamp(math.min(48.0, maxPanelH), maxPanelH)
        .toDouble();

    final openBelow =
        widget.anchorRect.bottom + 8 + estimatedHeight <= safeBottom ||
        widget.anchorRect.top - 8 - estimatedHeight < safeTop;

    double left = widget.preferRightAlign
        ? widget.anchorRect.right - width
        : widget.anchorRect.left;
    left = left.clamp(14.0, math.max(14.0, screen.width - width - 14.0));

    final double top = (widget.anchorRect.bottom + 6).clamp(
      safeTop,
      math.max(safeTop, safeBottom - panelHeight),
    );
    final double bottom = (screen.height - (widget.anchorRect.top - 6)).clamp(
      bottomInset,
      math.max(bottomInset, screen.height - safeTop - panelHeight),
    );
    final availableHeight = openBelow
        ? math.min(maxPanelH, math.max(0.0, safeBottom - top))
        : math.min(maxPanelH, math.max(0.0, screen.height - bottom - safeTop));
    final resolvedTop = openBelow
        ? top
        : math.max(safeTop, screen.height - bottom - panelHeight);
    final finalRect = Rect.fromLTWH(left, resolvedTop, width, panelHeight);
    final anchorOnRight = widget.anchorRect.center.dx >= (left + width * 0.5);

    // 锚点水珠几何：圆形按钮以圆起芽，宽胶囊按钮（如配色风格）以原胶囊起芽。
    final anchorH = widget.anchorRect.height.clamp(30.0, 44.0).toDouble();
    final anchorW = widget.anchorRect.width > anchorH * 1.25
        ? widget.anchorRect.width
              .clamp(anchorH, math.max(anchorH, width))
              .toDouble()
        : anchorH;
    final anchorSide = anchorH;
    final anchorBaseRect = Rect.fromCenter(
      center: widget.anchorRect.center,
      width: anchorW,
      height: anchorH,
    );

    final liveBackdrop = widget.liveBackdrop;
    final hasLiveRefraction = liveBackdrop != null && liveBackdrop.hasSource;
    final Backdrop fusionBackdrop = hasLiveRefraction
        ? liveBackdrop
        : CanvasBackdrop((canvas, size) {
            canvas.drawRect(Offset.zero & size, Paint()..color = colors.page);
          });
    final canUseLiquidFusion =
        !widget.disableAnimations &&
        !(media.highContrast) &&
        width >= 32 &&
        panelHeight >= 32;

    final menuBody = RepaintBoundary(
      child: _MeasureHeight(
        onHeightChanged: _onMeasuredHeight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: availableHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: _buildMenuBody(context),
          ),
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closeMenu,
              child: const SizedBox.expand(),
            ),
          ),
          if (!canUseLiquidFusion)
            Positioned(
              left: left,
              top: openBelow ? top : null,
              bottom: openBelow ? null : bottom,
              width: width,
              child: IgnorePointer(
                ignoring: _closing,
                child: _DropletMenuSurface(child: menuBody),
              ),
            )
          else
            Positioned.fill(
              child: AnimatedBuilder(
                animation: widget.animation,
                builder: (context, contentChild) {
                  final raw = widget.animation.value.clamp(0.0, 1.0);
                  final reversing =
                      widget.animation.status == AnimationStatus.reverse;
                  final settled = !reversing && raw >= 0.999;

                  // ── 1. 苹果液态水滴双 Blob 动力学（对照 56fps 逐帧曲线）──
                  final double dropT;
                  final double bloomT;
                  final double settleT;
                  if (reversing) {
                    // 收拢：先收宽成倒挂水滴梨形，再沿凹面颈部吸回锚点圆。
                    dropT = Curves.easeInOutCubic.transform(raw);
                    bloomT = Curves2.out.transform(
                      ((raw - 0.14) / 0.86).clamp(0.0, 1.0),
                    );
                    settleT = Curves2.out.transform(
                      ((raw - 0.34) / 0.60).clamp(0.0, 1.0),
                    );
                  } else {
                    // 展开：先垂坠出芽，随后横向弹性绽放（带 ~2.5% dropletCurve 轻弹）。
                    dropT = Curves.easeOutCubic.transform(
                      (raw / 0.80).clamp(0.0, 1.0),
                    );
                    bloomT = LiquidSprings.dropletCurve.transform(
                      ((raw - 0.08) / 0.92).clamp(0.0, 1.0),
                    );
                    settleT = Curves2.out.transform(
                      ((raw - 0.34) / 0.56).clamp(0.0, 1.0),
                    );
                  }

                  final curW =
                      lerpDouble(anchorW * 0.88, finalRect.width, bloomT)!
                          .clamp(
                            math.min(anchorSide * 0.68, finalRect.width),
                            math.max(anchorSide * 0.68, finalRect.width * 1.04),
                          )
                          .toDouble();
                  final curH =
                      lerpDouble(anchorSide * 1.02, finalRect.height, dropT)!
                          .clamp(
                            math.min(anchorSide * 0.82, finalRect.height),
                            math.max(
                              anchorSide * 0.82,
                              finalRect.height * 1.04,
                            ),
                          )
                          .toDouble();

                  final double curLeft;
                  if (anchorOnRight) {
                    final curRight = lerpDouble(
                      anchorBaseRect.right,
                      finalRect.right,
                      dropT,
                    )!;
                    curLeft = curRight - curW;
                  } else {
                    curLeft = lerpDouble(
                      anchorBaseRect.left,
                      finalRect.left,
                      dropT,
                    )!;
                  }

                  final double curTop;
                  if (openBelow) {
                    curTop = lerpDouble(
                      anchorBaseRect.top + 2.0,
                      finalRect.top,
                      dropT,
                    )!;
                  } else {
                    final curBottom = lerpDouble(
                      anchorBaseRect.bottom - 2.0,
                      finalRect.bottom,
                      dropT,
                    )!;
                    curTop = curBottom - curH;
                  }

                  final curPanelRect = Rect.fromLTWH(
                    curLeft,
                    curTop,
                    curW,
                    curH,
                  );
                  final maxCorner = math.min(curW, curH) / 2;
                  const targetRadius = 21.0;
                  final curRadius =
                      lerpDouble(maxCorner, targetRadius, settleT)!
                          .clamp(math.min(targetRadius, maxCorner), maxCorner)
                          .toDouble();

                  // 锚点水珠：前期钉在按钮处拉出凹面液态颈部，中后期被菜单角落平滑吞并。
                  final absorbT = Curves2.out.transform(
                    ((raw - 0.42) / 0.42).clamp(0.0, 1.0),
                  );
                  final anchorWNow = lerpDouble(
                    anchorW,
                    anchorSide * 0.52,
                    absorbT,
                  )!;
                  final anchorHNow = lerpDouble(
                    anchorH,
                    anchorSide * 0.52,
                    absorbT,
                  )!;
                  final targetAnchorCenter = Offset(
                    anchorOnRight
                        ? curPanelRect.right - curRadius
                        : curPanelRect.left + curRadius,
                    openBelow
                        ? curPanelRect.top + curRadius
                        : curPanelRect.bottom - curRadius,
                  );
                  final anchorCenterNow = Offset.lerp(
                    anchorBaseRect.center,
                    targetAnchorCenter,
                    absorbT,
                  )!;
                  final curAnchorRect = Rect.fromCenter(
                    center: anchorCenterNow,
                    width: anchorWNow,
                    height: anchorHNow,
                  );

                  // 凹面液态颈部融合半径：出芽/回吸中段拉满 ~24dp，落定后归 0 保锐利超椭圆。
                  final neckPhase = ((raw - 0.03) / 0.76).clamp(0.0, 1.0);
                  final smoothing = settled
                      ? 0.0
                      : 24.0 * math.sin(neckPhase * math.pi);

                  final blobs = <LiquidBlob>[
                    if (!settled && absorbT < 0.96)
                      LiquidBlob(
                        curAnchorRect,
                        radius: math.min(anchorWNow, anchorHNow) / 2,
                      ),
                    LiquidBlob(curPanelRect, radius: curRadius),
                  ];

                  // ── 2. 菜单内容动态高斯去模糊（sigma 9.5 → 0）+ 淡入 ──
                  final double contentOpacity;
                  final double blurSigma;
                  final double contentScale;
                  if (settled) {
                    contentOpacity = 1.0;
                    blurSigma = 0.0;
                    contentScale = 1.0;
                  } else if (reversing) {
                    // 收拢前 38% 内容迅速雾化消失，后段保留纯净倒吸水滴。
                    final c = ((raw - 0.62) / 0.38).clamp(0.0, 1.0);
                    final easedC = Curves2.out.transform(c);
                    contentOpacity = easedC;
                    blurSigma = (1.0 - easedC) * (1.0 - easedC) * 9.5;
                    contentScale = lerpDouble(0.86, 1.0, easedC)!;
                  } else {
                    final c = ((raw - 0.20) / 0.56).clamp(0.0, 1.0);
                    final easedC = Curves2.out.transform(c);
                    contentOpacity = Curves2.out.transform(
                      ((raw - 0.16) / 0.40).clamp(0.0, 1.0),
                    );
                    blurSigma = (1.0 - easedC) * (1.0 - easedC) * 9.5;
                    contentScale = lerpDouble(0.84, 1.0, easedC)!;
                  }

                  final dropletOpacity = (raw / 0.08).clamp(0.0, 1.0);
                  final isDark = colors.isDark;
                  // 有实时 Backdrop 时带 14px 光学折射玻璃边；无实时 Backdrop（如主题页下拉）
                  // 保持高纯度瓷白/深灰，彻底杜绝底层文字透穿。
                  final surfaceColor = hasLiveRefraction
                      ? (isDark
                            ? Color.lerp(
                                colors.card,
                                Colors.white,
                                0.05,
                              )!.withValues(alpha: 0.84)
                            : const Color(0xDFFFFFFF))
                      : (isDark
                            ? Color.lerp(
                                colors.card,
                                Colors.white,
                                0.04,
                              )!.withValues(alpha: 0.98)
                            : const Color(0xFCFFFFFF));
                  final rimColor = isDark
                      ? Colors.white.withValues(alpha: 0.24)
                      : Colors.white.withValues(alpha: 0.86);

                  Widget contentLayer = contentChild!;
                  if (blurSigma > 0.15) {
                    contentLayer = ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: blurSigma,
                        sigmaY: blurSigma,
                      ),
                      child: contentLayer,
                    );
                  }

                  // 无实时折射且完全落定时，直接使用 crisp 不透明卡片面，零额外着色器开销。
                  if (settled && !hasLiveRefraction) {
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: finalRect.left,
                          top: finalRect.top,
                          width: finalRect.width,
                          child: IgnorePointer(
                            ignoring: _closing,
                            child: _DropletMenuSurface(child: contentChild),
                          ),
                        ),
                      ],
                    );
                  }

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // 液态水滴玻璃本体（IgnorePointer 保证外侧点遮罩立刻关闭菜单）。
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Opacity(
                            opacity: dropletOpacity,
                            child: LiquidFusion(
                              backdrop: fusionBackdrop,
                              blobs: blobs,
                              smoothing: smoothing,
                              quality: GlassQuality.liquid,
                              surfaceColor: surfaceColor,
                              saturation: hasLiveRefraction ? 1.22 : 1.0,
                              blurRadius: hasLiveRefraction ? 14.0 : 0.0,
                              refractionHeight: hasLiveRefraction ? 14.0 : 0.0,
                              refractionAmount: hasLiveRefraction ? 24.0 : 0.0,
                              rimColor: rimColor,
                              rimWidth: 1.5,
                              shadowColor: Colors.black.withValues(
                                alpha: isDark ? 0.42 : 0.13,
                              ),
                              shadowOffset: const Offset(0, 10),
                              shadowBlur: 28,
                            ),
                          ),
                        ),
                      ),
                      // 真实可交互菜单内容：严格裁切在成长中的水滴轮廓内，伴随雾化去模糊显现。
                      if (contentOpacity > 0.005)
                        Positioned.fromRect(
                          rect: settled ? finalRect : curPanelRect,
                          child: IgnorePointer(
                            ignoring: reversing || _closing,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(curRadius),
                              child: OverflowBox(
                                alignment: Alignment(
                                  anchorOnRight ? 1.0 : -1.0,
                                  openBelow ? -1.0 : 1.0,
                                ),
                                minWidth: finalRect.width,
                                maxWidth: finalRect.width,
                                minHeight: 0,
                                maxHeight: availableHeight,
                                child: Opacity(
                                  opacity: contentOpacity,
                                  child: Transform.scale(
                                    scale: contentScale,
                                    alignment: Alignment(
                                      anchorOnRight ? 0.85 : -0.85,
                                      openBelow ? -0.85 : 0.85,
                                    ),
                                    child: contentLayer,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
                child: menuBody,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMenuBody(BuildContext context) {
    final colors = context.colors;
    final hasExpanded = _expandedSubmenuIndex != null;
    final disable = widget.disableAnimations;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < widget.items.length; i++) ...[
          if (widget.items[i].dividerBefore && i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Divider(height: 1, thickness: 0.6, color: colors.divider),
            ),
          if (widget.items[i].sectionTitle != null)
            AnimatedOpacity(
              duration: motionDuration(
                Timings.micro,
                disableAnimations: disable,
              ),
              opacity: hasExpanded && _expandedSubmenuIndex != i ? 0.72 : 1.0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 5, 14, 3),
                child: Text(
                  widget.items[i].sectionTitle!,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: colors.text3,
                  ),
                ),
              ),
            ),
          if (widget.items[i].isSubmenu)
            _AccordionSubmenuItem(
              action: widget.items[i],
              expanded: _expandedSubmenuIndex == i,
              dimmed: hasExpanded && _expandedSubmenuIndex != i,
              disableAnimations: disable,
              onToggle: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _expandedSubmenuIndex = _expandedSubmenuIndex == i ? null : i;
                });
              },
              onSelectChild: _selectAction,
            )
          else
            AnimatedOpacity(
              duration: motionDuration(
                Timings.micro,
                disableAnimations: disable,
              ),
              opacity: hasExpanded ? 0.72 : 1.0,
              child: _GlassMenuRow(
                action: widget.items[i],
                onTap: () => _selectAction(widget.items[i]),
              ),
            ),
        ],
      ],
    );
  }

  double _estimateMenuHeight(List<GlassMenuAction> items) {
    var total = 10.0;
    for (final item in items) {
      if (item.dividerBefore) total += 9;
      if (item.sectionTitle != null) total += 20;
      total += item.subtitle != null ? 50 : 46;
    }
    return total;
  }
}

/// 轻量高度测量包装：让水滴玻璃场与真实菜单内容（含二级子菜单展开）始终像素对齐。
class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeightChanged, super.child});

  final ValueChanged<double> onHeightChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeightChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) {
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeightChanged);

  ValueChanged<double> onHeightChanged;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (_lastHeight == null || (h - _lastHeight!).abs() >= 0.5) {
      _lastHeight = h;
      WidgetsBinding.instance.addPostFrameCallback((_) => onHeightChanged(h));
    }
  }
}

class _DropletMenuSurface extends StatelessWidget {
  const _DropletMenuSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = colors.isDark;
    // 100% 纯净不透明卡片面：彻底零透底，且跟随 pureBlack / monochrome 主题表面色。
    final fill = isDark
        ? Color.lerp(colors.card, Colors.white, 0.04)!
        : const Color(0xFFFFFFFF);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFF111827).withValues(alpha: 0.08);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(19),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: shape.copyWith(side: BorderSide(color: border, width: 0.5)),
        shadows: [
          // 苹果式双层弥散投影：近层贴地、远层托起。
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _GlassMenuRow extends StatelessWidget {
  const _GlassMenuRow({
    required this.action,
    required this.onTap,
    this.trailingOverride,
  });

  final GlassMenuAction action;
  final VoidCallback onTap;
  final Widget? trailingOverride;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = action.danger
        ? colors.expense
        : action.selected
        ? colors.primary
        : colors.text;
    final iconColor = action.danger
        ? colors.expense
        : action.selected
        ? colors.primary
        : colors.text2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: Pressable(
        onTap: onTap,
        shape: Radii.shape(10),
        pressedScale: 0.98,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: action.subtitle != null ? 7 : 6,
          ),
          child: Row(
            children: [
              if (action.icon != null) ...[
                Icon(action.icon, size: 17, color: iconColor),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      action.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: action.selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    if (action.subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        action.subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: colors.text3),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingOverride != null)
                trailingOverride!
              else if (action.selected)
                Icon(Icons.check_rounded, size: 16, color: colors.primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// FlClash 二级折叠子菜单卡：展开时以独立亮面玻璃卡片叠加，箭头旋转为向下。
class _AccordionSubmenuItem extends StatelessWidget {
  const _AccordionSubmenuItem({
    required this.action,
    required this.expanded,
    required this.dimmed,
    required this.disableAnimations,
    required this.onToggle,
    required this.onSelectChild,
  });

  final GlassMenuAction action;
  final bool expanded;
  final bool dimmed;
  final bool disableAnimations;
  final VoidCallback onToggle;
  final ValueChanged<GlassMenuAction> onSelectChild;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = motionDuration(
      Timings.base,
      disableAnimations: disableAnimations,
    );

    return AnimatedOpacity(
      duration: duration,
      opacity: dimmed ? 0.42 : 1.0,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves2.out,
        margin: expanded
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 3)
            : EdgeInsets.zero,
        decoration: ShapeDecoration(
          // 展开态内嵌浅底块、收起态透明同形，确保过渡平滑不硬切。
          color: expanded
              ? colors.block.withValues(alpha: colors.isDark ? 0.85 : 0.65)
              : Colors.transparent,
          shape: Radii.shape(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _GlassMenuRow(
              action: action,
              onTap: onToggle,
              trailingOverride: AnimatedRotation(
                turns: expanded ? 0.25 : 0.0,
                duration: duration,
                curve: Curves2.out,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: colors.text3,
                ),
              ),
            ),
            MotionSize(
              duration: duration,
              curve: Curves2.out,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Divider(
                              height: 1,
                              thickness: 0.7,
                              color: colors.divider,
                            ),
                          ),
                          for (final child in action.children!) ...[
                            if (child.sectionTitle != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  4,
                                  18,
                                  2,
                                ),
                                child: Text(
                                  child.sectionTitle!,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.text3,
                                  ),
                                ),
                              ),
                            _GlassMenuRow(
                              action: child,
                              onTap: () => onSelectChild(child),
                            ),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单选项液态水滴下拉菜单（如主题页的配色风格 `鲜明 ⇕`）。
class GlassSelectMenu<T> extends StatelessWidget {
  const GlassSelectMenu({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.panelWidth = 176,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onChanged;
  final double panelWidth;

  void _open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    final rect = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    HapticFeedback.selectionClick();
    unawaited(
      showDropletGlassMenu(
        context,
        anchorRect: rect,
        panelWidth: panelWidth,
        preferRightAlign: true,
        items: [
          for (final value in values)
            GlassMenuAction(
              label: labelOf(value),
              selected: value == selected,
              onSelected: value == selected ? null : () => onChanged(value),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Builder(
      builder: (anchorContext) => RepaintBoundary(
        child: Semantics(
          button: true,
          label: '${labelOf(selected)}，展开选项',
          onTap: () => _open(anchorContext),
          excludeSemantics: true,
          child: Pressable(
            onTap: () => _open(anchorContext),
            shape: Radii.pillShape,
            pressedScale: 0.955,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
              decoration: ShapeDecoration(
                // 原生弹出菜单按钮质感：高不透明纯表面 + 0.6px 清晰淡边 + 极轻底影。
                color: colors.isDark
                    ? Color.lerp(colors.card, Colors.white, 0.04)!
                    : Colors.white,
                shape: Radii.pillShape.copyWith(
                  side: BorderSide(
                    color: colors.isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : const Color(0xFF111827).withValues(alpha: 0.09),
                    width: 0.6,
                  ),
                ),
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: colors.isDark ? 0.24 : 0.05,
                    ),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labelOf(selected),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 16.5,
                    color: colors.text2,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶栏悬浮圆形液态玻璃菜单按钮：点击以水滴形变展开玻璃菜单。
class GlassMenuButton extends StatelessWidget {
  const GlassMenuButton({
    super.key,
    required this.items,
    this.icon = Icons.more_horiz_rounded,
    this.tooltip = '更多操作',
    this.panelWidth = 188,
    this.clustered = false,
  });

  final List<GlassMenuAction> items;
  final IconData icon;
  final String tooltip;
  final double panelWidth;
  final bool clustered;

  void _open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    final rect = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    HapticFeedback.selectionClick();
    unawaited(
      showDropletGlassMenu(
        context,
        anchorRect: rect,
        panelWidth: panelWidth,
        preferRightAlign: true,
        items: items,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (anchorContext) => clustered
          ? GlassGroupIconAction(
              icon: icon,
              tooltip: tooltip,
              onTap: () => _open(anchorContext),
            )
          : GlassIconButton(
              icon: icon,
              tooltip: tooltip,
              onTap: () => _open(anchorContext),
            ),
    );
  }
}

/// 长按任意列表项/卡片，从手指触控坐标直接以液态水滴形态绽放上下文菜单（对应 FlClash 长按卡片交互）。
class LiquidContextMenuRegion extends StatefulWidget {
  const LiquidContextMenuRegion({
    super.key,
    required this.itemsBuilder,
    required this.child,
    this.panelWidth = 188,
    this.highlightRadius = Radii.card,
  });

  final List<GlassMenuAction> Function() itemsBuilder;
  final Widget child;
  final double panelWidth;
  final double highlightRadius;

  @override
  State<LiquidContextMenuRegion> createState() =>
      _LiquidContextMenuRegionState();
}

class _LiquidContextMenuRegionState extends State<LiquidContextMenuRegion>
    with SingleTickerProviderStateMixin {
  static const Animation<double> _fullHighlight =
      AlwaysStoppedAnimation<double>(1.0);

  bool _highlighted = false;
  AnimationController? _controller;
  CurvedAnimation? _curved;

  AnimationController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final controller = AnimationController(vsync: this, duration: Timings.micro)
      ..addStatusListener(_handleStatus);
    _curved = CurvedAnimation(parent: controller, curve: Curves2.soft);
    _controller = controller;
    return controller;
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !_highlighted && mounted) {
      setState(() {});
    }
  }

  void _setHighlighted(bool next) {
    if (_highlighted == next) return;
    _highlighted = next;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      if (mounted) setState(() {});
      return;
    }
    final controller = _ensureController();
    if (next) {
      controller.forward();
      if (mounted) setState(() {});
    } else {
      controller.reverse();
    }
  }

  @override
  void dispose() {
    _curved?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _handleLongPress(LongPressStartDetails details) async {
    final items = widget.itemsBuilder();
    if (items.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    _setHighlighted(true);
    try {
      await showDropletGlassMenu(
        context,
        anchorOffset: details.globalPosition,
        panelWidth: widget.panelWidth,
        preferRightAlign:
            details.globalPosition.dx > MediaQuery.sizeOf(context).width * 0.45,
        items: items,
      );
    } finally {
      if (mounted) _setHighlighted(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showHighlight =
        _highlighted ||
        (!disable && _controller != null && _controller!.value > 0);
    return GestureDetector(
      onLongPressStart: _handleLongPress,
      child: CustomPaint(
        foregroundPainter: showHighlight
            ? _ContextHighlightPainter(
                shape: Radii.shape(widget.highlightRadius),
                color: colors.text,
                maxAlpha: colors.isDark ? 0.14 : 0.08,
                progress: disable || _curved == null
                    ? _fullHighlight
                    : _curved!,
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

class _ContextHighlightPainter extends CustomPainter {
  _ContextHighlightPainter({
    required this.shape,
    required this.color,
    required this.maxAlpha,
    required this.progress,
  }) : super(repaint: progress);

  final ShapeBorder shape;
  final Color color;
  final double maxAlpha;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = (maxAlpha * progress.value).clamp(0.0, 1.0);
    if (alpha <= 0.001) return;
    canvas.drawPath(
      shape.getOuterPath(Offset.zero & size),
      Paint()..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_ContextHighlightPainter old) =>
      old.shape != shape ||
      old.color != color ||
      old.maxAlpha != maxAlpha ||
      old.progress != progress;
}
