import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dashboard_layout.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../data/records.dart';
import '../../state/app_controller.dart';
import '../../state/timer_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/entity_icon.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../charts/charts.dart';
import 'punch_in_track.dart';
import 'wage_panel.dart';

/// 首页概览：双态今日工作台 + 紧凑双月指标卡。
class WorkBentoHeader extends StatelessWidget {
  const WorkBentoHeader({
    super.key,
    required this.date,
    required this.record,
    required this.profiles,
    required this.income,
    required this.expense,
    required this.entryCount,
    required this.summary,
    required this.ledgerSummary,
    required this.cards,
    required this.todayEntries,
    required this.monthPay,
    required this.settlement,
    required this.workdays,
    required this.onOpenLedger,
    required this.onOpenToday,
    required this.onQuickAmount,
    required this.onOpenMonthDetail,
    required this.onOpenWage,
    this.onOpenWorkManager,
    this.deltaText,
    this.deltaColor,
    this.showToday = true,
  });

  final String date;
  final WorkDayRecord? record;
  final List<WorkProfile> profiles;
  final double income;
  final double expense;
  final int entryCount;
  final MonthSummary summary;
  final LedgerMonthSummary ledgerSummary;
  final List<String> cards;
  final List<LedgerEntry> todayEntries;
  final double monthPay;
  final SettlementSummary settlement;
  final int workdays;
  final VoidCallback? onOpenLedger;
  final VoidCallback onOpenToday;
  final void Function(double value, {bool replace}) onQuickAmount;
  final VoidCallback onOpenMonthDetail;
  final VoidCallback onOpenWage;
  final VoidCallback? onOpenWorkManager;
  final String? deltaText;
  final Color? deltaColor;
  final bool showToday;

  @override
  Widget build(BuildContext context) {
    final canPair = MediaQuery.sizeOf(context).width >= 336;
    final visibleIds = <String>[
      for (final id in cards)
        if ((!kHoursOnly ||
                (id != DashboardCardIds.ledgerBalance &&
                    id != DashboardCardIds.todayLedger)) &&
            (showToday || id != DashboardCardIds.todayLedger))
          id,
    ];
    final activeIds = visibleIds.isEmpty
        ? const [DashboardCardIds.monthQuantity, DashboardCardIds.monthSalary]
        : visibleIds;

    Widget buildMetricCard(String id) {
      return switch (id) {
        DashboardCardIds.monthSalary => _MonthSalaryCard(
          summary: summary,
          monthPay: monthPay,
          settlement: settlement,
          workdays: workdays,
          onTap: onOpenWage,
        ),
        DashboardCardIds.ledgerBalance => _MonthBalanceMiniCard(
          summary: ledgerSummary,
          onTap: onOpenLedger,
        ),
        DashboardCardIds.todayLedger => _TodayLedgerMiniCard(
          entryCount: entryCount,
          income: income,
          expense: expense,
          onTap: onOpenLedger,
        ),
        _ => _MonthHoursCard(
          summary: summary,
          workdays: workdays,
          deltaText: deltaText,
          deltaColor: deltaColor,
          onTap: onOpenMonthDetail,
        ),
      };
    }

    Widget buildFullWidthMetricStrip(String id) {
      if (id == DashboardCardIds.todayLedger) {
        return _TodayLedgerStrip(
          entryCount: entryCount,
          income: income,
          expense: expense,
          onTap: onOpenLedger,
        );
      }
      if (id == DashboardCardIds.ledgerBalance) {
        return _MonthBalanceStrip(summary: ledgerSummary, onTap: onOpenLedger);
      }
      return buildMetricCard(id);
    }

    final metricWidgets = <Widget>[];
    if (canPair) {
      for (var i = 0; i < activeIds.length; i += 2) {
        if (i > 0) {
          metricWidgets.add(const SizedBox(height: Gaps.cardGap));
        }
        if (i + 1 < activeIds.length) {
          metricWidgets.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: GlassCard(
                      padding: EdgeInsets.zero,
                      radius: Radii.card,
                      child: buildMetricCard(activeIds[i]),
                    ),
                  ),
                  const SizedBox(width: Gaps.cardGap),
                  Expanded(
                    child: GlassCard(
                      padding: EdgeInsets.zero,
                      radius: Radii.card,
                      child: buildMetricCard(activeIds[i + 1]),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else {
          metricWidgets.add(
            GlassCard(
              padding: EdgeInsets.zero,
              radius: Radii.lg,
              child: buildFullWidthMetricStrip(activeIds[i]),
            ),
          );
        }
      }
    } else {
      for (var i = 0; i < activeIds.length; i++) {
        if (i > 0) {
          metricWidgets.add(const SizedBox(height: Gaps.cardGap));
        }
        metricWidgets.add(
          GlassCard(
            padding: EdgeInsets.zero,
            radius: Radii.card,
            child: buildMetricCard(activeIds[i]),
          ),
        );
      }
    }

    // 首进错峰：今日工作台先落位，随后的指标卡依次浮入（最多两档）。
    // 只包区块级 widget，绝不进 SliverList / itemBuilder。
    var revealIndex = 0;
    final revealedMetrics = <Widget>[
      for (final item in metricWidgets)
        if (item is SizedBox)
          item
        else
          RevealOnMount(
            delay: revealIndex++ == 0 ? Timings.instant : Timings.micro,
            child: item,
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showToday) ...[
          RepaintBoundary(
            child: RevealOnMount(
              delay: Duration.zero,
              child: _TodayWorkspaceCard(
                date: date,
                record: record,
                profiles: profiles,
                entryCount: entryCount,
                income: income,
                expense: expense,
                onOpenLedger: onOpenLedger,
                onOpenToday: onOpenToday,
                onQuickAmount: onQuickAmount,
                onOpenWorkManager:
                    onOpenWorkManager ?? () => showWorkManager(context),
              ),
            ),
          ),
          const SizedBox(height: Gaps.cardGap),
        ],
        ...revealedMetrics,
      ],
    );
  }
}

class _TodayWorkspaceCard extends ConsumerStatefulWidget {
  const _TodayWorkspaceCard({
    required this.date,
    required this.record,
    required this.profiles,
    required this.entryCount,
    required this.income,
    required this.expense,
    required this.onOpenLedger,
    required this.onOpenToday,
    required this.onQuickAmount,
    required this.onOpenWorkManager,
  });

