/// prism_ui 原生底部弹层：拖拽、吸附、键盘让位与连续超椭圆由组件库提供。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';
import 'dialog.dart';
import 'prism_kit.dart';
import 'prism_scope.dart';
import 'prism_widgets.dart';

Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
  List<double>? detents,
}) {
  if (PrismUiScope.availableOf(context)) {
    return pu.showSheet<T>(
      context: context,
      props: pu.SheetProps(
        detents: detents ?? const [0.58, 0.94],
        barrierDismissible: dismissible,
      ),
      builder: (sheetContext) => PrismCardGlassScope(
        enabled: true,
        child: Builder(builder: builder),
      ),
    );
  }
  // 裸 MaterialApp（旧单元测试）没有 PrismApp 的 ViewScope/SheetProvider，
  // 用同一套 prism 弹层内容做一次轻量路由托管。
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '关闭弹层',
    barrierColor: Colors.transparent,
    transitionDuration: disable
        ? Duration.zero
        : const Duration(milliseconds: 320),
    pageBuilder: (sheetContext, animation, secondaryAnimation) =>
        _FallbackSheetPage(
          animation: animation,
          builder: builder,
          dismissible: dismissible,
        ),
  );
}

class _FallbackSheetPage extends StatefulWidget {
  const _FallbackSheetPage({
    required this.animation,
    required this.builder,
    required this.dismissible,
  });

  final Animation<double> animation;
  final WidgetBuilder builder;
  final bool dismissible;

  @override
  State<_FallbackSheetPage> createState() => _FallbackSheetPageState();
}

class _FallbackSheetPageState extends State<_FallbackSheetPage> {
  double _drag = 0;
  bool _dragging = false;

