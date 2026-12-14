/// 底部弹层：圆角 28 顶部、拖拽条、标题栏。
///
/// 关闭语义（修复点）：
/// - 遮罩、返回键只由当前路由处理；表单在真正关闭时才读取最新输入。
/// - 确认放弃或保存成功直接 pop，成功回调不再次请求关闭。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../core/formatters.dart';
import '../core/motion.dart';
import '../core/theme_tokens.dart';
import 'dialog.dart';
import 'widgets.dart';

Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '关闭弹层',
    barrierColor: Colors.transparent,
    transitionDuration: motionDuration(
      Timings.panel,
      disableAnimations: disable,
    ),
    pageBuilder: (sheetContext, animation, secondaryAnimation) {
      final scrimOpacity = animation.drive(
        CurveTween(curve: const Interval(0, 0.42, curve: Curves2.out)),
      );
      // drive(CurveTween) 而不是 CurvedAnimation：后者构造时会给 parent
      // 注册 statusListener，在 pageBuilder 里每次重建都留下一个，
      // 直到路由销毁才回收。
      final curved = animation.drive(
        CurveTween(curve: LiquidSprings.smoothCurve),
      );
      final panelFade = animation.drive(
        CurveTween(curve: const Interval(0, 0.34, curve: Curves2.out)),
      );
      final panelScale = Tween<double>(
        begin: 0.96,
        end: 1.0,
      ).animate(animation.drive(CurveTween(curve: LiquidSprings.smoothCurve)));
      return AnimatedBuilder(
        animation: animation,
        builder: (context, child) => IgnorePointer(
          ignoring: animation.status == AnimationStatus.reverse,
          child: child,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: FadeTransition(
                opacity: scrimOpacity,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: dismissible
                      ? () {
                          if (ModalRoute.of(sheetContext)?.isCurrent != true) {
                            return;
                          }
                          Navigator.of(sheetContext).maybePop();
                        }
                      : null,
                  child: ColoredBox(
                    key: const ValueKey('sheet-scrim'),
                    color: Colors.black.withValues(
                      alpha: dismissible ? 0.22 : 0.30,
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: FadeTransition(
                opacity: panelFade,
                child: ScaleTransition(
                  scale: disable
                      ? const AlwaysStoppedAnimation<double>(1.0)
                      : panelScale,
                  alignment: Alignment.bottomCenter,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.24),
                      end: Offset.zero,
                    ).animate(curved),
                    // MaterialApp 的 fallback text style 会在缺少 Material 祖先时
                    // 给文字加黄色双下划线；弹层必须自己提供一层透明 Material。
                    child: RepaintBoundary(
                      child: Material(
                        type: MaterialType.transparency,
                        // 键盘弹出时弹层会接近满屏；必须保留顶部系统栏安全区，
                        // 否则标题和关闭键会钻到状态栏下面。
                        child: SafeArea(
                          top: true,
                          bottom: false,
                          child: builder(sheetContext),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return child;
    },
  );
}

/// 弹层外壳。`guard` 返回 true 表示「有未保存修改」，关闭前需确认。
class SheetScaffold extends StatefulWidget {
  const SheetScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions,
    this.footer,
    this.titleWidget,
    this.guard,
    this.header,
    this.maxHeightFactor = 0.88,
  });

  final String title;
  final Widget child;
  final List<Widget>? actions;
  final Widget? footer;

  /// 需要把日期导航等控件嵌进标题时使用；为空时显示 [title]。
  final Widget? titleWidget;

  /// 返回 true 表示「有未保存修改」，此时不关闭并给出提示。
  final bool Function()? guard;

  /// 位于标题行与正文之间；空间不足时并入滚动正文，保留表单可操作性。
  final Widget? header;

  final double maxHeightFactor;

  @override
  State<SheetScaffold> createState() => _SheetScaffoldState();
}

class _SheetScaffoldState extends State<SheetScaffold>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _dragOffset = ValueNotifier<double>(0.0);
  AnimationController? _resetController;
  double _rawDragOffset = 0.0;

  bool _confirming = false;
  bool _closing = false;
  bool _dragging = false;
  bool _crossedDismissDetent = false;

  bool get _dirty => widget.guard?.call() ?? false;

  @override
  void dispose() {
    _resetController?.dispose();
    _dragOffset.dispose();
    super.dispose();
  }

  Future<void> _requestClose() async {
    if (!mounted || _closing || _confirming) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (_dirty) {
      _confirming = true;
      _animateOffsetToZero();
      try {
        final ok = await showConfirmDialog(
          context,
          title: '放弃未保存的修改？',
          description: '关闭后本次输入不会保留。',
          confirmLabel: '放弃',
          danger: true,
        );
        if (ok != true || !mounted || _closing || !route.isCurrent) return;
      } finally {
        _confirming = false;
      }
    }
    _closing = true;
    Navigator.of(context).pop();
  }

  void _startDrag(DragStartDetails details) {
    if (_closing || _confirming) return;
    _resetController?.stop();
    _rawDragOffset = _dragOffset.value;
    _crossedDismissDetent = _dragOffset.value > 84;
    setState(() => _dragging = true);
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!_dragging) return;
    _rawDragOffset = (_rawDragOffset + details.delta.dy).clamp(-120.0, 260.0);
    if (_rawDragOffset < 0) {
      _dragOffset.value = LiquidSprings.rubberBandOffset(_rawDragOffset, 180.0);
    } else {
      _dragOffset.value = _rawDragOffset;
    }
    final crossed = _dragOffset.value > 84;
    if (crossed != _crossedDismissDetent) {
      _crossedDismissDetent = crossed;
      if (crossed) {
        HapticFeedback.lightImpact();
      }
    }
  }

  void _animateOffsetToZero({double velocity = 0.0}) {
    if (_dragOffset.value.abs() <= 0.05) {
      _dragOffset.value = 0.0;
      _rawDragOffset = 0.0;
      return;
    }
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _dragOffset.value = 0.0;
      _rawDragOffset = 0.0;
      return;
    }
    final controller = _resetController ??= AnimationController.unbounded(
      vsync: this,
      value: _dragOffset.value,
    )..addListener(_onResetTick);
    controller.value = _dragOffset.value;
    unawaited(
      controller.animateWith(
        SpringSimulation(
          LiquidSprings.fluid,
          _dragOffset.value,
          0.0,
          velocity.clamp(-1600.0, 1600.0),
        ),
      ),
    );
  }

  void _onResetTick() {
    final controller = _resetController;
    if (controller == null) return;
    _dragOffset.value = controller.value;
    _rawDragOffset = controller.value;
  }

  void _endDrag(DragEndDetails details) {
    if (!_dragging) return;
    setState(() => _dragging = false);
    final vy = details.velocity.pixelsPerSecond.dy;
    final projected = _dragOffset.value + LiquidSprings.projectMomentum(vy);
    final shouldClose =
        _dragOffset.value > 84 ||
        vy > 620 ||
        (_dragOffset.value > 18 && projected > 110);
    if (shouldClose) {
      _requestClose();
    } else {
      _animateOffsetToZero(velocity: vy);
    }
  }

  void _cancelDrag() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    _animateOffsetToZero();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    // 键盘弹起时底部安全区由键盘接管，避免与 viewInsets 叠加造成跳动。
    final safeBottom = viewInsets > 0 ? 0.0 : media.padding.bottom;
    final highContrast = media.highContrast;
    final disable = media.disableAnimations;
    final actions = widget.actions ?? const <Widget>[];
    final centeredTitle = widget.titleWidget != null && actions.isEmpty;
    final closeButton = Semantics(
      key: const ValueKey('sheet-close-button'),
      button: true,
      label: '关闭',
      onTap: _requestClose,
      excludeSemantics: true,
      child: Pressable(
        onTap: _requestClose,
        shape: Radii.pillShape,
        pressedScale: 0.94,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              decoration: ShapeDecoration(
                color: colors.isDark
                    ? Colors.white.withValues(alpha: 0.11)
                    : colors.block,
                shape: Radii.pillShape,
              ),
              child: Icon(Icons.close_rounded, size: 17, color: colors.text2),
            ),
          ),
        ),
      ),
    );
    final sheetShape = RoundedSuperellipseBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
    );
    final surfaceColor = AppGlassTokens.overlayFill(
      colors,
      highContrast: highContrast,
    );
    final footer = widget.footer == null
        ? null
        : DecoratedBox(
            key: const ValueKey('sheet-footer'),
            decoration: BoxDecoration(
              color: colors.card.withValues(alpha: colors.isDark ? 0.34 : 0.42),
              border: Border(
                top: BorderSide(
                  color: colors.divider.withValues(alpha: 0.52),
                  width: 0.7,
                ),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                Gaps.xl,
                Gaps.sm,
                Gaps.xl,
                Gaps.md + safeBottom,
              ),
              child: widget.footer,
            ),
          );
    final header = widget.header == null
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(Gaps.xl, 0, Gaps.xl, Gaps.sm),
            child: widget.header,
          );
    final sheetBody = DecoratedBox(
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(
              surfaceColor,
              Colors.white,
              colors.isDark ? 0.04 : 0.14,
            )!,
            surfaceColor,
          ],
        ),
        shape: sheetShape,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 为日常尺寸保留固定操作区。短屏先让摘要与分类一起滚动；横屏
          // 放不下整个数字键盘时再放开底栏，避免正文被压成零高。
          final height = constraints.maxHeight - safeBottom;
          final keypad = header != null && footer != null && viewInsets == 0;
          final scrollHeader = height < (keypad ? 690 : 410);
          final scrollFooter = height < (keypad ? 500 : 206);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: _startDrag,
                onVerticalDragUpdate: _updateDrag,
                onVerticalDragEnd: _endDrag,
                onVerticalDragCancel: _cancelDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: Gaps.sm),
                    AnimatedContainer(
                      duration: motionDuration(
                        Timings.press,
                        disableAnimations: disable,
                      ),
                      curve: LiquidSprings.snappyCurve,
                      width: _dragging ? 46 : 36,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: colors.outline.withValues(
                          alpha: _dragging ? 0.62 : 0.38,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        centeredTitle ? Gaps.md : Gaps.xl,
                        Gaps.md,
                        Gaps.md,
                        Gaps.sm,
                      ),
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            if (centeredTitle) const SizedBox(width: 44),
                            if (centeredTitle)
                              Expanded(child: Center(child: widget.titleWidget))
                            else
                              Expanded(
                                child:
                                    widget.titleWidget ??
                                    Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0,
                                        color: colors.text,
                                      ),
                                    ),
                              ),
                            ...actions,
                            closeButton,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (header != null && !scrollHeader) header,
              Flexible(
                fit: footer == null ? FlexFit.loose : FlexFit.tight,
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (header != null && scrollHeader) header,
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          Gaps.xl,
                          0,
                          Gaps.xl,
                          footer == null
                              ? math.max(Gaps.xxl + 4, Gaps.xl + safeBottom)
                              : Gaps.lg,
                        ),
                        child: widget.child,
                      ),
                      if (footer != null && scrollFooter) footer,
                    ],
                  ),
                ),
              ),
              if (footer != null && !scrollFooter) footer,
            ],
          );
        },
      ),
    );
    return PopScope(
      // 仅改备注不会触发外层重建，不能缓存 build 时的 _dirty 值。
      canPop: widget.guard == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closing = true;
        } else {
          unawaited(_requestClose());
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets),
        child: ValueListenableBuilder<double>(
          valueListenable: _dragOffset,
          builder: (context, offset, child) => Transform.translate(
            offset: offset.abs() <= 0.01 ? Offset.zero : Offset(0, offset),
            child: child,
          ),
          child: RepaintBoundary(
            child: Container(
              constraints: BoxConstraints(
                maxHeight: math.max(
                  160.0,
                  math.min(
                    media.size.height * widget.maxHeightFactor,
                    media.size.height - media.padding.top - viewInsets - 12,
                  ),
                ),
                maxWidth: 620,
              ),
              decoration: ShapeDecoration(
                shape: sheetShape.copyWith(
                  side: BorderSide(
                    color: AppGlassTokens.outerStroke(
                      colors,
                      highContrast: highContrast,
                    ),
                    width: 0.9,
                  ),
                ),
                shadows: context.floatingShadows,
              ),
              child: ClipPath(
                clipper: ShapeBorderClipper(shape: sheetShape),
                child: CustomPaint(
                  foregroundPainter: highContrast
                      ? null
                      : LiquidSpecularRimPainter(
                          shape: sheetShape,
                          isDark: colors.isDark,
                          strokeWidth: 1.05,
                        ),
                  child: sheetBody,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 表单行（标签 + 控件）。
class FormRow extends StatelessWidget {
  const FormRow({
    super.key,
    required this.label,
    required this.child,
    this.hint,
  });

  final String label;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Gaps.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.text2,
                ),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: colors.text3),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// 快捷档位（工时/金额）。
/// 单行快捷金额条：横向可滚动，杜绝最后一个胶囊换行成孤儿按钮。
class QuickChipStrip extends StatelessWidget {
  const QuickChipStrip({
    super.key,
    required this.values,
    required this.onSelect,
    this.suffix,
  });

  final List<double> values;
  final ValueChanged<double> onSelect;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // 右缘渐隐：让横向滚动的快捷金额有「还有更多」的暗示，而不是硬切半个胶囊。
    return SizedBox(
      height: 38,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.84, 1.0],
        ).createShader(bounds),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          // 末尾留出渐隐区的宽度，最末一项才能完整滚进可视区。
          padding: const EdgeInsets.only(right: 24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: Gaps.sm),
                Pressable(
                  onTap: () => onSelect(values[i]),
                  haptic: false,
                  shape: Radii.pillShape,
                  pressedScale: 0.94,
                  child: Container(
                    height: 32,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    // 弹层底色与 block 太接近会糊成一片；改用卡片色 + 细描边。
                    decoration: ShapeDecoration(
                      color: colors.isDark ? colors.inset : colors.card,
                      shape: Radii.pillShape.copyWith(
                        side: BorderSide(color: colors.cardBorder, width: 0.8),
                      ),
                    ),
                    child: Text(
                      '${values[i] == values[i].roundToDouble() ? values[i].toInt().toString() : values[i]}${suffix ?? ''}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class QuickChips extends StatelessWidget {
  const QuickChips({
    super.key,
    required this.values,
    required this.onSelect,
    this.suffix,
    this.selected,
    this.labelOf,
  });

  final List<double> values;
  final ValueChanged<double> onSelect;
  final String? suffix;
  final double? selected;
  final String Function(double value)? labelOf;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: Gaps.sm,
      runSpacing: Gaps.sm,
      children: [
        for (final value in values)
          Builder(
            builder: (context) {
              final active =
                  selected != null && (selected! - value).abs() < 0.001;
              return Pressable(
                onTap: () => onSelect(value),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: ShapeDecoration(
                    color: active ? colors.primaryContainer : colors.block,
                    shape: Radii.pillShape,
                  ),
                  child: Text(
                    labelOf?.call(value) ?? '${_trim(value)}${suffix ?? ''}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: active ? colors.onPrimaryContainer : colors.text2,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  String _trim(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
