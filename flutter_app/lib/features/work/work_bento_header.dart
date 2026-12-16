import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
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
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../charts/charts.dart';
import 'punch_in_track.dart';
import 'wage_panel.dart';

/// 首页今日工作台与可自定义月度概览。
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
    required this.monthPay,
    required this.settlement,
    required this.workdays,
    required this.onOpenLedger,
    required this.onOpenToday,
    required this.onQuickAmount,
    required this.onOpenMonthDetail,
    required this.onOpenWage,
    this.onOpenWorkManager,
    this.showToday = true,
    this.calendar,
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
  final double monthPay;
  final SettlementSummary settlement;
  final int workdays;
  final VoidCallback? onOpenLedger;
  final VoidCallback onOpenToday;
  final void Function(double value, {bool replace}) onQuickAmount;
  final VoidCallback onOpenMonthDetail;
  final VoidCallback onOpenWage;
  final VoidCallback? onOpenWorkManager;
  final bool showToday;
  final Widget? calendar;

  @override
  Widget build(BuildContext context) {
    final visibleIds = <String>[
      for (final id in cards)
        if ((!kHoursOnly ||
                (id != DashboardCardIds.ledgerBalance &&
                    id != DashboardCardIds.todayLedger)) &&
            (showToday || id != DashboardCardIds.todayLedger))
          id,
    ];
    final activeIds = visibleIds.isEmpty
        ? DashboardCardIds.defaults
        : visibleIds;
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
                onOpenToday: onOpenToday,
                onQuickAmount: onQuickAmount,
                onOpenWorkManager:
                    onOpenWorkManager ?? () => showWorkManager(context),
              ),
            ),
          ),
          const SizedBox(height: Gaps.cardGap),
        ],
        if (calendar != null) ...[
          calendar!,
          const SizedBox(height: Gaps.xl),
          const SectionHeading(title: '本月概览'),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final columns = constraints.maxWidth >= 304 * scale ? 2 : 1;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < activeIds.length; i += columns) ...[
                  if (i > 0) const SizedBox(height: Gaps.cardGap),
                  GlassCard(
                    padding: EdgeInsets.zero,
                    child: columns == 2 && i + 1 < activeIds.length
                        ? IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _metric(context, activeIds[i])),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: Gaps.lg,
                                  ),
                                  child: VerticalDivider(
                                    width: 1,
                                    thickness: 0.5,
                                    color: context.colors.divider,
                                  ),
                                ),
                                Expanded(
                                  child: _metric(context, activeIds[i + 1]),
                                ),
                              ],
                            ),
                          )
                        : _metric(context, activeIds[i]),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _metric(BuildContext context, String id) {
    final colors = context.colors;
    final unit = context.unit;
    final attendance = workdays <= 0
        ? 0.0
        : (summary.workDays / workdays).clamp(0.0, 1.0);

    switch (id) {
      case DashboardCardIds.monthSalary:
        if (kHoursOnly) {
          return _MonthMetricTile(
            title: '本月出勤',
            value: '${summary.workDays}',
            unit: '天',
            caption: '出勤率 ${(attendance * 100).round()}% · 应出勤 $workdays 天',
            progress: attendance,
            progressColor: colors.primary,
            onTap: onOpenWage,
          );
        }
        final hasPay = settlement.total > 0;
        return _MonthMetricTile(
          title: '本月工资',
          value: formatAmount(monthPay, withSymbol: true),
          caption: !hasPay
              ? '暂无应结算工资'
              : settlement.pending <= 0
              ? '已全部结算入账'
              : '待结算 ${formatAmount(settlement.pending, withSymbol: true)}',
          progress: hasPay
              ? (settlement.settled / settlement.total).clamp(0.0, 1.0)
              : 0.0,
          progressColor: colors.income,
          onTap: onOpenWage,
        );
      case DashboardCardIds.ledgerBalance:
        return _MonthMetricTile(
          title: '本月结余',
          value: formatAmount(ledgerSummary.balance, withSymbol: true),
          valueColor: ledgerSummary.balance < 0 ? colors.expense : null,
          caption:
              '收 ${formatAmount(ledgerSummary.income, withSymbol: true)}'
              ' · 支 ${formatAmount(ledgerSummary.expense, withSymbol: true)}',
          onTap: onOpenLedger,
        );
      case DashboardCardIds.todayLedger:
        return _MonthMetricTile(
          title: '今日账目',
          value: '$entryCount',
          unit: '笔',
          caption: entryCount == 0
              ? '暂无收支'
              : '收 ${formatAmount(income, withSymbol: true)}'
                    ' · 支 ${formatAmount(expense, withSymbol: true)}',
          onTap: onOpenLedger,
        );
      default:
        return _MonthMetricTile(
          title: '本月${unit.quantity}',
          value: formatHoursValue(summary.totalHours),
          unit: unit.short,
          caption:
              '出勤 ${summary.workDays} 天 · 日均 '
              '${formatHoursValue(summary.averageHours)}${unit.short}',
          progress: kHoursOnly ? null : attendance,
          progressColor: colors.primary,
          onTap: onOpenMonthDetail,
        );
    }
  }
}