  final String date;
  final WorkDayRecord? record;
  final List<WorkProfile> profiles;
  final int entryCount;
  final double income;
  final double expense;
  final VoidCallback? onOpenLedger;
  final VoidCallback onOpenToday;
  final void Function(double value, {bool replace}) onQuickAmount;
  final VoidCallback onOpenWorkManager;

  @override
  ConsumerState<_TodayWorkspaceCard> createState() =>
      _TodayWorkspaceCardState();
}

class _TodayWorkspaceCardState extends ConsumerState<_TodayWorkspaceCard>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// 达成瞬间的香槟金扫光（进度环）。
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: Timings.sheet + Timings.fast,
  );

  /// 待机瓷白 ↔ 专注深曜双态平滑变身（~360–380ms）。
  late final AnimationController _focusMorph = AnimationController(
    vsync: this,
    duration: Timings.panel,
  );
  late final CurvedAnimation _focusCurved = CurvedAnimation(
    parent: _focusMorph,
    curve: Curves2.out,
  );

  /// 深夜 / 清晨微语：出现 4–5 秒后淡回常态。
  String? _whisper;
  Timer? _whisperTimer;
  Timer? _hapticTimer;
  bool _lastActive = false;
  bool _disableAnimations = false;
  bool _tickerEnabled = true;
  bool _appResumed = true;

  bool get _visible => _appResumed && _tickerEnabled;
  bool get _animate => _visible && !_disableAnimations;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final state = binding.lifecycleState;
    _appResumed = state == null || state == AppLifecycleState.resumed;
    _lastActive = ref.read(timerProvider) != null;
    _focusMorph.value = _lastActive ? 1.0 : 0.0;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    setState(() => _appResumed = resumed);
    _syncVisibility();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncVisibility();
  }

  void _syncVisibility() {
    if (!_visible) {
      _whisperTimer?.cancel();
      _whisper = null;
    }
    if (!_animate) {
      _hapticTimer?.cancel();
      _celebrate.reset();
      _focusMorph.value = _lastActive ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant _TodayWorkspaceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.record?.hours ?? 0.0;
    final after = widget.record?.hours ?? 0.0;
    final target = context.unit.quickSteps.last;
    if (widget.date == oldWidget.date && before < target && after >= target) {
      _celebrateNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _whisperTimer?.cancel();
    _hapticTimer?.cancel();
    _focusCurved.dispose();
    _focusMorph.dispose();
    _celebrate.dispose();
    super.dispose();
  }

  void _syncFocusMorph(bool active) {
    if (_lastActive == active) return;
    _lastActive = active;
    if (!_animate) {
      _focusMorph.value = active ? 1.0 : 0.0;
    } else if (active) {
      unawaited(_focusMorph.forward());
    } else {
      unawaited(_focusMorph.reverse());
    }
  }

  void _celebrateNow() {
    if (!_animate) return;
    HapticFeedback.lightImpact();
    _hapticTimer?.cancel();
    _hapticTimer = Timer(Timings.micro, () {
      if (mounted && _animate) HapticFeedback.lightImpact();
    });
    unawaited(_celebrate.forward(from: 0));
  }

  void _whisperFor({required bool ending}) {
    if (!_visible) return;
    final hour = DateTime.now().hour;
    final late = hour >= 23 || hour <= 4;
    final early = hour >= 5 && hour <= 7;
    if (!late && !early) return;
    final text = late
        ? (ending ? '夜深了，早点休息' : '夜深了，注意休息')
        : (ending ? '早安，今日已记录' : '早安');
    _whisperTimer?.cancel();
    setState(() => _whisper = text);
    _whisperTimer = Timer(Timings.sheet * 9, () {
      if (mounted) setState(() => _whisper = null);
    });
  }

  /// 主题页的配色风格决定 Hero 卡的氛围微光；单元测试未覆盖 settingsProvider 时退回 vivid。
  AppColorStyle _resolveColorStyle(WidgetRef ref) {
    try {
      return ref.watch(settingsProvider).colorStyle;
    } on Object {
      return AppColorStyle.vivid;
    }
  }

  void _startOrResume() {
    _whisperFor(ending: false);
    final current = ref.read(timerProvider);
    if (current != null) {
      ref.read(timerProvider.notifier).resume();
    } else {
      ref.read(timerProvider.notifier).start(date: widget.date);
    }
  }

  void _pause() {
    ref.read(timerProvider.notifier).pause();
  }

  Future<void> _discardTimer() async {
    final session = ref.read(timerProvider);
    if (session == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '放弃本次计时？',
      description: '这段时间不会写入任何记录。',
      confirmLabel: '放弃',
      danger: true,
    );
    if (confirmed != true || !mounted || ref.read(timerProvider) != session) {
      return;
    }
    ref.read(timerProvider.notifier).discard();
  }

  void _stop() {
    final timer = ref.read(timerProvider);
    if (timer == null) return;
    final date = timer.date;
    if (ref.read(archiveReadOnlyProvider)) {
      if (mounted) {
        AppToast.show(
          context,
          '存档当前为只读，计时未写入，请先恢复备份',
          tone: AppToastTone.warning,
        );
      }
      return;
    }
    final record = getRecordByDate(
      ref.read(appControllerProvider).records,
      date,
    );
    if (!kHoursOnly && record?.settled == true) {
      if (mounted) {
        AppToast.show(context, '该日已结算，请先撤销结算再结束计时', tone: AppToastTone.warning);
      }
      return;
    }
    final timerController = ref.read(timerProvider.notifier);
    final hours = timer.hours;
    if (hours <= 0) {
      timerController.discard();
      if (mounted) {
        AppToast.show(
          context,
          '计时时长四舍五入后为 0，未写入记录',
          tone: AppToastTone.info,
          icon: Icons.schedule_rounded,
        );
      }
      return;
    }
    final currentHours = record?.hours ?? 0;
    final remaining = (maxDailyHours - currentHours)
        .clamp(0.0, maxDailyHours)
        .toDouble();
    if (remaining <= 0) {
      if (mounted) {
        AppToast.show(
          context,
          '这一天已达到每日记录上限，请先调整原记录或放弃本次计时',
          tone: AppToastTone.warning,
        );
      }
      return;
    }
    final writtenHours = hours > remaining ? remaining : hours;
    final existingProfiles = ref.read(workProfilesProvider);
    final usesFixedPay = record != null && hasFixedPay(record);
    final sessionRate = usesFixedPay
        ? 0.0
        : (record != null
              ? effectiveRate(record, existingProfiles)
              : ((getWorkById(existingProfiles, timer.workId) ??
                            getWorkById(existingProfiles, defaultWorkId) ??
                            (existingProfiles.isEmpty
                                ? null
                                : existingProfiles.first))
                        ?.hourlyRate ??
                    0));
    final sessionPay = !kHoursOnly && sessionRate > 0
        ? roundMoney(writtenHours * sessionRate)
        : 0.0;
    final controller = ref.read(appControllerProvider.notifier);
    controller.saveDay(
      date,
      currentHours + writtenHours,
      record?.remark ?? '',
      workId: record?.workId ?? timer.workId,
      rate: record?.rate,
      fixedPay: record?.fixedPay,
    );
    controller.flushPendingPersist();
    timerController.discard();
    _whisperFor(ending: true);
    if (mounted) {
      final unitShort = context.unit.short;
      final unitName = context.unit.name;
      final isToday = date == widget.date;
      final dateText = isToday ? '今日' : formatDateLabel(date);
      final capped = writtenHours < hours;
      final summary = capped
          ? '已达$dateText记录上限，本次记入 ${formatHoursValue(writtenHours)}$unitShort'
          : _workReceiptCopy(
              hours: writtenHours,
              pay: sessionPay,
              unitName: unitName,
              dateText: dateText,
            );
      AppToast.showWorkReceipt(
        context,
        headline: '收工 ${formatHoursValue(writtenHours)}$unitShort',
        summary: summary,
        payText: sessionPay > 0
            ? '+${formatAmount(sessionPay, withSymbol: true)}'
            : null,
      );
    }
  }

  String _workReceiptCopy({
    required double hours,
    required double pay,
    required String unitName,
    required String dateText,
  }) {
    if (pay > 0) {
      return '本次预计入账 ${formatAmount(pay, withSymbol: true)}，已计入$dateText记录';
    }
    return '本次记入 ${formatHoursValue(hours)} $unitName，已写入$dateText记录';
  }

  String _contextualCompanion({
    required DateTime now,
    required DateTime parsedDate,
    required double loggedHours,
    required double dailyTarget,
    required int streak,
    required String unitShort,
    required String overLabel,
  }) {
    final hour = now.hour;
    if (hour >= 23 || hour <= 4) {
      return '夜深了，注意休息';
    }
    if (loggedHours > dailyTarget) {
      return '已满日标 · $overLabel +${formatHoursValue(loggedHours - dailyTarget)}$unitShort';
    }
    if (loggedHours >= dailyTarget) {
      return '已达日标 ${formatHoursValue(dailyTarget)}$unitShort';
    }
    if (loggedHours <= 0) {
      final isWeekend =
          parsedDate.weekday == DateTime.saturday ||
          parsedDate.weekday == DateTime.sunday;
      if (isWeekend) {
        return '周末休息';
      }
      if (streak >= 3) {
        return '已连续记录 $streak 天';
      }
      return '今日尚未记录';
    }
    final remaining = dailyTarget - loggedHours;
    if (streak >= 3) {
      return '连续第 $streak 天 · 距日标差 ${formatHoursValue(remaining)}$unitShort';
    }
    return '距日标还差 ${formatHoursValue(remaining)}$unitShort';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final colorStyle = _resolveColorStyle(ref);
    final quickSteps = context.unit.quickSteps;
    final current = widget.record;
    final pay = current == null ? 0.0 : recordPay(current, widget.profiles);
    final settled = !kHoursOnly && current?.settled == true;
    final activeProfile =
        getWorkById(widget.profiles, current?.workId) ??
        getWorkById(widget.profiles, defaultWorkId) ??
        (widget.profiles.isEmpty ? null : widget.profiles.first);
    final activeRate = current != null
        ? effectiveRate(current, widget.profiles)
        : (activeProfile?.hourlyRate ?? 0);

    final timer = ref.watch(timerProvider);
    final timerDate = timer?.date ?? widget.date;
    final timerRecord = ref.watch(
      appControllerProvider.select(
        (state) => getRecordByDate(state.records, timerDate),
      ),
    );
    final timerSettled = !kHoursOnly && (timerRecord?.settled ?? false);
    final liveTimerRate = (timerRecord != null && hasFixedPay(timerRecord))
        ? 0.0
        : (timerRecord != null
              ? effectiveRate(timerRecord, widget.profiles)
              : ((getWorkById(widget.profiles, timer?.workId) ?? activeProfile)
                        ?.hourlyRate ??
                    0));
    final readOnly = ref.watch(archiveReadOnlyProvider);
    final canQuickEdit = !settled && !readOnly;
    final streak = ref.watch(currentStreakProvider);
    final disable = !_animate;
    final running = timer?.running ?? false;
    final active = timer != null;
    final paused = active && !running;
    final crossDay = timer != null && timer.date != widget.date;
    final canFinish = timer != null && !readOnly && !timerSettled;
    final timerDisabled = timer == null && (readOnly || settled);

    _syncFocusMorph(active);

    final idleSurface = heroSurface(colors, colorStyle);
    final focusSurface = focusHeroSurface(colors, colorStyle, paused: paused);
    final consoleShape = Radii.shape(Radii.hero);

    final parsedDate = DateTime.tryParse(widget.date) ?? DateTime.now();
    final dateLabel = '今天 · 周${weekdayName(parsedDate.weekday % 7)}';
    final loggedHours = current?.hours ?? 0.0;
    final dailyTarget = quickSteps.last;
    final overLabel = context.unit.id == 'hours' ? '加班' : '超额';
    final overTarget = loggedHours > dailyTarget;
    final progressPct = dailyTarget <= 0
        ? 0
        : ((loggedHours / dailyTarget) * 100).round().clamp(0, 999);
    final dailyProgress = dailyTarget <= 0
        ? 0.0
        : (loggedHours / dailyTarget).clamp(0.0, 1.0);

    final statusText = active
        ? (running ? '计时中' : '已暂停')
        : settled
        ? '已结算'
        : current == null
        ? '待记录'
        : current.hours > 0
        ? '已记录'
        : '休息';

    return AnimatedBuilder(
      animation: _focusCurved,
      builder: (context, _) {
        final morphT = _focusCurved.value.clamp(0.0, 1.0);
        final hero = HeroSurface.lerp(idleSurface, focusSurface, morphT);
        final inFocusLook = morphT >= 0.5;

        final statusColor = inFocusLook
            ? (paused ? const Color(0xFFF5C97B) : const Color(0xFF7BE3AC))
            : active
            ? (running ? colors.primary : colors.warning)
            : settled
            ? colors.income
            : current == null
            ? colors.text3
            : colors.income;
        final statusBg = inFocusLook
            ? statusColor.withValues(alpha: 0.16)
            : active
            ? (running ? colors.primaryContainer : colors.warningSoft)
            : settled
            ? colors.incomeSoft
            : current != null && current.hours > 0
            ? colors.incomeSoft
            : colors.block;
        final ringColor = overTarget ? colors.warning : hero.accent;

        final idleSubtitle =
            _whisper ??
            _contextualCompanion(
              now: DateTime.now(),
              parsedDate: parsedDate,
              loggedHours: loggedHours,
              dailyTarget: dailyTarget,
              streak: streak,
              unitShort: context.unit.short,
              overLabel: overLabel,
            );

        final bigNumberStyle = TextStyle(
          color: hero.foreground,
          fontSize: 40,
          height: 1.0,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          fontFeatures: tabularFigures,
        );

        return Container(
          key: const ValueKey('today-bento-card'),
          decoration: ShapeDecoration(
            shape: consoleShape.copyWith(
              side: BorderSide(color: hero.stroke, width: 0.75),
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: hero.gradient,
            ),
            shadows: [
              BoxShadow(
                color: hero.shadow,
                blurRadius: inFocusLook ? 26 : 20,
                offset: Offset(0, inFocusLook ? 12 : 8),
              ),
              if (!colors.isDark && !inFocusLook)
                const BoxShadow(
                  color: Color(0x0A0F172A),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
            ],
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: consoleShape),
            child: Stack(
              children: [
                // 右上角动态主题色柔和氛围微光。
                Positioned(
                  top: -72,
                  right: -42,
                  child: IgnorePointer(
                    child: Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            hero.glow.withValues(alpha: hero.glowAlpha),
                            hero.glow.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // 专注态边缘微光呼吸层（独立 RepaintBoundary 隔离）。
                Positioned.fill(
                  child: FocusEdgeGlow(
                    active: active,
                    running: running,
                    color: focusSurface.accent,
                    shape: consoleShape,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 顶部元信息行：待机态保持克制留白（无多余蓝描边胶囊堆叠）；专注态将今日已记退居右上角。
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 3,
                              children: [
                                if (!active)
                                  Text(
                                    dateLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: hero.foreground,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                if (active ||
                                    settled ||
                                    (current != null && current.hours > 0))
                                  Semantics(
                                    liveRegion: active,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: AnimatedContainer(
                                        duration: motionDuration(
                                          Timings.fast,
                                          disableAnimations: disable,
                                        ),
                                        curve: Curves2.soft,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: ShapeDecoration(
                                          color: statusBg,
                                          shape: Radii.pillShape,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            LiveStatusDot(
                                              color: statusColor,
                                              pulsing: active && running,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              statusText,
                                              style: TextStyle(
                                                color: statusColor,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    '· $statusText',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: hero.foreground3,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                if (crossDay)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: ShapeDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.12,
                                      ),
                                      shape: Radii.pillShape,
                                    ),
                                    child: Text(
                                      '跨日',
                                      style: TextStyle(
                                        color: hero.foreground,
                                        fontSize: TypeScale.micro,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (active) ...[
                            // 专注态右上角紧凑徽章：显示今日已记总工时。
                            Flexible(
                              child: Pressable(
                                onTap: widget.onOpenToday,
                                shape: Radii.pillShape,
                                pressedScale: 0.94,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    shape: Radii.pillShape.copyWith(
                                      side: BorderSide(
                                        color: Colors.white.withValues(
                                          alpha: 0.14,
                                        ),
                                        width: 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    loggedHours > 0
                                        ? '今日已记 ${formatHoursValue(loggedHours)}${context.unit.short}'
                                        : '今日待记',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: hero.foreground2,
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ] else if (!kHoursOnly && activeProfile != null) ...[
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 146,
                                ),
                                child: Pressable(
                                  onTap: widget.onOpenWorkManager,
                                  shape: Radii.pillShape,
                                  pressedScale: 0.94,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: ShapeDecoration(
                                      color: activeRate <= 0
                                          ? colors.primaryContainer
                                          : hero.well,
                                      shape: Radii.pillShape,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            activeRate <= 0
                                                ? '设置${context.unit.rateName}'
                                                : '${activeProfile.name} · ¥${formatRate(activeRate)}/${context.unit.rateShort}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: activeRate <= 0
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: activeRate <= 0
                                                  ? colors.primary
                                                  : hero.foreground2,
                                              fontFeatures: tabularFigures,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 13,
                                          color: activeRate <= 0
                                              ? colors.primary.withValues(
                                                  alpha: 0.78,
                                                )
                                              : hero.foreground3,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ] else ...[
                            Flexible(
                              child: Text(
                                overTarget
                                    ? '$overLabel +${formatHoursValue(loggedHours - dailyTarget)}${context.unit.short}'
                                    : '日标 ${formatHoursValue(dailyTarget)}${context.unit.short}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: overTarget
                                      ? colors.warning
                                      : hero.foreground3,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 6),
                          // 右上角轻巧线性编辑图标按钮。
                          Tooltip(
                            message: '编辑今日记录',
                            child: Semantics(
                              button: true,
                              label: '编辑',
                              onTap: widget.onOpenToday,
                              excludeSemantics: true,
                              child: Pressable(
                                onTap: widget.onOpenToday,
                                shape: const CircleBorder(),
                                pressedScale: 0.90,
                                child: SizedBox.square(
                                  dimension: 44,
                                  child: Center(
                                    child: Container(
                                      width: 32,
                                      height: 32,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: inFocusLook
                                            ? Colors.white.withValues(
                                                alpha: 0.10,
                                              )
                                            : hero.well,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                        color: hero.foreground2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // 核心主角区：待机 = 今日工时 + 语境陪伴 + 12刻度环；专注 = 居中超大实时计时器 + 实时收益。
                      // 严格接力交叉切换：旧内容在前 40% 完全退净，新内容在后 44% 轻弹浮入，杜绝双文字叠影。
                      AnimatedSwitcher(
                        duration: motionDuration(
                          Timings.slow,
                          disableAnimations: disable,
                        ),
                        switchInCurve: Curves2.linear,
                        switchOutCurve: Curves2.linear,
                        transitionBuilder: (child, animation) {
                          final isCurrent = active
                              ? child.key ==
                                    const ValueKey('today-readout-timer')
                              : child.key ==
                                    const ValueKey('today-readout-hours');
                          if (!isCurrent) {
                            if (disable) return const SizedBox.shrink();
                            // 退场子组件：animation 1.0 → 0.0，在 1.0 → 0.62 区间快速收净。
                            final outFade = animation.drive(
                              CurveTween(
                                curve: const Interval(
                                  0.62,
                                  1.0,
                                  curve: Curves2.out,
                                ),
                              ),
                            );
                            return ExcludeSemantics(
                              child: IgnorePointer(
                                child: FadeTransition(
                                  opacity: outFade,
                                  child: child,
                                ),
                              ),
                            );
                          }
                          final inFade = animation.drive(
                            CurveTween(
                              curve: const Interval(
                                0.52,
                                1.0,
                                curve: Curves2.out,
                              ),
                            ),
                          );
                          final inScale = Tween<double>(begin: 0.965, end: 1.0)
                              .animate(
                                animation.drive(
                                  CurveTween(
                                    curve: Interval(
                                      0.52,
                                      1.0,
                                      curve: LiquidSprings.snappyCurve,
                                    ),
                                  ),
                                ),
                              );
                          // 切换减少动效或切回页签时保持子树身份，保留收益显隐状态。
                          const settled = AlwaysStoppedAnimation<double>(1);
                          return FadeTransition(
                            opacity: disable ? settled : inFade,
                            child: ScaleTransition(
                              scale: disable ? settled : inScale,
                              child: child,
                            ),
                          );
                        },
                        child: active
                            ? Padding(
                                key: const ValueKey('today-readout-timer'),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: FocusTimerHeroReadout(
                                  timer: timer,
                                  activeRate: liveTimerRate,
                                  crossDay: crossDay,
                                  hero: hero,
                                  whisper: _whisper,
                                ),
                              )
                            : Row(
                                key: const ValueKey('today-readout-hours'),
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Pressable(
                                      onTap: widget.onOpenToday,
                                      shape: Radii.shape(12),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 2,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .baseline,
                                                  textBaseline:
                                                      TextBaseline.alphabetic,
                                                  children: [
                                                    Flexible(
                                                      child: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        alignment: Alignment
                                                            .centerLeft,
                                                        child: current == null
                                                            ? Text(
                                                                '0',
                                                                style:
                                                                    bigNumberStyle,
                                                              )
                                                            : AnimatedNumericText(
                                                                value: current
                                                                    .hours,
                                                                formatter: (v) =>
                                                                    formatHoursValue(
                                                                      v.toDouble(),
                                                                    ),
                                                                style:
                                                                    bigNumberStyle,
                                                              ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      context.unit.name,
                                                      style: TextStyle(
                                                        color: hero.foreground2,
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                if (!kHoursOnly && pay > 0)
                                                  FittedBox(
                                                    fit: BoxFit.scaleDown,
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 7,
                                                            vertical: 2,
                                                          ),
                                                      decoration:
                                                          ShapeDecoration(
                                                            color: colors
                                                                .incomeSoft,
                                                            shape:
                                                                Radii.pillShape,
                                                          ),
                                                      child: AnimatedNumericText(
                                                        value: pay,
                                                        formatter: (v) =>
                                                            formatAmount(
                                                              v.toDouble(),
                                                              withSymbol: true,
                                                            ),
                                                        style: TextStyle(
                                                          color: colors.income,
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontFeatures:
                                                              tabularFigures,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              idleSubtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: overTarget
                                                    ? colors.warning
                                                    : hero.foreground3,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  PrecisionProgressRing(
                                    progress: dailyProgress,
                                    color: ringColor,
                                    trackColor: hero.foreground3.withValues(
                                      alpha: colors.isDark ? 0.22 : 0.16,
                                    ),
                                    label: overTarget
                                        ? overLabel
                                        : '$progressPct%',
                                    labelColor: hero.foreground,
                                    celebrate: _celebrate,
                                  ),
                                ],
                              ),
                      ),
                      // 低干扰快捷工时辅助微条：进入专注态时平滑收拢。
                      MotionSize(
                        duration: motionDuration(
                          Timings.slow,
                          disableAnimations: disable,
                        ),
                        curve: LiquidSprings.smoothCurve,
                        alignment: Alignment.topCenter,
                        child: active
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      Text(
                                        '快记',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: hero.foreground3.withValues(
                                            alpha: 0.82,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      for (
                                        var i = 0;
                                        i < quickSteps.length;
                                        i++
                                      ) ...[
                                        if (i > 0) const SizedBox(width: 6),
                                        _QuickStepChip(
                                          label:
                                              '${i == quickSteps.length - 1 ? '设' : '+'}'
                                              '${formatHoursValue(quickSteps[i])}'
                                              '${context.unit.short}',
                                          enabled: canQuickEdit,
                                          setter: i == quickSteps.length - 1,
                                          background: hero.well,
                                          foreground: hero.foreground2,
                                          foregroundMuted: hero.foreground3,
                                          border: Colors.transparent,
                                          onTap: () {
                                            HapticFeedback.lightImpact();
                                            widget.onQuickAmount(
                                              quickSteps[i],
                                              replace:
                                                  i == quickSteps.length - 1,
                                            );
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 10),
                      // 招牌物理打卡滑轨（待机轻点/右滑开工，专注形变为双控条）。
                      PunchInTrack(
                        active: active,
                        running: running,
                        disabled: timerDisabled,
                        idleSemanticsLabel: timerDisabled
                            ? (readOnly ? '只读' : '已锁定')
                            : '开始计时',
                        disabledLabel: readOnly ? '只读模式' : '今日已结算锁定',
                        timer: timer,
                        hero: hero,
                        onStart: timerDisabled ? null : _startOrResume,
                        onTogglePause: running ? _pause : _startOrResume,
                        onFinish: canFinish ? _stop : _discardTimer,
                        finishLabel: canFinish ? '完成' : '放弃',
                        finishPositive: canFinish,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuickStepChip extends StatelessWidget {
  const _QuickStepChip({
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.background,
    required this.foreground,
    required this.foregroundMuted,
    required this.border,
    this.setter = false,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final Color background;
  final Color foreground;
  final Color foregroundMuted;
  final Color border;
  final bool setter;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedOpacity(
      duration: motionDuration(Timings.instant, disableAnimations: disable),
      curve: Curves2.soft,
      opacity: enabled ? 1 : 0.42,
      child: Pressable(
        onTap: enabled ? onTap : null,
        haptic: false,
        shape: Radii.pillShape,
        pressedScale: 0.95,
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: background.withValues(alpha: setter ? 0.68 : 0.92),
            shape: border == Colors.transparent
                ? Radii.pillShape
                : Radii.pillShape.copyWith(
                    side: BorderSide(color: border, width: 0.6),
                  ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: setter ? foregroundMuted : foreground,
              fontSize: 12,
              fontWeight: setter ? FontWeight.w500 : FontWeight.w600,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
      ),
    );
  }
}

/// 轨道 A：系统骨架图标——单色线性 + 中性底托，不带彩色底块。
class _BentoMicroBadge extends StatelessWidget {
  const _BentoMicroBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      LineIconBadge(icon: icon, size: 24, iconSize: 14);
}

class _MonthHoursCard extends StatelessWidget {
  const _MonthHoursCard({
    required this.summary,
    required this.workdays,
    required this.onTap,
    this.deltaText,
    this.deltaColor,
  });

  final MonthSummary summary;
  final int workdays;
  final VoidCallback onTap;
  final String? deltaText;
  final Color? deltaColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final progress = workdays <= 0
        ? 0.0
        : (summary.workDays / workdays).clamp(0.0, 1.0);
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.975,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BentoMicroBadge(icon: Icons.schedule_outlined),
                const SizedBox(width: 6),
                Text(
                  '本月${context.unit.quantity}',
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: colors.text3,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: AnimatedNumericText(
                      value: summary.totalHours,
                      formatter: (value) => formatHoursValue(value.toDouble()),
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 22,
                        height: 1.05,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Text(
                  context.unit.short,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: colors.text3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ProgressBar(ratio: progress, color: colors.primary, height: 3),
            const SizedBox(height: 4),
            Text(
              '${summary.workDays}天 · 日均 ${formatHoursValue(summary.averageHours)}${context.unit.short}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text3,
                fontSize: 11,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthSalaryCard extends StatelessWidget {
  const _MonthSalaryCard({
    required this.summary,
    required this.monthPay,
    required this.settlement,
    required this.workdays,
    required this.onTap,
  });

  final MonthSummary summary;
  final double monthPay;
  final SettlementSummary settlement;
  final int workdays;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final allSettled =
        !kHoursOnly && settlement.total > 0 && settlement.pending <= 0;
    final ratio = kHoursOnly
        ? (workdays <= 0 ? 0.0 : (summary.workDays / workdays).clamp(0.0, 1.0))
        : (settlement.total <= 0
              ? 0.0
              : (settlement.settled / settlement.total).clamp(0.0, 1.0));
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.975,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BentoMicroBadge(
                  icon: kHoursOnly
                      ? Icons.event_available_outlined
                      : Icons.account_balance_wallet_outlined,
                ),
                const SizedBox(width: 6),
                Text(
                  kHoursOnly ? '本月出勤' : '本月工资',
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: colors.text3,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (!kHoursOnly) ...[
                  Text(
                    '¥',
                    style: TextStyle(
                      color: colors.text2,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 1.5),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: kHoursOnly
                        ? AnimatedNumericText(
                            value: summary.workDays,
                            formatter: (value) => '${value.toInt()}',
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 22,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              fontFeatures: tabularFigures,
                            ),
                          )
                        : AnimatedNumericText(
                            value: monthPay,
                            formatter: (value) => formatAmount(
                              value.toDouble(),
                              withSymbol: false,
                            ),
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 22,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                  ),
                ),
                if (kHoursOnly) ...[
                  const SizedBox(width: 3),
                  Text(
                    '天',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.text3,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            ProgressBar(ratio: ratio, color: colors.income, height: 3),
            const SizedBox(height: 4),
            Text(
              kHoursOnly
                  ? '出勤率 ${workdays <= 0 ? 0 : ((summary.workDays / workdays) * 100).round().clamp(0, 100)}% · 应出勤 $workdays 天'
                  : allSettled
                  ? '已全部结算入账'
                  : '待结算 ${formatAmount(settlement.pending, withSymbol: true)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: allSettled ? colors.income : colors.text3,
                fontSize: 11,
                fontWeight: allSettled ? FontWeight.w600 : FontWeight.w400,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthBalanceMiniCard extends StatelessWidget {
  const _MonthBalanceMiniCard({required this.summary, required this.onTap});

  final LedgerMonthSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final net = summary.balance;
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.975,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BentoMicroBadge(icon: Icons.savings_outlined),
                const SizedBox(width: 7),
                Text(
                  '本月结余',
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: colors.text3,
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatAmount(net, withSymbol: true),
                style: TextStyle(
                  color: net < 0 ? colors.expense : colors.text,
                  fontSize: 23,
                  height: 1.05,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '收 ${formatAmount(summary.income, withSymbol: true)} · 支 ${formatAmount(summary.expense, withSymbol: true)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text3,
                fontSize: 11,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayLedgerMiniCard extends StatelessWidget {
  const _TodayLedgerMiniCard({
    required this.entryCount,
    required this.income,
    required this.expense,
    required this.onTap,
  });

  final int entryCount;
  final double income;
  final double expense;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.975,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BentoMicroBadge(icon: Icons.receipt_long_outlined),
                const SizedBox(width: 7),
                Text(
                  '今日账目',
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: colors.text3,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              entryCount == 0 ? '暂无收支' : '$entryCount 笔',
              style: TextStyle(
                color: entryCount == 0 ? colors.text3 : colors.text,
                fontSize: 21,
                height: 1.05,
                fontWeight: FontWeight.w700,
                fontFeatures: tabularFigures,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              entryCount == 0
                  ? '轻点快捷记一笔'
                  : '收 ${formatAmount(income, withSymbol: true)} · 支 ${formatAmount(expense, withSymbol: true)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text3,
                fontSize: 11,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单独占整行时的紧凑今日账目条：不挤压下方日历首屏。
class _TodayLedgerStrip extends StatelessWidget {
  const _TodayLedgerStrip({
    required this.entryCount,
    required this.income,
    required this.expense,
    required this.onTap,
  });

  final int entryCount;
  final double income;
  final double expense;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final detail = entryCount == 0
        ? '暂无收支 · 轻点记一笔'
        : '$entryCount 笔 · 收 ${formatAmount(income, withSymbol: true)} · 支 ${formatAmount(expense, withSymbol: true)}';
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.985,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const LineIconBadge(
              icon: Icons.receipt_long_rounded,
              size: 28,
              iconSize: 15,
            ),
            const SizedBox(width: 9),
            Text(
              '今日账目',
              style: TextStyle(
                color: colors.text,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: entryCount == 0 ? colors.text3 : colors.text2,
                  fontSize: 12.5,
                  fontWeight: entryCount == 0
                      ? FontWeight.w400
                      : FontWeight.w600,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 16, color: colors.text3),
          ],
        ),
      ),
    );
  }
}

/// 单独占整行时的紧凑本月结余条。
class _MonthBalanceStrip extends StatelessWidget {
  const _MonthBalanceStrip({required this.summary, required this.onTap});

  final LedgerMonthSummary summary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final net = summary.balance;
    return Pressable(
      onTap: onTap,
      shape: const RoundedRectangleBorder(),
      pressedScale: 0.985,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            LineIconBadge(
              icon: Icons.account_balance_wallet_rounded,
              size: 28,
              iconSize: 15,
            ),
            const SizedBox(width: 8),
            Text(
              '本月结余',
              style: TextStyle(
                color: colors.text,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${formatAmount(net, withSymbol: true)} · 收 ${formatAmount(summary.income, withSymbol: true)} / 支 ${formatAmount(summary.expense, withSymbol: true)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: net < 0 ? colors.expense : colors.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 16, color: colors.text3),
          ],
        ),
      ),
    );
  }
}
