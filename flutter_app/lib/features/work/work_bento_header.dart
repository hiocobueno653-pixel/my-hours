import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/dashboard_layout.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../core/calendar.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../data/records.dart';
import '../../state/app_controller.dart';
import '../../state/timer_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/toast.dart';
import 'punch_in_track.dart';
import '../shared/wage_panel.dart';

/// 首页：今日工作台 + 月度指标卡 + 月历。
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
          const SizedBox(height: Gaps.md),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final columns = constraints.maxWidth >= 300 * scale ? 2 : 1;
            final rows = <Widget>[];
            for (var i = 0; i < activeIds.length; i += columns) {
              if (i > 0) rows.add(const SizedBox(height: Gaps.cardGap));
              if (columns == 2 && i + 1 < activeIds.length) {
                rows.add(
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _metric(context, activeIds[i])),
                        const SizedBox(width: Gaps.cardGap),
                        Expanded(child: _metric(context, activeIds[i + 1])),
                      ],
                    ),
                  ),
                );
              } else {
                rows.add(_metric(context, activeIds[i]));
              }
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            );
          },
        ),
        if (calendar != null) ...[const SizedBox(height: Gaps.md), calendar!],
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
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: Timings.sheet + Timings.fast,
  );
  late final AnimationController _focusMorph = AnimationController.unbounded(
    vsync: this,
  );
  String? _whisper;
  Timer? _whisperTimer;
  Timer? _hapticTimer;
  bool _lastActive = false;
  bool _disableAnimations = false;
  bool _tickerEnabled = true;
  bool _appResumed = true;
  bool _finishing = false;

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

  void _pause() => ref.read(timerProvider.notifier).pause();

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

  void _stop() => unawaited(_finishSession());

  Future<void> _finishSession() async {
    if (_finishing) return;
    final timer = ref.read(timerProvider);
    if (timer == null) return;
    final timerController = ref.read(timerProvider.notifier);
    final controller = ref.read(appControllerProvider.notifier);
    _finishing = true;
    try {
      final pendingIntent = timerController.finishIntent;
      if (pendingIntent != null && pendingIntent.date == timer.date) {
        // 上次收工已把工时写入内存但落盘失败：直接重试当前状态，不再累加一次。
        final ok = await controller.retrySave();
        if (ok) {
          await timerController.completeFinish();
          if (!mounted) return;
          _whisperFor(ending: true);
          AppToast.show(
            context,
            '收工记录已保存',
            tone: AppToastTone.success,
            icon: Icons.check_circle_rounded,
          );
        } else if (mounted) {
          AppToast.show(
            context,
            '保存失败，计时已暂停，记录仍保留；请检查存储空间后重试',
            tone: AppToastTone.warning,
          );
        }
        return;
      }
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
      final appState = ref.read(appControllerProvider);
      final record = getRecordByDate(appState.records, date);
      if (!kHoursOnly && record?.settled == true) {
        if (mounted) {
          AppToast.show(
            context,
            '该日已结算，请先撤销结算再结束计时',
            tone: AppToastTone.warning,
          );
        }
        return;
      }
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
      final targetHours = roundMoney(
        (currentHours + writtenHours).clamp(0.0, maxDailyHours).toDouble(),
      );
      // 先暂停计时，确保失败时时间不再继续走；再登记收工意图并写入工时。
      if (timer.running) timerController.pause();
      final intent = TimerFinishIntent(
        date: date,
        baseHours: currentHours,
        targetHours: targetHours,
      );
      await timerController.markFinishing(intent);
      controller.saveDay(
        date,
        targetHours,
        record?.remark ?? '',
        workId: record?.workId ?? timer.workId,
        rate: record?.rate,
        fixedPay: record?.fixedPay,
      );
      final saved = await controller.flushPendingPersist();
      final afterRecord = getRecordByDate(
        controller.currentState.records,
        date,
      );
      final applied =
          afterRecord != null &&
          (afterRecord.hours - targetHours).abs() <= 0.005;
      if (!saved || !applied) {
        // 保留计时状态与收工意图，用户可以点「完成」重试同一份记录。
        if (mounted) {
          AppToast.show(
            context,
            '保存失败，计时已暂停，记录仍保留；请检查存储空间后重试',
            tone: AppToastTone.warning,
          );
        }
        return;
      }
      await timerController.completeFinish();
      if (!mounted) return;
      _whisperFor(ending: true);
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
    } finally {
      _finishing = false;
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
    final running = timer?.running ?? false;
    final active = timer != null;
    final crossDay = timer != null && timer.date != widget.date;
    final canFinish = timer != null && !readOnly && !timerSettled;
    final timerDisabled = timer == null && (readOnly || settled);

    _syncFocusMorph(active);

    final hero = heroSurface(colors, colorStyle);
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
    final statusColor = active
        ? (running ? colors.primary : colors.warning)
        : colors.income;

    return AnimatedBuilder(
      animation: _focusMorph,
      builder: (context, _) {
        return PrismCard(
          key: const ValueKey('today-bento-card'),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (!active)
                          Text(
                            dateLabel,
                            style: pu.AppTextStyle.headline.of(
                              context,
                              emphasized: true,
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
                                const SizedBox(width: 5),
                                Text(
                                  statusText,
                                  style: pu.AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: statusColor),
                                ),
                              ],
                            ),
                          ),
                        if (crossDay)
                          Text(
                            '跨日',
                            style: pu.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: colors.text3),
                          ),
                      ],
                    ),
                  ),
                  if (active)
                    Text(
                      loggedHours > 0
                          ? '今日已记 ${formatHoursValue(loggedHours)}${context.unit.short}'
                          : '今日待记',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: pu.AppTextStyle.caption1
                          .of(context)
                          .copyWith(
                            color: colors.text2,
                            fontFeatures: tabularFigures,
                          ),
                    )
                  else if (!kHoursOnly && activeProfile != null)
                    Pressable(
                      onTap: widget.onOpenWorkManager,
                      shape: pu.AppShape.full,
                      pressedScale: 0.97,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              rateLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: pu.AppTextStyle.caption1
                                  .of(context, emphasized: true)
                                  .copyWith(
                                    color: activeRate <= 0
                                        ? colors.onPrimaryContainer
                                        : colors.text2,
                                    fontFeatures: tabularFigures,
                                  ),
                            ),
                            const SizedBox(width: 2),
                            PrismGlyphOrIcon(
                              Icons.chevron_right_rounded,
                              size: 15,
                              color: colors.text3,
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(width: 2),
                  Semantics(
                    button: true,
                    label: '编辑',
                    onTap: widget.onOpenToday,
                    excludeSemantics: true,
                    child: PrismIconAction(
                      icon: Icons.edit_outlined,
                      tooltip: '编辑今日记录',
                      onPressed: widget.onOpenToday,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              AnimatedSwitcher(
                duration: motionDuration(
                  Timings.slow,
                  disableAnimations: disable,
                ),
                switchInCurve: Curves2.linear,
                switchOutCurve: Curves2.linear,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previousChildren, ?currentChild],
                ),
                transitionBuilder: (child, animation) {
                  final isCurrent = active
                      ? child.key == const ValueKey('today-readout-timer')
                      : child.key == const ValueKey('today-readout-hours');
                  if (!isCurrent) {
                    if (disable) return const SizedBox.shrink();
                    return ExcludeSemantics(
                      child: IgnorePointer(
                        child: FadeTransition(
                          opacity: animation.drive(
                            CurveTween(
                              curve: const Interval(
                                0.62,
                                1.0,
                                curve: Curves2.out,
                              ),
                            ),
                          ),
                          child: child,
                        ),
                      ),
                    );
                  }
                  final fade = animation.drive(
                    CurveTween(
                      curve: const Interval(0.52, 1.0, curve: Curves2.out),
                    ),
                  );
                  const settled = AlwaysStoppedAnimation<double>(1);
                  return FadeTransition(
                    opacity: disable ? settled : fade,
                    child: child,
                  );
                },
                child: active
                    ? Padding(
                        key: const ValueKey('today-readout-timer'),
                        padding: const EdgeInsets.symmetric(vertical: 0),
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
              const SizedBox(height: 6),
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
                        padding: const EdgeInsets.only(top: 5),
                        child: Column(
                          children: [
                            const pu.Divider(height: 1, thickness: 0.5),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                for (var i = 0; i < quickSteps.length; i++)
                                  Expanded(
                                    child: _QuickStepChip(
                                      label:
                                          '${i == quickSteps.length - 1 ? '设' : '+'}'
                                          '${formatHoursValue(quickSteps[i])}'
                                          '${context.unit.short}',
                                      enabled: canQuickEdit,
                                      setter: i == quickSteps.length - 1,
                                      onTap: () {
                                        HapticFeedback.lightImpact();
                                        widget.onQuickAmount(
                                          quickSteps[i],
                                          replace: i == quickSteps.length - 1,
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
    final scheme = pu.Theme.of(context).colorScheme;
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
                shape: pu.AppShape.all(pu.AppCorner.sm),
                pressedScale: 0.98,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        formatHoursValue(recorded),
                        style: pu.AppTextStyle.display
                            .of(context, emphasized: true)
                            .copyWith(
                              fontSize: 34,
                              height: 1.06,
                              color: scheme.onSurface,
                              fontFeatures: tabularFigures,
                            ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        unit.name,
                        style: pu.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!kHoursOnly && pay > 0) ...[
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      settled ? '工资' : '预估工资',
                      style: pu.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        formatAmount(pay, withSymbol: true),
                        style: pu.AppTextStyle.title2
                            .of(context, emphasized: true)
                            .copyWith(
                              color: scheme.onSurface,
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
        const SizedBox(height: 5),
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
                    child: Text(
                      '今日目标  $targetLabel',
                      style: pu.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  Text(
                    status,
                    style: pu.AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSurface),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              pu.LinearProgressIndicator(value: ratio, minHeight: 4),
            ],
          ),
        ),
        if (note case final message?) ...[
          const SizedBox(height: 4),
          Text(
            message,
            style: pu.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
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
    this.setter = false,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final bool setter;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: SizedBox(
        height: 28,
        child: pu.Card(
          radius: pu.AppCorner.full,
          padding: EdgeInsets.zero,
          onPressed: enabled ? onTap : null,
          fill: context.colors.block,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: pu.AppTextStyle.subheadline
                    .of(context, emphasized: !setter)
                    .copyWith(
                      color: setter
                          ? context.colors.text2
                          : context.colors.text,
                      fontFeatures: tabularFigures,
                    ),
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
    final scheme = pu.Theme.of(context).colorScheme;
    final currencyEnd = value.indexOf('¥') + 1;
    final unitStyle = pu.AppTextStyle.footnote
        .of(context, emphasized: true)
        .copyWith(color: valueColor ?? scheme.onSurfaceVariant);
    return PrismCard(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      radius: pu.AppCorner.xl,
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: pu.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (onTap != null)
                PrismGlyphOrIcon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: colors.text3,
                ),
            ],
          ),
          const SizedBox(height: 3),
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
                  if (unit != null) TextSpan(text: ' $unit', style: unitStyle),
                ],
              ),
              style: pu.AppTextStyle.title1
                  .of(context, emphasized: true)
                  .copyWith(
                    color: valueColor ?? scheme.onSurface,
                    fontFeatures: tabularFigures,
                  ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: pu.AppTextStyle.caption1
                .of(context)
                .copyWith(
                  color: scheme.onSurfaceVariant,
                  fontFeatures: tabularFigures,
                ),
          ),
          if (progress case final ratio?) ...[
            const SizedBox(height: 6),
            pu.LinearProgressIndicator(value: ratio, minHeight: 4),
          ],
        ],
      ),
    );
  }
}