  Future<void> _settleDrag(double velocity) async {
    if (_drag > 84 || velocity > 700) {
      final popped = await Navigator.of(context).maybePop();
      if (mounted && !popped) {
        setState(() {
          _drag = 0;
          _dragging = false;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _drag = 0;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = context.colors;
    final scrim = widget.animation.drive(
      CurveTween(curve: const Interval(0, 0.8, curve: Curves.easeOut)),
    );
    final slide = widget.animation.drive(
      Tween<Offset>(
        begin: const Offset(0, 0.08),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    final maxSheetHeight = math.max(240.0, media.size.height * 0.96);
    return PrismBridge(
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: scrim,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.dismissible
                    ? () {
                        if (ModalRoute.of(context)?.isCurrent == true) {
                          Navigator.of(context).maybePop();
                        }
                      }
                    : null,
                child: ColoredBox(
                  key: const ValueKey('sheet-scrim'),
                  color: Colors.black.withValues(alpha: 0.28),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: SlideTransition(
                  position: slide,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 620,
                      maxHeight: maxSheetHeight,
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.deferToChild,
                      onVerticalDragStart: (_) =>
                          setState(() => _dragging = true),
                      onVerticalDragUpdate: (details) => setState(() {
                        _drag = math.max(0, _drag + details.delta.dy);
                      }),
                      onVerticalDragEnd: (details) => unawaited(
                        _settleDrag(details.velocity.pixelsPerSecond.dy),
                      ),
                      onVerticalDragCancel: () => setState(() {
                        _drag = 0;
                        _dragging = false;
                      }),
                      child: AnimatedSlide(
                        offset: Offset(0, _drag / maxSheetHeight),
                        duration: _dragging
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: pu.Surface(
                          color: colors.page,
                          clipBehavior: Clip.antiAlias,
                          shape: const RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(38),
                            ),
                          ),
                          child: pu.SheetProvider<dynamic>(
                            type: pu.SheetType.bottomSheet,
                            child: Builder(builder: widget.builder),
                          ),
                        ),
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
  }
}

/// 弹层外壳：prism 紧凑 scaffold（拖拽条、标题栏、固定头/尾与滚动正文）。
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
  final Widget? titleWidget;
  final bool Function()? guard;
  final Widget? header;
  final double maxHeightFactor;

  @override
  State<SheetScaffold> createState() => _SheetScaffoldState();
}

class _SheetScaffoldState extends State<SheetScaffold> {
  bool _confirming = false;
  bool _closing = false;

  Future<void> _requestClose() async {
    if (!mounted || _closing || _confirming) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (widget.guard?.call() ?? false) {
      _confirming = true;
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final actions = widget.actions ?? const <Widget>[];
    final closeButton = Semantics(
      key: const ValueKey('sheet-close-button'),
      button: true,
      label: '关闭',
      onTap: _requestClose,
      excludeSemantics: true,
      child: PrismIconAction(
        glyph: prismGlyphFor(Icons.close_rounded),
        tooltip: '关闭',
        onPressed: _requestClose,
      ),
    );
    final titleWidget =
        widget.titleWidget ??
        Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: pu.AppTextStyle.headline.of(context, emphasized: true),
        );
    final bar = pu.AppBar(
      title: titleWidget,
      titleTextStyle: pu.AppTextStyle.headline.of(
        context,
        emphasized: true,
      ),
      actions: [...actions, closeButton],
      centerTitle: widget.titleWidget != null,
      toolbarHeight: 48,
    );

    final footerPanel = widget.footer == null
        ? null
        : Container(
            key: const ValueKey('sheet-footer'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.page.withValues(alpha: 0.0),
                  colors.page.withValues(alpha: 0.88),
                  colors.page,
                ],
                stops: const [0.0, 0.16, 1.0],
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  keyboardVisible ? 2 : 6,
                  16,
                  keyboardVisible ? 6 : 8,
                ),
                child: widget.footer!,
              ),
            ),
          );

    return PopScope(
      canPop: widget.guard == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestClose());
      },
      child: PrismBridge(
        child: PrismCardGlassScope(
          enabled: true,
          child: LayoutBuilder(
            builder: (sheetContext, constraints) {
              final isCompact =
                  pu.ScaffoldSurface.of(sheetContext).isCompact;
              final bodyChild = pu.LiquidGlassGroup(child: widget.child);
              return Column(
                // 紧凑弹层随内容高度 hugging：紧凑态用 min，铺满弹层时扩满可用高度。
                mainAxisSize: isCompact ? MainAxisSize.min : MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pu.SheetToolBar(dragHandle: isCompact, appBar: bar),
                  Flexible(
                    fit: isCompact ? FlexFit.loose : FlexFit.tight,
                    child: PrismAmbientBackground(
                      baseColor: colors.page,
                      intensity: 1.45,
                      child: LayoutBuilder(
                        builder: (scrollContext, scrollConstraints) {
                          final headerWidget = widget.header;
                          final headerBox = headerWidget == null
                              ? null
                              : Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    16,
                                    2,
                                    16,
                                    keyboardVisible ? 4 : 8,
                                  ),
                                  child: headerWidget,
                                );
                          // 当 header + 子内容高度不超过当前可视高度时，header 固定在顶部、
                          // 子内容自然排布；一旦高度不够（短屏 / 大字 / 键盘弹出），
                          // 就把 header 一并放进同一个滚动区，只保留 footer 固定。
                          final footerReserve = widget.footer == null
                              ? 0.0
                              : (keyboardVisible ? 110.0 : 250.0);
                          final room = (constraints.maxHeight - footerReserve - 72)
                              .clamp(0.0, double.infinity);
                          final mergeHeader =
                              widget.header != null &&
                              (room < 360 || keyboardVisible);
                          if (headerBox != null && !mergeHeader) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                headerBox,
                                Flexible(
                                  fit: FlexFit.loose,
                                  child: SingleChildScrollView(
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      widget.footer == null ? 24 : 8,
                                    ),
                                    physics:
                                        const BouncingScrollPhysics(
                                          parent:
                                              AlwaysScrollableScrollPhysics(),
                                        ),
                                    child: bodyChild,
                                  ),
                                ),
                              ],
                            );
                          }
                          return SingleChildScrollView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: EdgeInsets.fromLTRB(
                              16,
                              2,
                              16,
                              widget.footer == null ? 24 : 8,
                            ),
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ?headerBox,
                                bodyChild,
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  ?footerPanel,
                ],
              );
            },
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
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: pu.AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .copyWith(color: colors.text2),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: pu.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colors.text3),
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

/// 单行快捷金额/工时条：横向滚动 prism Chip，杜绝孤儿换行。
class QuickChipStrip extends StatelessWidget {
  const QuickChipStrip({
    super.key,
    required this.values,
    required this.onSelect,
    this.suffix,
    this.height = 40,
  });

  final List<double> values;
  final ValueChanged<double> onSelect;
  final String? suffix;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final value = values[index];
          final label =
              '${value == value.roundToDouble() ? value.toInt() : value}${suffix ?? ''}';
          return PrismElasticPress(
            maxGrowth: 8,
            maxPull: 3,
            child: pu.Chip(label: label, onPressed: () => onSelect(value)),
          );
        },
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
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          PrismElasticPress(
            maxGrowth: 8,
            maxPull: 3,
            child: pu.Chip(
              label: labelOf?.call(value) ?? '${_trim(value)}${suffix ?? ''}',
              selected: selected != null && (selected! - value).abs() < 0.001,
              onPressed: () => onSelect(value),
            ),
          ),
      ],
    );
  }

  String _trim(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
