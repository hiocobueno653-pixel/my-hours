/// prism_ui 原生前端套件：页面骨架、卡片、分组列表、图标按钮与菜单。
///
/// 这一层只做「把时页的业务语义接到 prism_ui」的薄适配；视觉、间距、
/// 圆角、排版、按压反馈和动效全部由 prism_ui 组件提供。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart'
    show Icon, IconData, Icons, Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart' as pg;
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';
import 'prism_l10n.dart';
import 'prism_scope.dart';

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
                    child: SizedBox.square(
                      dimension: pu.listRowMinHeight,
                      child: leading,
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
      body: body,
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

/// prism 内容卡：统一 26px 连续超椭圆、纸面层级与按压缩放。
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

  @override
  Widget build(BuildContext context) {
    final card = pu.Card(
      onPressed: onPressed,
      radius: radius,
      padding: padding.resolve(Directionality.of(context)),
      fill: fill,
      enterAnimated: enterAnimated,
      isSelected: isSelected,
      fillsSelection: fillsSelection,
      inert: inert,
      child: child,
    );
    return margin == null ? card : Padding(padding: margin!, child: card);
  }
}

/// 分组卡片：内部 ListRow 共用一张超椭圆卡，用细发丝线分隔。
class PrismGroupCard extends StatelessWidget {
  const PrismGroupCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(vertical: 2),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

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
      padding: padding,
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }
}

/// prism 原生行：无自绘背景，交给外层 [PrismCard] 或 [PrismGroupCard] 承载。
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
                  const GlyphIcon(
                    pg.Glyph([
                      pg.GlyphPolyline([
                        pg.GlyphVertex(9, 5.5),
                        pg.GlyphVertex(15.5, 12, 0.4),
                        pg.GlyphVertex(9, 18.5),
                      ], role: pg.GlyphRole.line),
                    ]),
                    size: 18,
                  ),
              ],
            ),
    );
    if (onTap == null) return row;
    return pu.PressRegion(
      onTap: onTap,
      shape: pu.AppShape.all(pu.AppCorner.md),
      overlay: pu.PressRegion.pressOverlay,
      child: row,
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
class PrismIconBadge extends StatelessWidget {
  const PrismIconBadge({
    super.key,
    this.icon,
    this.glyph,
    this.danger = false,
    this.size = 38,
  }) : assert(icon != null || glyph != null);

  final IconData? icon;
  final pg.Glyph? glyph;
  final bool danger;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final color = danger ? scheme.error : scheme.onSurfaceVariant;
    final fill = context.colors.isDark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainer;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: fill,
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

/// prism 顶栏动作按钮：44dp 触控区，原生按压回弹与聚焦环。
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
    final child = glyph != null
        ? GlyphIcon(glyph!, size: size, color: scheme.onSurface)
        : Icon(icon, size: size, color: scheme.onSurface);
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
    return button;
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
    final button = glyph != null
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
        : pu.FilledButton(onPressed: onPressed, child: labelWidget);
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
    final button = glyph != null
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
        : pu.OutlinedButton(onPressed: onPressed, child: labelWidget);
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
