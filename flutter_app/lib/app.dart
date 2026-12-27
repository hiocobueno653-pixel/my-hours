import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/glyph.dart' as pg;
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import 'core/measure_unit.dart';
import 'core/motion.dart';
import 'core/settings.dart';
import 'core/theme_tokens.dart';
import 'data/dates.dart';
import 'features/ledger/ledger_view.dart';
import 'features/mine/my_view.dart';
import 'features/mine/stats_page.dart';
import 'features/work/month_view.dart';
import 'platform/back_navigation.dart';
import 'state/app_controller.dart';
import 'state/timer_controller.dart';
import 'ui/prism_glyphs.dart';
import 'ui/prism_widgets.dart';
import 'ui/toast.dart';

/// 四个核心入口：工时 / 账本 / 统计 / 我的（HOURS_ONLY 省略账本）。
enum AppTab { work, ledger, stats, mine }

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.hoursOnly,
    required this.largeText,
    this.dockStyle = AppDockStyle.floating,
    this.tabTransition = AppTabTransition.slide,
    this.glassPreference = AppGlassPreference.standard,
  });

  final bool hoursOnly;
  final bool largeText;
  final AppDockStyle dockStyle;
  final AppTabTransition tabTransition;
  final AppGlassPreference glassPreference;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  final GlobalKey _tabContentKey = GlobalKey();
  final _ledgerBack = BackNavigation();
  AppTab _tab = AppTab.work;
  DateTime? _lastBackAt;
  bool _editorOpening = false;
  final Map<AppTab, Widget> _pageCache = {};
  final Map<AppTab, ScrollController> _tabScrolls = {
    for (final tab in AppTab.values) tab: ScrollController(),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(timerProvider.notifier).syncNotification(),
      );
    });
  }

  List<AppTab> get _tabs => widget.hoursOnly
      ? const [AppTab.work, AppTab.stats, AppTab.mine]
      : const [AppTab.work, AppTab.ledger, AppTab.stats, AppTab.mine];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final controller in _tabScrolls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(appControllerProvider.notifier).flushPendingPersist(),
      );
    }
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.largeText != widget.largeText ||
        oldWidget.hoursOnly != widget.hoursOnly) {
      _pageCache.clear();
      if (widget.hoursOnly && _tab == AppTab.ledger) {
        _tab = AppTab.work;
      }
    }
  }

  void _selectTab(AppTab tab) {
    if (tab == _tab) return;
    _lastBackAt = null;
    AppToast.dismiss();
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() => _tab = tab);
  }

  void _reselectTab() {
    _lastBackAt = null;
    HapticFeedback.selectionClick();
    final controller = _tabScrolls[_tab];
    if (controller == null || !controller.hasClients) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(0, duration: Timings.slow, curve: Curves2.out);
    }
  }

  Future<void> _openEditor(String date) async {
    if (_editorOpening || ModalRoute.isCurrentOf(context) == false) return;
    _editorOpening = true;
    _lastBackAt = null;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      if (widget.hoursOnly) {
        final record = ProviderScope.containerOf(
          context,
          listen: false,
        ).read(recordsByDateProvider)[date];
        await showDayEditor(context, date, record: record);
      } else {
        await showLedgerEditor(context, presetDate: date);
      }
    } finally {
      _editorOpening = false;
    }
  }

  void _handleQuickAdd() => unawaited(_openEditor(todayISO()));

  void _handleRootBack() {
    if (_tab == AppTab.ledger && _ledgerBack.dispatch()) {
      _lastBackAt = null;
      return;
    }
    if (_tab != AppTab.work) {
      _lastBackAt = null;
      FocusManager.instance.primaryFocus?.unfocus();
      AppToast.dismiss();
      setState(() => _tab = AppTab.work);
      return;
    }
    final now = DateTime.now();
    final last = _lastBackAt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    AppToast.show(context, '再按一次返回键退出应用');
  }

  Widget _pageFor(AppTab tab) {
    final page = _pageCache.putIfAbsent(tab, () {
      return switch (tab) {
        AppTab.work => MonthView(
          onOpenLedger: widget.hoursOnly ? null : _openEditor,
        ),
        AppTab.ledger => LedgerView(backNavigation: _ledgerBack),
        AppTab.stats => const StatsPage(),
        AppTab.mine => const MyView(),
      };
    });
    return PrimaryScrollController(controller: _tabScrolls[tab]!, child: page);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final floatingDock = widget.dockStyle == AppDockStyle.floating;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final dockClearance =
        (floatingDock ? math.max(16.0, bottomPad + 6.0) : bottomPad) +
        _BottomNavBar.dockHeight +
        10;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleRootBack();
      },
      child: Scaffold(
        backgroundColor: colors.page,
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final showSidebar = constraints.maxWidth >= 720;
            final showLabels = constraints.maxWidth >= 900;
            final tabView = _FlClashTabView(
              tabs: _tabs,
              active: _tab,
              slide: widget.tabTransition == AppTabTransition.slide,
              animate: !showSidebar,
              builder: _pageFor,
            );
            final mainArea = Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                KeyedSubtree(
                  key: _tabContentKey,
                  child: ColoredBox(color: colors.page, child: tabView),
                ),
                if (!showSidebar)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _BottomNavBar(
                      key: const ValueKey('app-dock'),
                      tabs: _tabs,
                      active: _tab,
                      floating: floatingDock,
                      onSelect: _selectTab,
                      onReselect: _reselectTab,
                      onQuickAdd: _handleQuickAdd,
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: showSidebar ? 16 : dockClearance,
                  child: const _SaveStatusBanner(),
                ),
              ],
            );
            if (!showSidebar) return mainArea;
            return Row(
              children: [
                _AppSidebar(
                  tabs: _tabs,
                  active: _tab,
                  showLabels: showLabels,
                  onSelect: (tab) {
                    if (tab == _tab) {
                      _reselectTab();
                    } else {
                      _selectTab(tab);
                    }
                  },
                  onQuickAdd: _handleQuickAdd,
                ),
                Expanded(child: mainArea),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// prism NavigationDock：四入口 + 独立记一笔玻璃圆钮。
class _BottomNavBar extends StatelessWidget {
  const _BottomNavBar({
    super.key,
    required this.tabs,
    required this.active,
    required this.floating,
    required this.onSelect,
    required this.onReselect,
    required this.onQuickAdd,
  });

  static const double dockHeight = 62;

  final List<AppTab> tabs;
  final AppTab active;
  final bool floating;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onReselect;
  final VoidCallback onQuickAdd;

  static String labelOf(BuildContext context, AppTab tab) => switch (tab) {
    AppTab.work => context.unit.quantity,
    AppTab.ledger => '账本',
    AppTab.stats => '统计',
    AppTab.mine => '我的',
  };

  static pg.Glyph glyphOf(AppTab tab) => switch (tab) {
    AppTab.work => PrismGlyphs.work,
    AppTab.ledger => PrismGlyphs.ledger,
    AppTab.stats => PrismGlyphs.stats,
    AppTab.mine => PrismGlyphs.mine,
  };

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final disable = media.disableAnimations;
    final highContrast = media.highContrast;
    if (!floating || disable || highContrast) {
      return _FixedDock(
        tabs: tabs,
        active: active,
        onSelect: onSelect,
        onReselect: onReselect,
        onQuickAdd: onQuickAdd,
      );
    }
    final activeIndex = tabs.indexOf(active).clamp(0, tabs.length - 1);
    final dock = pu.NavigationDock(
      destinations: [
        for (final tab in tabs)
          pu.NavigationDockDestination(
            glyph: glyphOf(tab),
            label: labelOf(context, tab),
          ),
      ],
      selectedIndex: activeIndex,
      onSelected: (index) {
        if (index == activeIndex) {
          onReselect();
        } else {
          onSelect(tabs[index]);
        }
      },
    );
    final bottomMargin = math.max(21.0, media.padding.bottom);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(padding: const EdgeInsets.only(right: 72), child: dock),
        Positioned(
          right: 21,
          bottom: bottomMargin + 3,
          child: _PrismQuickAddButton(
            hoursOnly: !tabs.contains(AppTab.ledger),
            onTap: onQuickAdd,
          ),
        ),
      ],
    );
  }
}