class _TodayWorkspaceCard extends ConsumerStatefulWidget {
  const _TodayWorkspaceCard({
    required this.date,
    required this.record,
    required this.profiles,
    required this.onOpenToday,
    required this.onQuickAmount,
    required this.onOpenWorkManager,
  });

  final String date;
  final WorkDayRecord? record;
  final List<WorkProfile> profiles;
  final VoidCallback onOpenToday;
  final void Function(double value, {bool replace}) onQuickAmount;
  final VoidCallback onOpenWorkManager;

  @override
  ConsumerState<_TodayWorkspaceCard> createState() =>
      _TodayWorkspaceCardState();
}

class _TodayWorkspaceCardState extends ConsumerState<_TodayWorkspaceCard>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// 达成瞬间的香槟金扫光。
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: Timings.sheet + Timings.fast,
  );

  /// 让卡片材质和计时胶囊沿同一条弹簧曲线切换。
  late final AnimationController _focusMorph = AnimationController.unbounded(
    vsync: this,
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
    _focusMorph.dispose();
    _celebrate.dispose();
    super.dispose();
  }

  void _syncFocusMorph(bool active) {
    if (_lastActive == active) return;
    _lastActive = active;
    final target = active ? 1.0 : 0.0;
    if (!_animate) {
      _focusMorph.value = target;
    } else {
      unawaited(
        _focusMorph.animateWith(
          SpringSimulation(
            LiquidSprings.chronograph,
            _focusMorph.value,
            target,
            _focusMorph.velocity,
            snapToEnd: true,
          ),
        ),
      );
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
    final highContrast = MediaQuery.highContrastOf(context);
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
    final note =
        _whisper ??
        (current?.hours == 0
            ? '已记录为休息日'
            : (streak >= 3 ? '连续记录 $streak 天' : null));

    final statusText = active
        ? (running ? '计时中' : '已暂停')
        : settled
        ? '已结算'
        : null;
    final rateLabel = activeRate <= 0 || activeProfile == null
        ? '设置${context.unit.rateName}'
        : '${activeProfile.name} · ¥${formatRate(activeRate)}/${context.unit.rateShort}';

    return AnimatedBuilder(
      animation: _focusMorph,
      builder: (context, _) {
        final morphT = _focusMorph.value.clamp(0.0, 1.0);
        final hero = HeroSurface.lerp(idleSurface, focusSurface, morphT);
        final inFocusLook = morphT >= 0.5;

        final statusColor = inFocusLook
            ? (paused ? const Color(0xFFF5C97B) : const Color(0xFF7BE3AC))
            : active
            ? (running ? colors.primary : colors.warning)
            : colors.income;
        final face = Container(
          key: const ValueKey('today-bento-card'),
          decoration: ShapeDecoration(
            shape: highContrast
                ? consoleShape.copyWith(
                    side: BorderSide(color: hero.foreground2, width: 1.2),
                  )
                : consoleShape,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: hero.gradient,
            ),
            shadows: [
              BoxShadow(
                color: hero.shadow,
                blurRadius: inFocusLook ? 16 : 12,
                offset: Offset(0, inFocusLook ? 6 : 3),
              ),
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: colors.isDark || inFocusLook ? 0.12 : 0.045,
                ),
                blurRadius: 2,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: consoleShape),
            child: Stack(
              children: [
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
                  padding: const EdgeInsets.fromLTRB(
                    Gaps.lg,
                    6,
                    Gaps.lg,
                    Gaps.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: Gaps.xs,
                              runSpacing: Gaps.xs,
                              children: [
                                if (!active)
                                  Text(
                                    dateLabel,
                                    style: TextStyle(
                                      color: hero.foreground,
                                      fontSize: TypeScale.title,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                if (statusText != null)
                                  Semantics(
                                    liveRegion: active,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        LiveStatusDot(
                                          color: statusColor,
                                          pulsing: running,
                                        ),
                                        const SizedBox(width: Gaps.xs),
                                        Text(
                                          statusText,
                                          style: TextStyle(
                                            color: statusColor,
                                            fontSize: TypeScale.micro,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (crossDay)
                                  Text(
                                    '跨日',
                                    style: TextStyle(
                                      color: hero.foreground2,
                                      fontSize: TypeScale.micro,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: Gaps.xs),
                          if (active)
                            Expanded(
                              child: Text(
                                loggedHours > 0
                                    ? '今日已记 ${formatHoursValue(loggedHours)}${context.unit.short}'
                                    : '今日待记',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: hero.foreground2,
                                  fontSize: TypeScale.caption,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            )
                          else if (!kHoursOnly && activeProfile != null)
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Tooltip(
                                  message: rateLabel,
                                  child: Pressable(
                                    onTap: widget.onOpenWorkManager,
                                    shape: Radii.pillShape,
                                    pressedScale: 0.96,
                                    child: SizedBox(
                                      height: 44,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              rateLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: TypeScale.caption,
                                                fontWeight: FontWeight.w500,
                                                color: activeRate <= 0
                                                    ? colors.onPrimaryContainer
                                                    : hero.foreground2,
                                                fontFeatures: tabularFigures,
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 15,
                                            color: hero.foreground3,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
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
                                pressedScale: 0.94,
                                child: SizedBox.square(
                                  dimension: 44,
                                  child: Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                    color: hero.foreground2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Gaps.xs),
                      // 待机显示今日工时和目标；专注态切换到实时计时与收益。
                      // 严格接力交叉切换：旧内容在前 40% 完全退净，新内容在后 44% 轻弹浮入，杜绝双文字叠影。
                      AnimatedSwitcher(
                        duration: motionDuration(
                          Timings.slow,
                          disableAnimations: disable,
                        ),
                        switchInCurve: Curves2.linear,
                        switchOutCurve: Curves2.linear,
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                              alignment: Alignment.topCenter,
                              children: [...previousChildren, ?currentChild],
                            ),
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
                            : _TodayWorkReadout(
                                key: const ValueKey('today-readout-hours'),
                                recorded: loggedHours,
                                target: quickSteps.last,
                                pay: pay,
                                settled: settled,
                                hero: hero,
                                note: note,
                                celebrate: disable ? null : _celebrate,
                                onEdit: widget.onOpenToday,
                              ),
                      ),
                      const SizedBox(height: Gaps.md),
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
                                padding: const EdgeInsets.only(top: Gaps.sm),
                                child: Column(
                                  children: [
                                    Divider(
                                      height: 1,
                                      thickness: 0.6,
                                      color: hero.foreground.withValues(
                                        alpha: 0.11,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        for (
                                          var i = 0;
                                          i < quickSteps.length;
                                          i++
                                        )
                                          Expanded(
                                            child: _QuickStepChip(
                                              label:
                                                  '${i == quickSteps.length - 1 ? '设' : '+'}'
                                                  '${formatHoursValue(quickSteps[i])}'
                                                  '${context.unit.short}',
                                              enabled: canQuickEdit,
                                              setter:
                                                  i == quickSteps.length - 1,
                                              foreground: hero.foreground,
                                              foregroundMuted: hero.foreground2,
                                              onTap: () {
                                                HapticFeedback.lightImpact();
                                                widget.onQuickAmount(
                                                  quickSteps[i],
                                                  replace:
                                                      i ==
                                                      quickSteps.length - 1,
                                                );
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        return CustomPaint(
          foregroundPainter: highContrast
              ? null
              : CardEdgePainter(
                  shape: consoleShape,
                  light: Color.alphaBlend(
                    Colors.white.withValues(
                      alpha: colors.isDark || inFocusLook ? 0.07 : 0.42,
                    ),
                    hero.stroke,
                  ),
                  shade: hero.stroke,
                ),
          child: face,
        );
      },
    );
  }
}

class _TodayWorkReadout extends StatelessWidget {
  const _TodayWorkReadout({
    super.key,
    required this.recorded,
    required this.target,
    required this.pay,
    required this.settled,
    required this.hero,
    required this.note,
    required this.celebrate,
    required this.onEdit,
  });

  final double recorded;
  final double target;
  final double pay;
  final bool settled;
  final HeroSurface hero;
  final String? note;
  final Animation<double>? celebrate;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final unit = context.unit;
    final ratio = target > 0 ? (recorded / target).clamp(0.0, 1.0) : 0.0;
    final complete = ratio >= 1;
    final targetLabel = '${formatHoursValue(target)} ${unit.name}';
    final over = recorded - target;
    final status = over > 0
        ? '${unit.id == 'hours' ? '加班' : '超额'} +${formatHoursValue(over)}${unit.short}'
        : complete
        ? '已达成'
        : '${(ratio * 100).round().clamp(0, 99)}%';
    final caption = TextStyle(
      color: hero.foreground2,
      fontSize: TypeScale.caption,
      fontFeatures: tabularFigures,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 3,
              child: Pressable(
                onTap: onEdit,
                shape: Radii.shape(Radii.sm),
                pressedScale: 0.98,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      text: formatHoursValue(recorded),
                      children: [
                        TextSpan(
                          text: ' ${unit.name}',
                          style: TextStyle(
                            color: hero.foreground2,
                            fontSize: TypeScale.title,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      color: hero.foreground,
                      fontSize: 46,
                      height: 1.04,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.1,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
              ),
            ),
            if (!kHoursOnly && pay > 0) ...[
              const SizedBox(width: Gaps.md),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(settled ? '工资' : '预估工资', style: caption),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        formatAmount(pay, withSymbol: true),
                        style: TextStyle(
                          color: hero.foreground,
                          fontSize: TypeScale.metric,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.4,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: Gaps.md),
        Semantics(
          container: true,
          label: '今日目标',
          value: '$targetLabel，$status',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: '今日目标',
                        children: [
                          TextSpan(
                            text: '  $targetLabel',
                            style: TextStyle(color: hero.foreground3),
                          ),
                        ],
                      ),
                      style: caption,
                    ),
                  ),
                  const SizedBox(width: Gaps.sm),
                  if (complete && over <= 0) ...[
                    Icon(Icons.check_rounded, size: 15, color: hero.accent),
                    const SizedBox(width: Gaps.xs),
                  ],
                  Text(
                    status,
                    style: caption.copyWith(
                      color: hero.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ProgressBar(
                ratio: ratio,
                height: 5,
                color: hero.accent,
                trackColor: Color.alphaBlend(
                  hero.foreground.withValues(alpha: 0.06),
                  hero.well,
                ),
                completionSweep: celebrate,
              ),
            ],
          ),
        ),
        if (note case final message?) ...[
          const SizedBox(height: Gaps.xs),
          Text(message, style: caption.copyWith(color: hero.foreground3)),
        ],
      ],
    );
  }
}

class _QuickStepChip extends StatelessWidget {
  const _QuickStepChip({
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.foreground,
    required this.foregroundMuted,
    this.setter = false,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final Color foreground;
  final Color foregroundMuted;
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
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                color: setter ? foregroundMuted : foreground,
                fontSize: 13,
                fontWeight: setter ? FontWeight.w500 : FontWeight.w700,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthMetricTile extends StatelessWidget {
  const _MonthMetricTile({
    required this.title,
    required this.value,
    required this.caption,
    required this.onTap,
    this.unit,
    this.valueColor,
    this.progress,
    this.progressColor,
  });

  final String title;
  final String value;
  final String? unit;
  final String caption;
  final Color? valueColor;
  final double? progress;
  final Color? progressColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currencyEnd = value.indexOf('¥') + 1;
    final unitStyle = TextStyle(
      fontSize: TypeScale.label,
      fontWeight: FontWeight.w600,
      color: valueColor ?? colors.text2,
      letterSpacing: 0,
    );

    return Pressable(
      onTap: onTap,
      shape: Radii.cardShape,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gaps.lg,
          vertical: Gaps.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: TypeScale.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: colors.text3,
                  ),
              ],
            ),
            const SizedBox(height: Gaps.sm),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    if (currencyEnd > 0)
                      TextSpan(
                        text: value.substring(0, currencyEnd),
                        style: unitStyle,
                      ),
                    TextSpan(text: value.substring(currencyEnd)),
                    if (unit != null)
                      TextSpan(text: ' $unit', style: unitStyle),
                  ],
                ),
                style: TextStyle(
                  color: valueColor ?? colors.text,
                  fontSize: 28,
                  height: 1.08,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.65,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text2,
                fontSize: TypeScale.caption,
                height: 1.25,
                fontFeatures: tabularFigures,
              ),
            ),
            if (progress case final ratio?) ...[
              const SizedBox(height: Gaps.sm),
              ProgressBar(
                ratio: ratio,
                color: progressColor ?? colors.primary,
                trackColor: colors.block,
                height: 3,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
