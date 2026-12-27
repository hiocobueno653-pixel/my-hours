/// prism_ui 弹出菜单适配：保留业务层熟悉的 GlassMenuAction 语义，
/// 视觉、锚点生长、返回收拢、子菜单展开全部交给 prism_ui.PopupMenu。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';
import 'prism_kit.dart';
import 'prism_widgets.dart';

/// 业务菜单项：兼容扁平动作、分组标题、勾选态与二级子菜单。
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

List<pu.PopupMenuItem> prismMenuItemsOf(List<GlassMenuAction> items) {
  return [
    for (final item in items)
      pu.PopupMenuItem(
        label: item.label,
        subtitle: item.subtitle,
        glyph: prismGlyphFor(item.icon),
        danger: item.danger,
        checked: item.selected ? true : null,
        section: item.sectionTitle != null || item.dividerBefore
            ? pu.PopupMenuSection(title: item.sectionTitle)
            : null,
        onPressed: item.isSubmenu ? null : item.onSelected,
        subItems: item.isSubmenu ? prismMenuItemsOf(item.children!) : const [],
      ),
  ];
}

/// 从指定锚点打开 prism 锚定菜单。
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
  final media = MediaQuery.of(context);
  final anchor =
      anchorRect ??
      (anchorOffset != null
          ? Rect.fromCenter(center: anchorOffset, width: 32, height: 32)
          : Rect.fromCenter(
              center: Offset(media.size.width - 40, media.padding.top + 48),
              width: 42,
              height: 42,
            ));
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(HapticFeedback.selectionClick());
  final route = pu.AnchoredPopupRoute<void>(
    barrierLabel: '关闭菜单',
    anchorOf: () => anchor,
    placement: preferRightAlign
        ? pu.PopupPlacement.overAnchorEnd
        : pu.PopupPlacement.overAnchorStart,
    builder: (_) => pu.PopupMenu(items: prismMenuItemsOf(items)),
  );
  await navigator.push<void>(route);
  if (!context.mounted) return;
  if (sourceRoute?.isCurrent == false) return;
}

/// 单选项下拉按钮：prism 锚点菜单 + 清晰的上下双向箭头。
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

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    return PrismBridge(
      child: pu.PopupAnchor(
        placement: pu.PopupPlacement.overAnchorEnd,
        targetBuilder: (open) => Semantics(
          button: true,
          label: '${labelOf(selected)}，展开选项',
          child: PrismElasticPress(
            maxGrowth: 8,
            maxPull: 3,
            child: pu.Card(
              radius: pu.AppCorner.full,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              fill: context.colors.isDark
                  ? scheme.surfaceContainerHigh
                  : scheme.surfaceBright,
              onPressed: open,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labelOf(selected),
                    maxLines: 1,
                    style: pu.AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(width: 6),
                  PrismGlyphOrIcon(
                    Icons.unfold_more_rounded,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        popupBuilder: (_) => pu.PopupMenu(
          items: [
            for (final value in values)
              pu.PopupMenuItem(
                label: labelOf(value),
                checked: value == selected ? true : null,
                onPressed: value == selected ? null : () => onChanged(value),
              ),
          ],
        ),
      ),
    );
  }
}

/// 顶栏更多操作：prism 原生锚点弹出菜单。
class GlassMenuButton extends StatefulWidget {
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

  @override
  State<GlassMenuButton> createState() => _GlassMenuButtonState();
}

class _GlassMenuButtonState extends State<GlassMenuButton> {
  bool _alive = true;

  @override
  void dispose() {
    _alive = false;
    super.dispose();
  }

  List<GlassMenuAction> _guardItems(List<GlassMenuAction> items) {
    return [
      for (final item in items)
        GlassMenuAction(
          label: item.label,
          icon: item.icon,
          subtitle: item.subtitle,
          danger: item.danger,
          selected: item.selected,
          dividerBefore: item.dividerBefore,
          sectionTitle: item.sectionTitle,
          children: item.children == null ? null : _guardItems(item.children!),
          onSelected: item.onSelected == null
              ? null
              : () {
                  if (_alive) item.onSelected!();
                },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PrismBridge(
      child: pu.PopupAnchor(
        placement: pu.PopupPlacement.overAnchorEnd,
        targetBuilder: (open) => PrismIconAction(
          icon: widget.icon,
          tooltip: widget.tooltip,
          onPressed: open,
        ),
        popupBuilder: (_) =>
            pu.PopupMenu(items: prismMenuItemsOf(_guardItems(widget.items))),
      ),
    );
  }
}

/// 长按上下文菜单：prism 锚定菜单 + 轻量按压高亮。
class LiquidContextMenuRegion extends StatefulWidget {
  const LiquidContextMenuRegion({
    super.key,
    required this.itemsBuilder,
    required this.child,
    this.panelWidth = 188,
    this.highlightRadius = pu.AppCorner.md,
  });

  final List<GlassMenuAction> Function() itemsBuilder;
  final Widget child;
  final double panelWidth;
  final double highlightRadius;

  @override
  State<LiquidContextMenuRegion> createState() =>
      _LiquidContextMenuRegionState();
}

class _LiquidContextMenuRegionState extends State<LiquidContextMenuRegion> {
  bool _highlighted = false;

  Future<void> _handleLongPress(LongPressStartDetails details) async {
    final items = widget.itemsBuilder();
    if (items.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() => _highlighted = true);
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
      if (mounted) setState(() => _highlighted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    return GestureDetector(
      onLongPressStart: _handleLongPress,
      child: AnimatedScale(
        scale: _highlighted ? 0.985 : 1,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: _highlighted
                ? scheme.onSurface.withValues(alpha: 0.06)
                : Colors.transparent,
            shape: pu.AppShape.all(widget.highlightRadius),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
