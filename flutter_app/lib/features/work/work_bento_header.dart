import 'dart:async';
import 'dart:math' as math;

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
import '../../data/dates.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../data/records.dart';
import '../../state/app_controller.dart';
import '../../state/timer_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/glass_menu.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/toast.dart';
import 'punch_in_track.dart';
import 'wage_panel.dart';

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
          const SizedBox(height: Gaps.lg),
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
        if (calendar != null) ...[const SizedBox(height: Gaps.lg), calendar!],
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

  /// 待机（霞光白卡）↔ 专注（深邃夜蓝仪表面）之间的弹簧形变进度。
  late final AnimationController _focusMorph = AnimationController.unbounded(
    vsync: this,
  );
  bool _lastActive = false;
  String? _whisper;
  Timer? _whisperTimer;
  Timer? _hapticTimer;

  /// 今日卡当前选择的工作（计时归属与预估时薪）；记录被编辑后跟随记录。
  late String _selectedWorkId;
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
    _selectedWorkId = widget.record?.workId ?? defaultWorkId;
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
      _focusMorph.value = _lastActive ? 1.0 : 0.0;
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
    final oldWork = oldWidget.record?.workId ?? defaultWorkId;
    final newWork = widget.record?.workId ?? defaultWorkId;
    if (widget.date != oldWidget.date || oldWork != newWork) {
      _selectedWorkId = newWork;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _whisperTimer?.cancel();
    _hapticTimer?.cancel();
    _celebrate.dispose();
    _focusMorph.dispose();
    super.dispose();
  }

  void _syncFocusMorph(bool active) {
    if (_lastActive == active) return;
    _lastActive = active;
    final target = active ? 1.0 : 0.0;
    if (!_animate) {
      _focusMorph.value = target;
      return;
    }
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
      final selected = _selectedWorkId;
      ref
          .read(timerProvider.notifier)
          .start(
            date: widget.date,
            workId: selected == defaultWorkId ? null : selected,
          );
    }
  }

  Future<void> _showWorkPicker(BuildContext anchorContext) async {
    final box = anchorContext.findRenderObject();
    Rect? anchorRect;
    if (box is RenderBox && box.hasSize) {
      anchorRect = box.localToGlobal(Offset.zero) & box.size;
    }
    final rateShort = context.unit.rateShort;
    await showDropletGlassMenu(
      context,
      anchorRect: anchorRect,
      panelWidth: 224,
      preferRightAlign: true,
      items: [
        for (final profile in widget.profiles)
          GlassMenuAction(
            label: profile.hourlyRate > 0
                ? '${profile.name} · ¥${formatRate(profile.hourlyRate)}/$rateShort'
                : profile.name,
            sectionTitle: profile.id == widget.profiles.first.id
                ? '计时归属工作'
                : null,
            selected: profile.id == _selectedWorkId,
            onSelected: () => setState(() => _selectedWorkId = profile.id),
          ),
        GlassMenuAction(
          label: '管理工作与${context.unit.rateName}',
          icon: Icons.work_outline_rounded,
          dividerBefore: true,
          onSelected: widget.onOpenWorkManager,
        ),
      ],
    );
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
    // timer.workId 为 null 即明确归属默认工作；即使当天已有其他工作的
    // 记录，也以本次计时选择为准。
    final effectiveWorkId = timer.workId;
    final workChanged =
        record != null &&
        (record.workId ?? defaultWorkId) != (effectiveWorkId ?? defaultWorkId);
    final usesFixedPay = record != null && hasFixedPay(record);
    final sessionRate = usesFixedPay
        ? 0.0
        : (record != null && !workChanged
              ? effectiveRate(record, existingProfiles)
              : ((getWorkById(existingProfiles, effectiveWorkId) ??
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
      workId: effectiveWorkId,
      rate: workChanged ? null : record?.rate,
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
    final timer = ref.watch(timerProvider);
    final selectedWorkId = timer != null
        ? (timer.workId ?? current?.workId ?? defaultWorkId)
        : _selectedWorkId;
    final activeProfile =
        getWorkById(widget.profiles, selectedWorkId) ??
        getWorkById(widget.profiles, defaultWorkId) ??
        (widget.profiles.isEmpty ? null : widget.profiles.first);
    final selectedDiffersFromRecord =
        current != null && selectedWorkId != (current.workId ?? defaultWorkId);
    final activeRate = current != null && !selectedDiffersFromRecord
        ? effectiveRate(current, widget.profiles)
        : (activeProfile?.hourlyRate ?? 0);
    final timerDate = timer?.date ?? widget.date;
    final timerRecord = ref.watch(
      appControllerProvider.select(
        (state) => getRecordByDate(state.records, timerDate),
      ),
    );
    final timerSettled = !kHoursOnly && (timerRecord?.settled ?? false);
    final timerWorkId = timer?.workId;
    final timerSwitchesWork =
        timer != null &&
        timerRecord != null &&
        (timerRecord.workId ?? defaultWorkId) != (timerWorkId ?? defaultWorkId);
    final liveTimerRate =
        (timerRecord != null && !timerSwitchesWork && hasFixedPay(timerRecord))
        ? 0.0
        : (timerRecord != null && !timerSwitchesWork
              ? effectiveRate(timerRecord, widget.profiles)
              : ((getWorkById(widget.profiles, timerWorkId) ?? activeProfile)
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
    final idleHero = heroSurface(colors, colorStyle);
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
        final t = _focusMorph.value.clamp(0.0, 1.0);
        final focusHero = focusHeroSurface(
          colors,
          colorStyle,
          paused: !running,
        );
        final hero = t <= 0.001
            ? idleHero
            : (t >= 0.999
                  ? focusHero
                  : HeroSurface.lerp(
                      idleHero,
                      focusHero,
                      const Cubic(0.22, 1, 0.36, 1).transform(t),
                    ));
        final statusColor = active
            ? (running
                  ? hero.accent
                  : (hero.onSaturated
                        ? const Color(0xFFF5C97B)
                        : colors.warning))
            : (hero.onSaturated ? const Color(0xFF86EFAC) : colors.income);
        return _TodayHeroCard(
          hero: hero,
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
                            style: pu.AppTextStyle.headline
                                .of(context, emphasized: true)
                                .copyWith(color: hero.foreground),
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
                                .copyWith(color: hero.foreground3),
                          ),
                      ],
                    ),
                  ),
                  if (active)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 168),
                      child: Text(
                        !kHoursOnly && activeProfile != null
                            ? '${activeProfile.name} · ${loggedHours > 0 ? '已记 ${formatHoursValue(loggedHours)}${context.unit.short}' : '待记'}'
                            : loggedHours > 0
                            ? '今日已记 ${formatHoursValue(loggedHours)}${context.unit.short}'
                            : '今日待记',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: pu.AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              color: hero.foreground2,
                              fontFeatures: tabularFigures,
                            ),
                      ),
                    )
                  else if (!kHoursOnly && activeProfile != null)
                    Builder(
                      builder: (chipContext) => Semantics(
                        button: true,
                        label: '$rateLabel，选择计时工作',
                        child: Pressable(
                          onTap: widget.profiles.length > 1
                              ? () => unawaited(_showWorkPicker(chipContext))
                              : widget.onOpenWorkManager,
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
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 128,
                                  ),
                                  child: Text(
                                    rateLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: pu.AppTextStyle.caption1
                                        .of(context, emphasized: true)
                                        .copyWith(
                                          color: activeRate <= 0
                                              ? (hero.onSaturated
                                                    ? Colors.white
                                                    : colors.onPrimaryContainer)
                                              : hero.foreground2,
                                          fontFeatures: tabularFigures,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                PrismGlyphOrIcon(
                                  widget.profiles.length > 1
                                      ? Icons.expand_more_rounded
                                      : Icons.chevron_right_rounded,
                                  size: 15,
                                  color: hero.foreground3,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 2),
                  Tooltip(
                    message: '编辑今日记录',
                    child: Semantics(
                      button: true,
                      label: '编辑',
                      onTap: widget.onOpenToday,
                      excludeSemantics: true,
                      child: PrismElasticPress(
                        maxGrowth: 10,
                        maxPull: 3.5,
                        child: pu.PressSurface(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            widget.onOpenToday();
                          },
                          fill: Colors.transparent,
                          shape: pu.AppShape.all(pu.AppCorner.md),
                          look: pu.PressLook.ink,
                          childFills: true,
                          child: SizedBox.square(
                            dimension: 44,
                            child: Center(
                              child: PrismGlyphOrIcon(
                                Icons.edit_outlined,
                                size: 20,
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
              const SizedBox(height: 8),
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
                        padding: const EdgeInsets.symmetric(vertical: 2),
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
              const SizedBox(height: 12),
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
                        padding: const EdgeInsets.only(top: 10),
                        child: Column(
                          children: [
                            Container(height: 0.6, color: hero.stroke),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (var i = 0; i < quickSteps.length; i++)
                                  Expanded(
                                    child: _QuickStepChip(
                                      hero: hero,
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

/// 今日主卡的 Hero 表面：玻璃开启时走 `pu.LiquidGlass` 液态折射（待机轻染主题、
/// 专注转沉静夜蓝玻璃），纯色/减少动效下平滑回退渐变压光卡面。
class _TodayHeroCard extends StatelessWidget {
  const _TodayHeroCard({required this.hero, required this.child});

  final HeroSurface hero;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = pu.Theme.of(context).colorScheme;
    final useGlass =
        PrismCardGlassScope.of(context) && pu.LiquidGlassScope.of(context);
    const radius = pu.AppCorner.listGroup;
    final inner = Stack(
      children: [
        if (!hero.onSaturated)
          Positioned(
            top: -96,
            right: -64,
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      hero.accent.withValues(alpha: useGlass ? 0.16 : 0.13),
                      hero.accent.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: child,
        ),
      ],
    );

    if (useGlass) {
      final style = hero.onSaturated
          ? pu.LiquidGlassStyle(
              tint: Color.lerp(
                hero.gradient.first,
                hero.gradient.last,
                0.5,
              )!.withValues(alpha: 0.78),
              contrast: -0.35,
              blur: 0,
              haze: 0.72,
              hazeBlur: 18.0,
              refraction: 30,
              bevel: 18,
              saturation: 1.9,
              brightness: 1.05,
              rim: 0.34,
              rimWidth: 1.25,
              rimTail: 0.18,
              rimFocus: 1,
              rimAdded: 0.44,
              hairline: 0,
              hairlineSide: 0.75,
            )
          : prismCardGlassStyle(
              scheme,
              tint: hero.accent,
              tintWeight: colors.isDark ? 0.16 : 0.12,
            );
      return KeyedSubtree(
        key: const ValueKey('today-bento-card'),
        child: pu.LiquidGlass(
          style: style,
          borderRadius: BorderRadius.circular(radius),
          shadows: prismCardGlassShadows(scheme),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(radius),
            child: pu.SurfaceScope(
              level: context.raisedSurfaceLevel,
              child: inner,
            ),
          ),
        ),
      );
    }

    final shape = RoundedSuperellipseBorder(
      borderRadius: const BorderRadius.all(Radius.circular(radius)),
      side: BorderSide(color: hero.stroke, width: 0.8),
    );
    return Container(
      key: const ValueKey('today-bento-card'),
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: hero.gradient,
        ),
        shape: shape,
        shadows: [
          BoxShadow(
            color: hero.shadow,
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: inner,
      ),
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
                              color: hero.foreground,
                              fontFeatures: tabularFigures,
                            ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        unit.name,
                        style: pu.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: hero.foreground2),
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
                          .copyWith(color: hero.foreground2),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        formatAmount(pay, withSymbol: true),
                        style: pu.AppTextStyle.title1
                            .of(context, emphasized: true)
                            .copyWith(
                              color: hero.foreground,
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
        const SizedBox(height: 10),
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
                          .copyWith(color: hero.foreground2),
                    ),
                  ),
                  Text(
                    status,
                    style: pu.AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: hero.foreground),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  pu.LinearProgressIndicator(value: ratio, minHeight: 6),
                  if (celebrate case final animation?)
                    AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) {
                        final t = animation.value;
                        if (t <= 0 || t >= 1) return const SizedBox.shrink();
                        return Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _GoalSweepPainter(progress: t),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        if (note case final message?) ...[
          const SizedBox(height: 6),
          Text(
            message,
            style: pu.AppTextStyle.caption1
                .of(context)
                .copyWith(color: hero.foreground3),
          ),
        ],
      ],
    );
  }
}

class _QuickStepChip extends StatelessWidget {
  const _QuickStepChip({
    required this.hero,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.setter = false,
  });

  final HeroSurface hero;
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final bool setter;

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? hero.foreground3
        : (setter ? hero.foreground2 : hero.foreground);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: PrismElasticPress(
          enabled: enabled,
          maxGrowth: 8,
          maxPull: 3,
          child: SizedBox(
            height: 38,
            child: pu.PressSurface(
              onPressed: enabled ? onTap : null,
              shape: pu.AppShape.full,
              fill: hero.well,
              look: pu.PressLook.ink,
              childFills: true,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: pu.AppTextStyle.subheadline
                        .of(context, emphasized: !setter)
                        .copyWith(color: fg, fontFeatures: tabularFigures),
                  ),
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
    final accent = progressColor ?? colors.primary;
    return PrismCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      radius: pu.AppCorner.listGroup,
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: pu.AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              if (onTap != null)
                PrismGlyphOrIcon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: colors.text3,
                ),
            ],
          ),
          const SizedBox(height: 7),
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
          const SizedBox(height: 5),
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
            const SizedBox(height: 9),
            pu.ProportionBar(
              segments: [
                (value: (ratio.clamp(0.0, 1.0) * 100).round(), color: accent),
                (
                  value: ((1 - ratio.clamp(0.0, 1.0)) * 100).round(),
                  color: colors.inset,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 跨过日目标时沿进度条掠过的一道香槟金扫光。
class _GoalSweepPainter extends CustomPainter {
  _GoalSweepPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final fade = math.sin(math.pi * progress.clamp(0.0, 1.0));
    if (fade <= 0.01) return;
    final band = size.width * 0.34;
    final left = -band + (size.width + band) * progress;
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          const Color(0x00E8C98A),
          const Color(0xFFE8C98A).withValues(alpha: 0.85 * fade),
          const Color(0x00E8C98A),
        ],
      ).createShader(Rect.fromLTWH(left, 0, band, size.height));
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
    );
    canvas.drawRect(Rect.fromLTWH(left, 0, band, size.height), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoalSweepPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
