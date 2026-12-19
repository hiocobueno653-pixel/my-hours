import 'dart:async';
import 'dart:math' as math;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import 'core/glass_policy.dart';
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
import 'ui/toast.dart';
import 'ui/prism_glyphs.dart';
import 'ui/prism_scope.dart';
import 'ui/widgets.dart';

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
  final LayerBackdrop _backdrop = LayerBackdrop();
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
    _backdrop.dispose();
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
    setState(() {
      _tab = tab;
    });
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

  // 只在保存时切换月份；查看往月时打开又取消，不应丢掉阅读位置。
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

  void _handleQuickAdd() {
    unawaited(_openEditor(todayISO()));
  }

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
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final glassPolicy = resolveGlassEffectPolicy(
      widget.glassPreference,
      liquidSupported: GlassDeviceTier.instance.quality == GlassQuality.liquid,
      reduceEffects: disable || MediaQuery.highContrastOf(context),
    );
    final floatingDock = widget.dockStyle == AppDockStyle.floating;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final dockClearance =
        (floatingDock ? math.max(16.0, bottomPad + 6.0) : bottomPad) +
        _BottomNavBar.dockHeight +
        10;

    return GlassMaterialScope(
      opaque: widget.glassPreference == AppGlassPreference.none,
      child: PopScope(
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

              final needsDockBackdrop =
                  !showSidebar &&
                  floatingDock &&
                  glassPolicy.dockQuality == GlassQuality.liquid;
              final tabContent = KeyedSubtree(
                key: _tabContentKey,
                child: OverlayBackdropScope(
                  backdrop: needsDockBackdrop ? _backdrop : null,
                  child: AppBackdropScope(
                    backdrop: nativeBackdrop,
                    child: AppPageBackground(child: tabView),
                  ),
                ),
              );
              final mainArea = AppBackdropScope(
                backdrop: needsDockBackdrop ? _backdrop : nativeBackdrop,
                child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    if (needsDockBackdrop)
                      BackdropLayer(
                        backdrop: _backdrop,
                        motionPixelRatio:
                            AppGlassTokens.backdropMotionPixelRatio,
                        changeMargin: 24.0,
                        child: tabContent,
                      )
                    else
                      tabContent,
                    if (!showSidebar)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _BottomNavBar(
                          key: const ValueKey('app-dock'),
                          tabs: _tabs,
                          active: _tab,
                          backdrop: needsDockBackdrop
                              ? _backdrop
                              : nativeBackdrop,
                          glassQuality: glassPolicy.dockQuality,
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
                ),
              );

              if (!showSidebar) return mainArea;
              return Row(
                children: [
                  _AppSidebar(
                    tabs: _tabs,
                    active: _tab,
                    showLabels: showLabels,
                    onSelect: (tab) =>
                        tab == _tab ? _reselectTab() : _selectTab(tab),
                    onQuickAdd: _handleQuickAdd,
                  ),
                  Expanded(child: mainArea),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// FlClash 双模式 PageView 标签切换：
/// - 滑动模式：整屏水平滑动（320ms Curves2.out），跨 >1 页时先临时换位到相邻槽位，
///   绝不构建和绘制中间路过的页面；
/// - 淡入模式：在同一 PageView 上抵消位移做原地交叉淡入（200ms Curves2.inOut），
///   且离位运动中的页由 SnapshotWidget 冻结重绘，保证 120fps 不掉帧。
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

    // 两种模式统一走干脆轻弹曲线：滑动模式只保留 14% 方向视差（见
    // _FlClashTabPageState.build 的 FractionalTranslation），不再整屏横推。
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
      // 滑动模式的视差只有 14%，弹簧曲线的尾部微过冲会让旧页在落定瞬间
      // 反向多走一点（透明度抖动）；先把 < 0.03 的残留归零再算淡化。
      final effectiveDelta = ((absDelta - 0.03) / 0.97).clamp(0.0, 1.0);
      _fadeAnimation.setValue(math.pow(1.0 - effectiveDelta, 1.6).toDouble());
    }
    if (_moving != moving) {
      _moving = moving;
      if (allowSetState && mounted) {
        setState(() {});
      }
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
    final disable = _disableAnimations;
    final body = RepaintBoundary(
      child: ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: widget.child,
      ),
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

    if (disable) return gated;

    return AnimatedBuilder(
      animation: widget.controller,
      child: FadeTransition(opacity: _fadeAnimation, child: gated),
      builder: (context, child) {
        // 滑动模式：PageView 已经位移 100%，反向抵消 86% → 净剩 14%
        // 方向视差；淡入模式抵消 100% → 原地纯淡入。
        return FractionalTranslation(
          translation: Offset(
            _currentDelta() * (widget.fadeMode ? 1.0 : 0.86),
            0,
          ),
          child: child,
        );
      },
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

/// 落定式底部导航栏：实底卡片面 + 1px 顶分割线，永不遮挡日历或列表内容。
class _BottomNavBar extends StatelessWidget {
  const _BottomNavBar({
    super.key,
    required this.tabs,
    required this.active,
    required this.backdrop,
    required this.glassQuality,
    required this.floating,
    required this.onSelect,
    required this.onReselect,
    required this.onQuickAdd,
  });

  static const double dockHeight = 60;
  static const double _maxWidth = 352;
  static const double _orbGap = 10;

  final List<AppTab> tabs;
  final AppTab active;
  final Backdrop backdrop;
  final GlassQuality glassQuality;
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

  static const _icons = {
    AppTab.work: Icons.schedule_outlined,
    AppTab.ledger: Icons.account_balance_wallet_outlined,
    AppTab.stats: Icons.pie_chart_outline_rounded,
    AppTab.mine: Icons.account_circle_outlined,
  };

  static const _activeIcons = {
    AppTab.work: Icons.schedule_rounded,
    AppTab.ledger: Icons.account_balance_wallet_rounded,
    AppTab.stats: Icons.pie_chart_rounded,
    AppTab.mine: Icons.account_circle_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final activeIndex = tabs.indexOf(active).clamp(0, tabs.length - 1);

    // prism_ui 的 NavigationDock：透镜跟随手指、逐项放大、弹性回弹。
    // 玻璃开启时接管悬浮底栏；其余（减少动效 / 高对比 / 纯色）仍走原实现。
    if (floating &&
        !disable &&
        !highContrast &&
        PrismUiScope.enabledOf(context)) {
      final dock = pu.NavigationDock(
        destinations: [
          for (final tab in tabs)
            pu.NavigationDockDestination(
              glyph: switch (tab) {
                AppTab.work => PrismGlyphs.work,
                AppTab.ledger => PrismGlyphs.ledger,
                AppTab.stats => PrismGlyphs.stats,
                AppTab.mine => PrismGlyphs.mine,
              },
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
      // 「记一笔」独立成一颗玻璃圆钮，不与四个页面入口同槽位：
      // 右侧留出 16 + 56 + 10 的宽度，让 dock 让位、互不重叠。
      final bottomMargin = math.max(21.0, MediaQuery.paddingOf(context).bottom);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(padding: const EdgeInsets.only(right: 82), child: dock),
          Positioned(
            right: 16,
            bottom: bottomMargin + 3,
            child: _PrismQuickAddButton(
              hoursOnly: !tabs.contains(AppTab.ledger),
              onTap: onQuickAdd,
            ),
          ),
        ],
      );
    }

    if (!floating) {
      final barColor = AppGlassTokens.overlayFill(
        colors,
        highContrast: highContrast,
      );
      final barSurface = DecoratedBox(
        decoration: BoxDecoration(
          color: barColor,
          border: Border(
            top: BorderSide(
              color: colors.isDark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.06),
              width: 0.8,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                for (final tab in tabs) ...[
                  if (tab == AppTab.stats)
                    _QuickAddButton(
                      hoursOnly: !tabs.contains(AppTab.ledger),
                      onTap: onQuickAdd,
                    ),
                  Expanded(
                    child: Pressable(
                      onTap: () {
                        if (tab == active) {
                          onReselect();
                        } else {
                          onSelect(tab);
                        }
                      },
                      haptic: false,
                      shape: Radii.pillShape,
                      child: _DockTabContent(
                        tab: tab,
                        selected: tab == active,
                        disableAnimations: disable,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
      // 落定式底栏是全宽背景容器：不再挂载任何全宽高斯模糊层，
      // 只使用实底叠加色调，避免模糊外溢与水平硬切线。
      return barSurface;
    }

    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final bottomOffset = math.max(14.0, bottomPad + 8.0);
    // 胶囊宽度只由屏幕宽度决定，与滚动位置、账目数量无关，杜绝横向挤压跳动。
    final available = math.max(
      0.0,
      MediaQuery.sizeOf(context).width - 32 - dockHeight - _orbGap,
    );
    final dockWidth = math.min(_maxWidth, available);
    final opaque =
        highContrast || disable || GlassMaterialScope.opaqueOf(context);
    final resolvedDockQuality = opaque ? GlassQuality.plain : glassQuality;
    final dockContainer = AppGlassTokens.chromeFill(
      colors,
      highContrast: opaque,
    );

    return GlassQualityScope(
      quality: resolvedDockQuality,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: dockHeight + bottomOffset + 16,
            child: IgnorePointer(
              child: DockEdgeMask(
                dockOffset: bottomOffset,
                dockHeight: dockHeight,
                fadeAbove: 16,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomOffset),
            child: Center(
              child: RepaintBoundary(
                child: LiquidGlassTheme(
                  colors: LiquidGlassTheme.of(context).copyWith(
                    accent: colors.primary,
                    content: colors.text,
                    container: dockContainer,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: dockWidth,
                        child: opaque
                            ? _solidTabs(disable)
                            : LiquidBottomTabs(
                                selectedTabIndex: activeIndex,
                                onTabSelected: (index) {
                                  if (index >= 0 && index < tabs.length) {
                                    onSelect(tabs[index]);
                                  }
                                },
                                onTabReselected: (_) => onReselect(),
                                backdrop: backdrop,
                                tabsCount: tabs.length,
                                height: dockHeight,
                                isInteractive: !disable,
                                children: [
                                  for (final tab in tabs)
                                    LiquidBottomTab(
                                      onPressed: () {
                                        if (tab == active) {
                                          onReselect();
                                        } else {
                                          onSelect(tab);
                                        }
                                      },
                                      children: [_LiquidTabFace(tab: tab)],
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(width: _orbGap),
                      _QuickAddButton(
                        hoursOnly: !tabs.contains(AppTab.ledger),
                        backdrop: backdrop,
                        onTap: onQuickAdd,
                      ),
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

  Widget _solidTabs(bool disableAnimations) => LiquidGlassSurface(
    height: dockHeight,
    padding: const EdgeInsets.all(4),
    refract: false,
    child: Row(
      children: [
        for (final tab in tabs)
          Expanded(
            child: Pressable(
              onTap: () => tab == active ? onReselect() : onSelect(tab),
              haptic: false,
              shape: Radii.pillShape,
              child: _DockTabContent(
                tab: tab,
                selected: tab == active,
                disableAnimations: disableAnimations,
              ),
            ),
          ),
      ],
    ),
  );
}

/// prism_ui 底栏旁独立的快捷记账圆钮。
class _PrismQuickAddButton extends StatelessWidget {
  const _PrismQuickAddButton({required this.hoursOnly, required this.onTap});

  final bool hoursOnly;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final label = hoursOnly ? '记工时' : '记一笔';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Pressable(
          onTap: onTap,
          shape: Radii.pillShape,
          pressedScale: 0.94,
          child: SizedBox.square(
            dimension: 56,
            child: pu.LiquidGlass(
              // 与 NavigationDock 的 _DockSurface 使用同一档 pill 玻璃材质，
              // 不换 regular（那会让圆钮比底栏更白、更霧）。
              style: pu.LiquidGlassStyle.pill(scheme),
              borderRadius: BorderRadius.circular(28),
              child: Center(
                child: GlyphIcon(
                  PrismGlyphs.plus,
                  size: 26,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 三种导航布局共用同一快捷入口，纯工时版直接编辑今天的记录。
class _QuickAddButton extends StatelessWidget {
  const _QuickAddButton({
    required this.hoursOnly,
    this.backdrop,
    required this.onTap,
  });

  final bool hoursOnly;
  final Backdrop? backdrop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final label = hoursOnly ? '记录今日${context.unit.quantity}' : '记一笔账';
    final glass = backdrop;
    return Tooltip(
      key: const ValueKey('quick-add'),
      message: label,
      child: Pressable(
        onTap: onTap,
        shape: Radii.pillShape,
        pressedScale: glass == null ? 0.92 : 0.97,
        child: glass == null
            ? SizedBox.square(
                dimension: 48,
                child: CircleAvatar(
                  backgroundColor: colors.primary,
                  child: Icon(
                    Icons.add_rounded,
                    size: 26,
                    color: colors.onPrimary,
                  ),
                ),
              )
            : _DockGlassOrb(
                backdrop: glass,
                diameter: _BottomNavBar.dockHeight,
                interactive:
                    !MediaQuery.highContrastOf(context) &&
                    !MediaQuery.disableAnimationsOf(context),
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 27,
                    color: colors.primary,
                  ),
                ),
              ),
      ),
    );
  }
}

/// 与 [LiquidBottomTabs] 共用同一套 DrawBackdrop、底色、镜面棱边与阴影的独立圆形浮钮。
class _DockGlassOrb extends StatefulWidget {
  const _DockGlassOrb({
    required this.backdrop,
    required this.diameter,
    required this.interactive,
    required this.child,
  });

  final Backdrop backdrop;
  final double diameter;
  final bool interactive;
  final Widget child;

  @override
  State<_DockGlassOrb> createState() => _DockGlassOrbState();
}

class _DockGlassOrbState extends State<_DockGlassOrb>
    with TickerProviderStateMixin {
  InteractiveHighlight? _highlight;

  InteractiveHighlight _ensureHighlight() =>
      _highlight ??= InteractiveHighlight(vsync: this);

  @override
  void dispose() {
    _highlight?.dispose();
    super.dispose();
  }

  void _applyLayerDeformation(GlassLayer layer) {
    final highlight = _highlight;
    if (highlight == null) return;
    final press = resolveGlassDrop(layer.size, highlight);
    layer
      ..scaleX = press.scaleX
      ..scaleY = press.scaleY
      ..translationX = press.translationX
      ..translationY = press.translationY;
  }

  @override
  Widget build(BuildContext context) {
    final containerColor = LiquidGlassTheme.of(context).container;
    if (GlassMaterialScope.opaqueOf(context) ||
        MediaQuery.highContrastOf(context) ||
        MediaQuery.disableAnimationsOf(context)) {
      return LiquidGlassSurface(
        height: widget.diameter,
        width: widget.diameter,
        refract: false,
        child: widget.child,
      );
    }
    final highlight = widget.interactive ? _ensureHighlight() : null;
    final inner = SizedBox.square(
      dimension: widget.diameter,
      child: widget.child,
    );
    return DrawBackdrop(
      backdrop: widget.backdrop,
      shape: () => const Capsule(),
      effects: (scope) => scope
        ..vibrancy()
        ..blur(AppGlassTokens.chromeBlur)
        ..lens(24, 24),
      layerBlock: highlight != null ? _applyLayerDeformation : null,
      repaint: highlight,
      onDrawSurface: (canvas, size) {
        canvas.drawRect(Offset.zero & size, Paint()..color = containerColor);
      },
      isolateSurface: false,
      child: highlight?.wrapGestures(child: inner) ?? inner,
    );
  }
}

class _LiquidTabFace extends StatelessWidget {
  const _LiquidTabFace({required this.tab});

  final AppTab tab;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final inAccentCopy =
        context
            .getElementForInheritedWidgetOfExactType<LiquidBottomTabScale>() !=
        null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 2,
      children: [
        Icon(
          inAccentCopy
              ? _BottomNavBar._activeIcons[tab]
              : _BottomNavBar._icons[tab],
          size: 20.5,
          color: colors.text2,
        ),
        Text(
          _BottomNavBar.labelOf(context, tab),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            height: 1.15,
            fontWeight: inAccentCopy ? FontWeight.w600 : FontWeight.w500,
            color: colors.text2,
          ),
        ),
      ],
    );
  }
}

class _DockTabContent extends StatelessWidget {
  const _DockTabContent({
    required this.tab,
    required this.selected,
    required this.disableAnimations,
  });

  final AppTab tab;
  final bool selected;
  final bool disableAnimations;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final label = _BottomNavBar.labelOf(context, tab);
    final icon = selected
        ? _BottomNavBar._activeIcons[tab]!
        : _BottomNavBar._icons[tab]!;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: motionDuration(
              Timings.fast,
              disableAnimations: disableAnimations,
            ),
            curve: Curves2.out,
            width: selected ? 48 : 34,
            height: 28,
            decoration: ShapeDecoration(
              color: selected ? colors.primaryContainer : Colors.transparent,
              shape: Radii.pillShape,
            ),
            child: Icon(
              icon,
              size: 21,
              color: selected ? colors.primary : colors.text3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              height: 1.2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.primary : colors.text3,
            ),
          ),
        ],
      ),
    );
  }
}

/// 写盘失败/隔离态的全局常驻提示。
///
/// 原先 `_persist` 失败只写日志，用户会看到界面已经变了、重启却丢了。
/// 这里把状态放到 Dock 上方，不遮住顶栏；磁盘错误提供「重试」，隔离态
/// 则明确指向备份恢复入口。
class _SaveStatusBanner extends ConsumerWidget {
  const _SaveStatusBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failure = ref.watch(saveFailureProvider);
    final readOnly = ref.watch(archiveReadOnlyProvider);
    if (failure == null && !readOnly) {
      return const SizedBox.shrink();
    }
    final quarantined = readOnly || (failure?.quarantined ?? false);
    final colors = context.colors;
    final message = quarantined
        ? '存档损坏，当前为只读。请到「我的 → 数据与备份」导入备份。'
        : (failure?.message ?? '保存失败，本次改动仅在内存中。');

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: Gaps.lg),
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          decoration: ShapeDecoration(
            color: colors.expenseSoft,
            shape: Radii.shape(Radii.md),
            shadows: context.floatingShadows,
          ),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Row(
              children: [
                Icon(
                  quarantined ? Icons.shield_outlined : Icons.cloud_off_rounded,
                  size: 18,
                  color: colors.expense,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                    ),
                  ),
                ),
                if (!quarantined) ...[
                  const SizedBox(width: 6),
                  Pressable(
                    onTap: () =>
                        ref.read(appControllerProvider.notifier).retrySave(),
                    shape: Radii.pillShape,
                    pressedScale: 0.96,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 48),
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: colors.card.withValues(alpha: 0.72),
                        shape: Radii.pillShape,
                      ),
                      child: Text(
                        '重试',
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 宽屏侧栏：chrome 底 + 3×16 的选中指示条，展开/收窄不同宽度。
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
    final width = showLabels ? 220.0 : 76.0;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(right: BorderSide(color: colors.divider)),
      ),
      child: SafeArea(
        right: false,
        child: ListView(
          primary: false,
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                showLabels ? 20 : 0,
                20,
                showLabels ? 20 : 0,
                18,
              ),
              child: showLabels
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(3),
                          decoration: ShapeDecoration(
                            color: colors.isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.white,
                            shape: Radii.shape(13),
                            shadows: colors.isDark
                                ? null
                                : const [
                                    BoxShadow(
                                      color: Color(0x122563EB),
                                      blurRadius: 12,
                                      offset: Offset(0, 4),
                                    ),
                                  ],
                          ),
                          child: Image.asset(
                            'assets/brand/app_icon.png',
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '时页',
                                style: TextStyle(
                                  fontSize: 21,
                                  height: 1.08,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0,
                                  color: colors.text,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'TIMEPAGE',
                                style: TextStyle(
                                  fontSize: TypeScale.micro,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0,
                                  color: colors.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '记录时间，记下生活。',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: TypeScale.micro,
                                  height: 1.2,
                                  color: colors.text2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: colors.isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.white,
                          shape: Radii.shape(12),
                        ),
                        child: Image.asset(
                          'assets/brand/app_icon.png',
                          width: 34,
                          height: 34,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
            ),
            for (final tab in tabs)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Pressable(
                  onTap: () => onSelect(tab),
                  shape: Radii.shape(14),
                  child: Container(
                    height: 44,
                    padding: EdgeInsets.symmetric(
                      horizontal: showLabels ? 12 : 0,
                    ),
                    decoration: ShapeDecoration(
                      color: tab == active ? colors.block : Colors.transparent,
                      shape: Radii.shape(14),
                    ),
                    child: Row(
                      mainAxisAlignment: showLabels
                          ? MainAxisAlignment.start
                          : MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 3,
                          height: 16,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tab == active
                                  ? colors.primary
                                  : Colors.transparent,
                              shape: Radii.shape(2),
                            ),
                          ),
                        ),
                        SizedBox(width: showLabels ? 11 : 0),
                        Icon(
                          tab == active
                              ? _BottomNavBar._activeIcons[tab]
                              : _BottomNavBar._icons[tab],
                          size: 21,
                          color: tab == active ? colors.primary : colors.text2,
                        ),
                        if (showLabels) ...[
                          const SizedBox(width: 12),
                          Text(
                            _BottomNavBar.labelOf(context, tab),
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: tab == active
                                  ? colors.primary
                                  : colors.text,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: _QuickAddButton(
                  hoursOnly: !tabs.contains(AppTab.ledger),
                  onTap: onQuickAdd,
                ),
              ),
            ),
            if (showLabels)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Text(
                  '本机数据 · 无账号',
                  style: TextStyle(fontSize: 11, color: colors.text3),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
