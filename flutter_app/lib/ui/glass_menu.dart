/// FlClash 风格液态水滴形变玻璃菜单：
/// - 从点击锚点或长按指尖位置以水滴形态弹性展开，带瞬时模糊过渡与超椭圆高光玻璃描边；
/// - 支持分组小标题、勾选态、破坏性红项；
/// - 支持二级折叠子菜单（展开时主菜单轻缩退后，子菜单以独立液态玻璃卡片叠加展开）。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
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
}) {
  if (items.isEmpty) return Future<void>.value();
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
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  return Navigator.of(context, rootNavigator: true).push<void>(
    _DropletGlassMenuRoute(
      items: items,
      anchorRect: resolvedAnchor,
      panelWidth: panelWidth,
      preferRightAlign: preferRightAlign,
      disableAnimations: disable,
    ),
  );
}

class _DropletGlassMenuRoute extends PopupRoute<void> {
  _DropletGlassMenuRoute({
    required this.items,
    required this.anchorRect,
    required this.panelWidth,
    required this.preferRightAlign,
    required this.disableAnimations,
  });

  final List<GlassMenuAction> items;
  final Rect anchorRect;
  final double panelWidth;
  final bool preferRightAlign;
  final bool disableAnimations;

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
      motionDuration(Timings.fast, disableAnimations: disableAnimations);

  @override
  AnimationController createAnimationController() {
    if (disableAnimations) {
      return AnimationController(
        vsync: navigator!,
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      );
    }
    // 标准苹果/Fluent 风格：200ms 锚点缩放淡入，150ms 收起，无形变、无裁切。
    return AnimationController(
      vsync: navigator!,
      duration: const Duration(milliseconds: 200),
      reverseDuration: const Duration(milliseconds: 150),
    );
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    // 不再用弹簧形变：曲线在 overlay 里用 easeOutCubic 统一处理。
    return null;
  }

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
  });

  final Animation<double> animation;
  final List<GlassMenuAction> items;
  final Rect anchorRect;
  final double panelWidth;
  final bool preferRightAlign;
  final bool disableAnimations;

  @override
  State<_DropletGlassMenuOverlay> createState() =>
      _DropletGlassMenuOverlayState();
}

class _DropletGlassMenuOverlayState extends State<_DropletGlassMenuOverlay> {
  int? _expandedSubmenuIndex;

  void _selectAction(GlassMenuAction action) {
    HapticFeedback.selectionClick();
    final route = ModalRoute.of(context);
    final callback = action.onSelected;
    Navigator.of(context).pop();
    if (callback == null) return;
    // 等菜单退场后再触发主题/状态更新，避免 ThemeCrossFade 截到半收起菜单并引发按钮闪烁。
    if (route != null) {
      unawaited(route.completed.then((_) => callback()));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => callback());
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final safeTop = media.padding.top + 12;
    final safeBottom = screen.height - media.padding.bottom - 20;
    // 首帧视口可能为 0：宽度必须是 0 以上的值，否则会抛出负约束断言。
    final width = math.min(
      widget.panelWidth,
      math.max(0.0, screen.width - 40),
    );
    final estimatedHeight = _estimateMenuHeight(widget.items)
        .clamp(80.0, screen.height * 0.68);

    final openBelow =
        widget.anchorRect.bottom + 8 + estimatedHeight <= safeBottom ||
        widget.anchorRect.top - 8 - estimatedHeight < safeTop;

    double left = widget.preferRightAlign
        ? widget.anchorRect.right - width
        : widget.anchorRect.left;
    left = left.clamp(14.0, math.max(14.0, screen.width - width - 14.0));

    double top = openBelow
        ? widget.anchorRect.bottom + 6
        : widget.anchorRect.top - 6 - estimatedHeight;
    top = top.clamp(safeTop, math.max(safeTop, safeBottom - estimatedHeight));

    final anchorOnTop = openBelow;
    final anchorOnRight = widget.anchorRect.center.dx >= (left + width * 0.5);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => Navigator.of(context).pop(),
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: width,
            child: AnimatedBuilder(
              animation: widget.animation,
              builder: (context, child) {
                final raw = widget.disableAnimations
                    ? 1.0
                    : widget.animation.value;
                final eased = Curves.easeOutCubic.transform(
                  raw.clamp(0.0, 1.0),
                );
                final scale = widget.disableAnimations
                    ? 1.0
                    : lerpDouble(0.90, 1.0, eased)!;
                return Opacity(
                  opacity: widget.disableAnimations ? 1.0 : eased,
                  child: Transform.scale(
                    alignment: Alignment(
                      anchorOnRight ? 1.0 : -1.0,
                      anchorOnTop ? -1.0 : 1.0,
                    ),
                    scale: scale,
                    child: _DropletMenuSurface(child: child!),
                  ),
                );
              },
              child: RepaintBoundary(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: screen.height * 0.68),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: _buildMenuBody(context),
                  ),
                ),
              ),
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
              opacity: hasExpanded && _expandedSubmenuIndex != i ? 0.42 : 1.0,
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
              opacity: hasExpanded ? 0.42 : 1.0,
              child: AnimatedScale(
                duration: motionDuration(
                  Timings.fast,
                  disableAnimations: disable,
                ),
                curve: Curves2.out,
                scale: hasExpanded ? 0.96 : 1.0,
                child: _GlassMenuRow(
                  action: widget.items[i],
                  onTap: () => _selectAction(widget.items[i]),
                ),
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
      total += item.subtitle != null ? 50 : 40;
    }
    return total;
  }
}

class _DropletMenuSurface extends StatelessWidget {
  const _DropletMenuSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = colors.isDark;
    // 高不透明度纯净表面，彻底隔绝底层页面文字（如「淡入」）透出。
    final fill = isDark ? const Color(0xFA1B2436) : const Color(0xFAFFFFFF);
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
          constraints: const BoxConstraints(minHeight: 37),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                      maxLines: 1,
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
                      const SizedBox(height: 1),
                      Text(
                        action.subtitle!,
                        maxLines: 1,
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
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
            : EdgeInsets.zero,
        decoration: expanded
            ? ShapeDecoration(
                // 内嵌浅底块自然分隔：不再套一层带描边的外框卡片。
                color: colors.isDark
                    ? const Color(0xFF232E44)
                    : const Color(0xFFF4F6FA),
                shape: Radii.shape(12),
              )
            : null,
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
            AnimatedSize(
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
            pressedScale: 0.98,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
              decoration: ShapeDecoration(
                // 原生弹出菜单按钮质感：高不透明纯表面 + 0.6px 清晰淡边 + 极轻底影。
                color: colors.isDark
                    ? const Color(0xFF1B2436)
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
