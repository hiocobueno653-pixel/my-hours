/// 兼容旧调用点的 prism_ui 顶栏：新页面直接使用 [PrismPageScaffold]。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/theme_tokens.dart';
import 'prism_kit.dart';

/// 与内容顶部留白对齐，标题区域以页面色遮住滚入的文字。
const _headerFadeExtent = 24.0;

class PinnedHeader extends StatelessWidget {
  const PinnedHeader({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.height = pu.pageToolbarHeight,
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

  static double totalHeight(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
    bool hasBottom = false,
    double bottomHeight = 48,
  }) =>
      MediaQuery.paddingOf(context).top +
      height +
      (hasBottom ? bottomHeight : 0);

  static double contentTopPadding(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
    bool hasBottom = false,
    double bottomHeight = 48,
  }) =>
      totalHeight(
        context,
        height: height,
        hasBottom: hasBottom,
        bottomHeight: bottomHeight,
      ) +
      24;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final scheme = pu.Theme.of(context).colorScheme;
    Widget titleWidget = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (onTitleLongPress != null) {
      titleWidget = Semantics(
        header: true,
        hint: titleHint,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: (details) {
            HapticFeedback.mediumImpact();
            onTitleLongPress!(details.globalPosition);
          },
          child: titleWidget,
        ),
      );
    }
    return SizedBox(
      height: topInset + height + (bottom != null ? bottomHeight : 0),
      child: PrismBridge(
        child: pu.FloatingHeader(
          backgroundColor: scheme.surface,
          fadeStart: 1,
          overhang: _headerFadeExtent,
          scrimOpacity: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: topInset + height,
                child: pu.AppBar(
                  leading: leading,
                  title: titleWidget,
                  titleTextStyle: pu.AppTextStyle.largeTitle.of(context),
                  actions: actions ?? const [],
                  toolbarHeight: height,
                ),
              ),
              if (bottom != null) SizedBox(height: bottomHeight, child: bottom),
            ],
          ),
        ),
      ),
    );
  }
}

class PinnedSubHeader extends StatelessWidget {
  const PinnedSubHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.actions,
    this.height = pu.pageToolbarHeight,
  });

  final String title;
  final VoidCallback onBack;
  final List<Widget>? actions;
  final double height;

  static double totalHeight(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
  }) => MediaQuery.paddingOf(context).top + height;

  static double contentTopPadding(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
  }) => totalHeight(context, height: height) + 24;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: topInset + height,
      child: PrismBridge(
        child: pu.FloatingHeader(
          backgroundColor: pu.Theme.of(context).colorScheme.surface,
          fadeStart: 1,
          overhang: _headerFadeExtent,
          scrimOpacity: 1,
          child: pu.AppBar(
            leading: PrismIconAction(
              glyph: prismGlyphFor(Icons.arrow_back_ios_new_rounded),
              tooltip: '返回',
              onPressed: onBack,
            ),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            titleTextStyle: pu.AppTextStyle.largeTitle.of(context),
            actions: actions ?? const [],
            toolbarHeight: height,
          ),
        ),
      ),
    );
  }
}

/// 搜索切换顶栏：prism AppBar 内切换标题与 SearchField。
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
    this.actions,
    this.idleActionCluster,
    this.height = pu.pageToolbarHeight,
  });

  final String title;
  final bool searching;
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<bool> onSearchingChanged;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final List<Widget>? actions;
  final Widget? idleActionCluster;
  final double height;

  static double totalHeight(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
  }) => MediaQuery.paddingOf(context).top + height;

  static double contentTopPadding(
    BuildContext context, {
    double height = pu.pageToolbarHeight,
  }) => totalHeight(context, height: height) + 24;

  @override
  State<MorphingSearchHeader> createState() => _MorphingSearchHeaderState();
}

class _MorphingSearchHeaderState extends State<MorphingSearchHeader> {
  final FocusNode _focus = FocusNode();

  @override
  void didUpdateWidget(covariant MorphingSearchHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searching && !oldWidget.searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.searching) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: topInset + widget.height,
      child: PrismBridge(
        child: pu.FloatingHeader(
          backgroundColor: pu.Theme.of(context).colorScheme.surface,
          fadeStart: 1,
          overhang: _headerFadeExtent,
          scrimOpacity: 1,
          child: pu.AppBar(
            toolbarHeight: widget.height,
            leading: widget.searching
                ? PrismIconAction(
                    glyph: prismGlyphFor(Icons.chevron_left_rounded),
                    tooltip: '关闭搜索',
                    onPressed: () {
                      _focus.unfocus();
                      widget.onSearchingChanged(false);
                    },
                  )
                : null,
            title: widget.searching
                ? KeyedSubtree(
                    key: const ValueKey('header-search-active'),
                    child: pu.SearchField(
                      controller: widget.controller,
                      focusNode: _focus,
                      autofocus: true,
                      hintText: widget.hintText,
                      fill: context.colors.block,
                      onChanged: widget.onQueryChanged,
                      onSubmitted: () {},
                    ),
                  )
                : KeyedSubtree(
                    key: const ValueKey('header-search-idle'),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
            titleTextStyle: pu.AppTextStyle.largeTitle.of(context),
            actions: widget.searching
                ? const []
                : widget.idleActionCluster != null
                ? [widget.idleActionCluster!]
                : [
                    ...?widget.actions,
                    PrismIconAction(
                      glyph: prismGlyphFor(Icons.search_rounded),
                      tooltip: '搜索',
                      onPressed: () => widget.onSearchingChanged(true),
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}