/// 固定底栏 / 减少动效 / 高对比降级：不使用任何模糊层。
class _FixedDock extends StatelessWidget {
  const _FixedDock({
    required this.tabs,
    required this.active,
    required this.onSelect,
    required this.onReselect,
    required this.onQuickAdd,
  });

  final List<AppTab> tabs;
  final AppTab active;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onReselect;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = pu.Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.page,
        border: Border(
          top: BorderSide(
            color: colors.divider.withValues(alpha: 0.75),
            width: 0.6,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _BottomNavBar.dockHeight,
          child: Row(
            children: [
              for (final tab in tabs)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 5,
                    ),
                    child: PrismElasticPress(
                      maxGrowth: 8,
                      maxPull: 3,
                      child: pu.PressSurface(
                        onPressed: () =>
                            tab == active ? onReselect() : onSelect(tab),
                        shape: pu.AppShape.full,
                        fill: tab == active
                            ? scheme.primaryContainer
                            : Colors.transparent,
                        look: pu.PressLook.ink,
                        childFills: true,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            GlyphIcon(
                              _BottomNavBar.glyphOf(tab),
                              size: 21,
                              color: tab == active
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 1),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _BottomNavBar.labelOf(context, tab),
                                maxLines: 1,
                                style: pu.AppTextStyle.caption2
                                    .of(context, emphasized: tab == active)
                                    .copyWith(
                                      color: tab == active
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: _PrismQuickAddButton(
                  hoursOnly: !tabs.contains(AppTab.ledger),
                  onTap: onQuickAdd,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 宽屏侧栏：prism 表面 + 单色线性图标，展开时显示品牌与文字。
class _AppSidebar extends StatelessWidget {
  const _AppSidebar({
    required this.tabs,
    required this.active,
    required this.showLabels,
    required this.onSelect,
    required this.onQuickAdd,
  });

  final List<AppTab> tabs;
  final AppTab active;
  final bool showLabels;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = pu.Theme.of(context).colorScheme;
    final width = showLabels ? 224.0 : 86.0;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: colors.page,
        border: Border(
          right: BorderSide(
            color: colors.divider.withValues(alpha: 0.7),
            width: 0.6,
          ),
        ),
      ),
      child: SafeArea(
        right: false,
        child: ListView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(10, 16, 10, 16),
          children: [
            if (showLabels)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 2, 6, 18),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/brand/app_icon.png',
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '时页',
                            style: pu.AppTextStyle.title2.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            'TIMEPAGE',
                            style: pu.AppTextStyle.caption2
                                .of(context, emphasized: true)
                                .copyWith(
                                  color: scheme.primary,
                                  letterSpacing: 0.6,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Center(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    child: Image.asset(
                      'assets/brand/app_icon.png',
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            for (final tab in tabs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: PrismElasticPress(
                  maxGrowth: 7,
                  maxPull: 2.5,
                  child: pu.PressSurface(
                    onPressed: () => onSelect(tab),
                    shape: pu.AppShape.all(16),
                    fill: tab == active
                        ? scheme.primaryContainer
                        : Colors.transparent,
                    look: pu.PressLook.ink,
                    childFills: true,
                    child: SizedBox(
                      height: 52,
                      child: Row(
                        mainAxisAlignment: showLabels
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        children: [
                          if (showLabels) const SizedBox(width: 10),
                          PrismIconBadge(
                            glyph: _BottomNavBar.glyphOf(tab),
                            size: 34,
                          ),
                          if (showLabels) ...[
                            const SizedBox(width: 12),
                            Text(
                              _BottomNavBar.labelOf(context, tab),
                              style: pu.AppTextStyle.subheadline
                                  .of(context, emphasized: tab == active)
                                  .copyWith(
                                    color: tab == active
                                        ? scheme.primary
                                        : scheme.onSurface,
                                  ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Center(
              child: _PrismQuickAddButton(
                hoursOnly: !tabs.contains(AppTab.ledger),
                onTap: onQuickAdd,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// prism 玻璃圆钮：带 `PrismElasticPress` 果冻弹性与触点玻璃辉光，
/// 玻璃关闭时退回 prism FilledButton（保留同样弹性动画）。
class _PrismQuickAddButton extends StatefulWidget {
  const _PrismQuickAddButton({required this.hoursOnly, required this.onTap});

  final bool hoursOnly;
  final VoidCallback onTap;

  @override
  State<_PrismQuickAddButton> createState() => _PrismQuickAddButtonState();
}

class _PrismQuickAddButtonState extends State<_PrismQuickAddButton> {
  final WidgetStatesController _states = WidgetStatesController();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_onStateChanged);
  }

  void _onStateChanged() {
    final next = _states.value.contains(WidgetState.pressed);
    if (next != _pressed && mounted) {
      setState(() => _pressed = next);
    }
  }

  @override
  void dispose() {
    _states.removeListener(_onStateChanged);
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final label = widget.hoursOnly ? '记工时' : '记一笔';
    final glass = pu.LiquidGlassScope.of(context);
    final button = PrismElasticPress(
      maxGrowth: 14,
      maxPull: 5,
      child: glass
          ? SizedBox.square(
              dimension: 56,
              child: pu.LiquidGlass(
                style: pu.LiquidGlassStyle.pill(scheme),
                borderRadius: BorderRadius.circular(28),
                shadows: pu.dockShadows(scheme),
                pressed: _pressed,
                child: pu.PressSurface(
                  fill: Colors.transparent,
                  shape: pu.AppShape.full,
                  look: pu.PressLook.ink,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    widget.onTap();
                  },
                  statesController: _states,
                  childFills: true,
                  clipsChild: true,
                  child: Center(
                    child: GlyphIcon(
                      PrismGlyphs.plus,
                      size: 26,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
            )
          : pu.IconButton.filled(
              onPressed: () {
                HapticFeedback.selectionClick();
                widget.onTap();
              },
              icon: GlyphIcon(
                PrismGlyphs.plus,
                size: 26,
                color: scheme.onPrimary,
              ),
              style: pu.ButtonStyle.from(
                fixedSize: const Size.square(56),
                shape: pu.AppShape.full,
                backgroundColor: scheme.primary,
                foregroundColor: scheme.onPrimary,
              ),
            ),
    );
    return Tooltip(
      key: const ValueKey('quick-add'),
      message: label,
      child: Semantics(button: true, label: label, child: button),
    );
  }
}

/// 写盘失败/隔离态提示。
class _SaveStatusBanner extends ConsumerWidget {
  const _SaveStatusBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failure = ref.watch(saveFailureProvider);
    final readOnly = ref.watch(archiveReadOnlyProvider);
    if (failure == null && !readOnly) return const SizedBox.shrink();
    final quarantined = readOnly || (failure?.quarantined ?? false);
    final scheme = pu.Theme.of(context).colorScheme;
    final message = quarantined
        ? '存档损坏，当前为只读。请到「我的 → 数据与备份」导入备份。'
        : (failure?.message ?? '保存失败，本次改动仅在内存中。');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: PrismCard(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          radius: pu.AppCorner.lg,
          fill: scheme.errorContainer,
          child: Row(
            children: [
              PrismGlyphOrIcon(
                quarantined ? Icons.shield_outlined : Icons.cloud_off_rounded,
                size: 20,
                color: scheme.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: pu.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onErrorContainer),
                ),
              ),
              if (failure != null)
                TextActionButton(
                  label: '重试',
                  onPressed: () => unawaited(
                    ref.read(appControllerProvider.notifier).retrySave(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 标签页切换：保留轻量方向视差与 Snapshot 冻结。
class _FlClashTabView extends StatefulWidget {
  const _FlClashTabView({
    required this.tabs,
    required this.active,
    required this.slide,
    required this.animate,
    required this.builder,
  });

  final List<AppTab> tabs;
  final AppTab active;
  final bool slide;
  final bool animate;
  final Widget Function(AppTab tab) builder;

  @override
  State<_FlClashTabView> createState() => _FlClashTabViewState();
}

class _FlClashTabViewState extends State<_FlClashTabView> {
  late final PageController _pageController = PageController(
    initialPage: _indexOf(widget.active),
  );
  List<int>? _order;
  int _transitionToken = 0;

  int _indexOf(AppTab tab) {
    final index = widget.tabs.indexOf(tab);
    return index < 0 ? 0 : index;
  }

  @override
  void didUpdateWidget(covariant _FlClashTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs.length != widget.tabs.length ||
        !_sameTabs(oldWidget.tabs, widget.tabs)) {
      _transitionToken++;
      _order = null;
      final target = _indexOf(widget.active);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(target);
        }
      });
      return;
    }
    if (oldWidget.active != widget.active) {
      unawaited(_navigateTo(widget.active));
    }
  }

  bool _sameTabs(List<AppTab> a, List<AppTab> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _navigateTo(AppTab tab) async {
    if (!mounted || !_pageController.hasClients) return;
    final target = _indexOf(tab);
    final token = ++_transitionToken;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final rawPage = _pageController.page?.round() ?? target;
    final current = (_order != null && rawPage < _order!.length)
        ? _order![rawPage]
        : rawPage.clamp(0, widget.tabs.length - 1);

    if (_order != null) {
      setState(() => _order = null);
      _pageController.jumpToPage(current);
    }

    if (disable || !widget.animate || current == target) {
      _pageController.jumpToPage(target);
      return;
    }

    if ((target - current).abs() > 1) {
      final adjacent = target > current ? target - 1 : target + 1;
      final swapped = List<int>.generate(widget.tabs.length, (i) => i);
      swapped[adjacent] = current;
      swapped[current] = adjacent;
      setState(() => _order = swapped);
      _pageController.jumpToPage(adjacent);
    }

    await _pageController.animateToPage(
      target,
      duration: widget.slide ? Timings.base : Timings.fast,
      curve: LiquidSprings.snappyCurve,
    );
    if (mounted && token == _transitionToken && _order != null) {
      setState(() => _order = null);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(target);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: widget.tabs.length,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<AppTab>) return null;
        final logical = widget.tabs.indexOf(key.value);
        if (logical == -1) return null;
        return _order?.indexOf(logical) ?? logical;
      },
      itemBuilder: (context, slotIndex) {
        final logicalIndex = _order?[slotIndex] ?? slotIndex;
        final tab = widget.tabs[logicalIndex];
        return _FlClashTabPage(
          key: ValueKey<AppTab>(tab),
          controller: _pageController,
          slotIndex: slotIndex,
          active: tab == widget.active,
          fadeMode: !widget.slide,
          child: widget.builder(tab),
        );
      },
    );
  }
}

class _FlClashTabPage extends StatefulWidget {
  const _FlClashTabPage({
    super.key,
    required this.controller,
    required this.slotIndex,
    required this.active,
    required this.fadeMode,
    required this.child,
  });

  final PageController controller;
  final int slotIndex;
  final bool active;
  final bool fadeMode;
  final Widget child;

  @override
  State<_FlClashTabPage> createState() => _FlClashTabPageState();
}

class _FlClashTabPageState extends State<_FlClashTabPage>
    with AutomaticKeepAliveClientMixin<_FlClashTabPage> {
  final SnapshotController _snapshot = SnapshotController();
  late final _TabFadeAnimation _fadeAnimation = _TabFadeAnimation();
  bool _moving = false;
  bool _disableAnimations = false;

  @override
  bool get wantKeepAlive => true;

  double _currentDelta() {
    final controller = widget.controller;
    final hasPage =
        controller.hasClients && controller.position.hasContentDimensions;
    final page = hasPage
        ? (controller.page ?? widget.slotIndex.toDouble())
        : widget.slotIndex.toDouble();
    return (page - widget.slotIndex).clamp(-1.0, 1.0);
  }

  void _syncMotion({bool allowSetState = true}) {
    final delta = _currentDelta();
    final absDelta = delta.abs();
    final moving = !_disableAnimations && absDelta > 0.001 && absDelta < 0.999;
    _snapshot.allowSnapshotting = moving;
    if (_disableAnimations) {
      _fadeAnimation.setValue(1.0);
    } else if (widget.fadeMode) {
      _fadeAnimation.setValue((1.0 - absDelta).clamp(0.0, 1.0));
    } else {
      final effectiveDelta = ((absDelta - 0.03) / 0.97).clamp(0.0, 1.0);
      _fadeAnimation.setValue(math.pow(1.0 - effectiveDelta, 1.6).toDouble());
    }
    if (_moving != moving) {
      _moving = moving;
      if (allowSetState && mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_syncMotion);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncMotion(allowSetState: false);
  }

  @override
  void didUpdateWidget(covariant _FlClashTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncMotion);
      widget.controller.addListener(_syncMotion);
    }
    _syncMotion(allowSetState: false);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncMotion);
    _fadeAnimation.dispose();
    _snapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final body = RepaintBoundary(
      child: ColoredBox(color: context.colors.page, child: widget.child),
    );
    final snapshotted = SnapshotWidget(
      controller: _snapshot,
      mode: SnapshotMode.permissive,
      child: body,
    );
    final gated = TickerMode(
      enabled: widget.active || _moving,
      child: IgnorePointer(
        ignoring: !widget.active,
        child: ExcludeSemantics(
          excluding: !widget.active,
          child: ExcludeFocus(excluding: !widget.active, child: snapshotted),
        ),
      ),
    );
    if (_disableAnimations) return gated;
    return AnimatedBuilder(
      animation: widget.controller,
      child: FadeTransition(opacity: _fadeAnimation, child: gated),
      builder: (context, child) => FractionalTranslation(
        translation: Offset(
          _currentDelta() * (widget.fadeMode ? 1.0 : 0.86),
          0,
        ),
        child: child,
      ),
    );
  }
}

class _TabFadeAnimation extends Animation<double>
    with
        AnimationEagerListenerMixin,
        AnimationLocalListenersMixin,
        AnimationLocalStatusListenersMixin {
  double _value = 1.0;

  @override
  double get value => _value;

  @override
  AnimationStatus get status =>
      _value <= 0 ? AnimationStatus.dismissed : AnimationStatus.completed;

  void setValue(double next) {
    if ((_value - next).abs() < 0.0005) return;
    _value = next;
    notifyListeners();
  }
}
