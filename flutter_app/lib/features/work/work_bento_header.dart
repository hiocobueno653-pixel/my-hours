import 'dart:async';
import 'dart:math' as math;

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
import '../../ui/entity_icon.dart';
import '../../ui/widgets.dart';
import '../charts/charts.dart';
import 'wage_panel.dart';

/// 首页概览：今日一体工作台 + 紧凑双月指标卡。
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
        if (!kHoursOnly ||
            (id != DashboardCardIds.ledgerBalance &&
                id != DashboardCardIds.todayLedger))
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
    with SingleTickerProviderStateMixin {
  /// 达成瞬间的香槟金扫光（进度环）。
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  /// 深夜 / 清晨微语：出现 4–5 秒后淡回常态。
  String? _whisper;
  Timer? _whisperTimer;
  Timer? _hapticTimer;

  @override
  void didUpdateWidget(covariant _TodayWorkspaceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.record?.hours ?? 0.0;
    final after = widget.record?.hours ?? 0.0;
    if (before < 8.0 && after >= 8.0) _celebrateNow();
  }

  @override
  void dispose() {
    _whisperTimer?.cancel();
    _hapticTimer?.cancel();
    _celebrate.dispose();
    super.dispose();
  }

  void _celebrateNow() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    HapticFeedback.lightImpact();
    _hapticTimer?.cancel();
    _hapticTimer = Timer(Timings.micro, () {
      if (mounted) HapticFeedback.lightImpact();
    });
    _celebrate.forward(from: 0);
  }

  void _whisperFor({required bool ending}) {
    final hour = DateTime.now().hour;
    final late = hour >= 23 || hour <= 4;
    final early = hour >= 5 && hour <= 7;
    if (!late && !early) return;
    final text = late
        ? (ending ? '今天也辛苦了，早点休息。' : '夜深了，注意休息。')
        : (ending ? '早安，今天也慢慢来。' : '早安，新的一天开始了。');
    _whisperTimer?.cancel();
    setState(() => _whisper = text);
    _whisperTimer = Timer(const Duration(milliseconds: 4500), () {
      if (mounted) setState(() => _whisper = null);
    });
  }

  /// 主题页的配色风格决定 Hero 卡的表面；单元测试未覆盖 settingsProvider 时退回复现。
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
    final confirmed = await showConfirmDialog(
      context,
      title: '放弃本次计时？',
      description: '这段时间不会写入任何记录。',
      confirmLabel: '放弃',
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    ref.read(timerProvider.notifier).discard();
  }

  void _stop() {
    _whisperFor(ending: true);
    final timer = ref.read(timerProvider);
    if (timer == null) return;
    final date = timer.date;
    if (ref.read(archiveReadOnlyProvider)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('存档当前为只读，计时未写入。请先恢复可用备份'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    final record = getRecordByDate(
      ref.read(appControllerProvider).records,
      date,
    );
    if (record?.settled == true) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('该日已结算，请先撤销结算再结束计时'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    final timerController = ref.read(timerProvider.notifier);
    final hours = timer.hours;
    if (hours <= 0) {
      timerController.discard();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('计时不足 1 分钟，未写入记录'),
            behavior: SnackBarBehavior.floating,
          ),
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('这一天已达到每日记录上限，请先调整原记录或放弃本次计时'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    final writtenHours = hours > remaining ? remaining : hours;
    final controller = ref.read(appControllerProvider.notifier);
    controller.saveDay(
      date,
      currentHours + writtenHours,
      record?.remark ?? '',
      workId: record?.workId,
      rate: record?.rate,
      fixedPay: record?.fixedPay,
    );
    controller.flushPendingPersist();
    timerController.discard();
    if (writtenHours < hours && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已达到每日记录上限，超出部分未写入'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hero = heroSurface(colors, _resolveColorStyle(ref));
    final quickSteps = context.unit.quickSteps;
    final current = widget.record;
    final pay = current == null ? 0.0 : recordPay(current, widget.profiles);
    final settled = current?.settled == true;
    final canQuickEdit = !settled;
    final activeProfile =
        getWorkById(widget.profiles, current?.workId) ??
        getWorkById(widget.profiles, defaultWorkId) ??
        (widget.profiles.isEmpty ? null : widget.profiles.first);
    final activeRate = current != null
        ? effectiveRate(current, widget.profiles)
        : (activeProfile?.hourlyRate ?? 0);

    final timer = ref.watch(timerProvider);
    final timerDate = timer?.date ?? widget.date;
    final timerSettled = ref.watch(
      appControllerProvider.select(
        (state) => getRecordByDate(state.records, timerDate)?.settled ?? false,
      ),
    );
    final readOnly = ref.watch(archiveReadOnlyProvider);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final running = timer?.running ?? false;
    final active = timer != null;
    final crossDay = timer != null && timer.date != widget.date;
    final canFinish = timer != null && !readOnly && !timerSettled;
    final timerDisabled = timer == null && (readOnly || settled);

    final dateLabel =
        '今天 · 周${weekdayName(DateTime.parse(widget.date).weekday % 7)}';

    final statusText = active
        ? (running ? '计时中' : '已暂停')
        : settled
        ? '已结算'
        : current == null
        ? '待记录'
        : current.hours > 0
        ? '已记录'
        : '休息';
    final statusColor = hero.onSaturated
        ? hero.foreground
        : active
        ? (running ? colors.primary : colors.warning)
        : settled
        ? colors.income
        : current == null
        ? colors.text3
        : colors.income;
    final statusBg = hero.onSaturated
        ? hero.well
        : active
        ? (running ? colors.primaryContainer : colors.warningSoft)
        : settled
        ? colors.incomeSoft
        : current != null && current.hours > 0
        ? colors.incomeSoft
        : colors.block;
    final consoleShape = Radii.shape(Radii.hero);
    final loggedHours = current?.hours ?? 0.0;
    final overTarget = loggedHours > 8.0;
    final progressPct = ((loggedHours / 8.0) * 100).round().clamp(0, 999);
    final dailyProgress = (loggedHours / 8.0).clamp(0.0, 1.0);
    final ringColor = overTarget && !hero.onSaturated
        ? colors.warning
        : hero.accent;
    final bigNumberStyle = TextStyle(
      color: hero.foreground,
      fontSize: 42,
      height: 0.98,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.8,
      fontFeatures: tabularFigures,
    );

    return Container(
      key: const ValueKey('today-bento-card'),
      decoration: ShapeDecoration(
        shape: consoleShape.copyWith(
          side: BorderSide(color: hero.stroke, width: 0.6),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: hero.gradient,
        ),
        shadows: [
          BoxShadow(
            color: hero.shadow,
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: consoleShape),
        child: Stack(
          children: [
            Positioned(
              top: -78,
              right: -46,
              child: IgnorePointer(
                child: Container(
                  width: 196,
                  height: 196,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        hero.accent.withValues(
                          alpha: hero.onSaturated ? 0.20 : 0.12,
                        ),
                        hero.accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                dateLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: hero.foreground2,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AnimatedContainer(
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
                                  _LiveStatusDot(
                                    color: statusColor,
                                    pulsing: active && running,
                                  ),
                                  const SizedBox(width: 4),
                                  AnimatedSwitcher(
                                    duration: motionDuration(
                                      Timings.base,
                                      disableAnimations: disable,
                                    ),
                                    switchInCurve: Curves2.out,
                                    switchOutCurve: Curves2.out,
                                    layoutBuilder:
                                        (currentChild, previousChildren) =>
                                            Stack(
                                              alignment:
                                                  Alignment.centerLeft,
                                              children: [
                                                ...previousChildren,
                                                ?currentChild,
                                              ],
                                            ),
                                    // 与主读数区同一套错开区间：文案切换零叠字。
                                    transitionBuilder: (child, animation) {
                                      if (disable) return child;
                                      final fade = CurvedAnimation(
                                        parent: animation,
                                        curve: const Interval(
                                          0.50,
                                          1.0,
                                          curve: Curves2.out,
                                        ),
                                      );
                                      final slide = Tween<Offset>(
                                        begin: const Offset(0, 0.16),
                                        end: Offset.zero,
                                      ).animate(
                                        CurvedAnimation(
                                          parent: animation,
                                          curve: LiquidSprings.snappyCurve,
                                        ),
                                      );
                                      return FadeTransition(
                                        opacity: fade,
                                        child: SlideTransition(
                                          position: slide,
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: Text(
                                      statusText,
                                      key: ValueKey(statusText),
                                      style: TextStyle(
                                        color: statusColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (crossDay) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: ShapeDecoration(
                                  color: hero.onSaturated
                                      ? hero.well
                                      : colors.warningSoft,
                                  shape: Radii.pillShape,
                                ),
                                child: Text(
                                  '跨日',
                                  style: TextStyle(
                                    color: hero.onSaturated
                                        ? hero.foreground
                                        : colors.warning,
                                    fontSize: TypeScale.micro,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!kHoursOnly && activeProfile != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 168),
                          child: Pressable(
                            onTap: widget.onOpenWorkManager,
                            shape: Radii.pillShape,
                            pressedScale: 0.93,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4.5,
                              ),
                              decoration: ShapeDecoration(
                                color: hero.onSaturated
                                    ? hero.well
                                    : activeRate <= 0
                                    ? colors.primaryContainer
                                    : colors.card.withValues(
                                        alpha: colors.isDark ? 0.76 : 0.86,
                                      ),
                                shape: Radii.pillShape.copyWith(
                                  side: BorderSide(
                                    color: hero.onSaturated
                                        ? hero.stroke
                                        : activeRate <= 0
                                        ? colors.primary.withValues(
                                            alpha: colors.isDark ? 0.28 : 0.16,
                                          )
                                        : colors.cardBorder.withValues(
                                            alpha: 0.72,
                                          ),
                                    width: 0.75,
                                  ),
                                ),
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
                                        color: hero.onSaturated
                                            ? hero.foreground
                                            : activeRate <= 0
                                            ? colors.primary
                                            : colors.text2,
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 13.5,
                                    color: hero.onSaturated
                                        ? hero.foreground2
                                        : activeRate <= 0
                                        ? colors.primary.withValues(alpha: 0.78)
                                        : colors.text3,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        Text(
                          overTarget
                              ? '加班 +${formatHoursValue(loggedHours - 8)}${context.unit.short}'
                              : '日标 8${context.unit.short}',
                          style: TextStyle(
                            color: overTarget && !hero.onSaturated
                                ? colors.warning
                                : hero.foreground3,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Pressable(
                          onTap: widget.onOpenToday,
                          shape: Radii.shape(10),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: AnimatedSize(
                              alignment: Alignment.topLeft,
                              duration: motionDuration(
                                Timings.fast,
                                disableAnimations: disable,
                              ),
                              curve: Curves2.out,
                              child: AnimatedSwitcher(
                                duration: motionDuration(
                                  Timings.base,
                                  disableAnimations: disable,
                                ),
                                switchInCurve: Curves2.out,
                                switchOutCurve: Curves2.out,
                                layoutBuilder:
                                    (currentChild, previousChildren) => Stack(
                                      alignment: Alignment.centerLeft,
                                      children: [
                                        ...previousChildren,
                                        ?currentChild,
                                      ],
                                    ),
                                // 旧内容在前 50% 退净，新内容在后 50% 浮入：
                                // 整个切换过程任意一帧只有一层字，不再叠出双影。
                                transitionBuilder: (child, animation) {
                                  if (disable) return child;
                                  final fade = CurvedAnimation(
                                    parent: animation,
                                    curve: const Interval(
                                      0.50,
                                      1.0,
                                      curve: Curves2.out,
                                    ),
                                  );
                                  final slide = Tween<Offset>(
                                    begin: const Offset(0, 0.16),
                                    end: Offset.zero,
                                  ).animate(
                                    CurvedAnimation(
                                      parent: animation,
                                      curve: LiquidSprings.snappyCurve,
                                    ),
                                  );
                                  return FadeTransition(
                                    opacity: fade,
                                    child: SlideTransition(
                                      position: slide,
                                      child: child,
                                    ),
                                  );
                                },
                                child: active
                                    ? KeyedSubtree(
                                        key: const ValueKey(
                                          'today-readout-timer',
                                        ),
                                        child: _LiveTimerReadout(
                                          timer: timer,
                                          currentHours: current?.hours ?? 0,
                                          activeRate: activeRate,
                                          crossDay: crossDay,
                                          hero: hero,
                                          whisper: _whisper,
                                        ),
                                      )
                                    : Row(
                                        key: const ValueKey(
                                          'today-readout-hours',
                                        ),
                                        crossAxisAlignment:
                                            CrossAxisAlignment.baseline,
                                        textBaseline: TextBaseline.alphabetic,
                                        children: [
                                          Flexible(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerLeft,
                                              child: current == null
                                                  ? Text(
                                                      '0',
                                                      style: bigNumberStyle,
                                                    )
                                                  : AnimatedNumericText(
                                                      value: current.hours,
                                                      formatter: (value) =>
                                                          formatHoursValue(
                                                            value.toDouble(),
                                                          ),
                                                      style: bigNumberStyle,
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            context.unit.name,
                                            style: TextStyle(
                                              color: hero.foreground2,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _HeroProgressRing(
                        progress: dailyProgress,
                        color: ringColor,
                        trackColor: hero.foreground3.withValues(alpha: 0.26),
                        label: overTarget ? '加班' : '$progressPct%',
                        labelColor: hero.foreground,
                        celebrate: _celebrate,
                      ),
                    ],
                  ),
                  AnimatedSize(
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
                            child: Row(
                              children: [
                                Text(
                                  _whisper ??
                                      (overTarget
                                          ? '已超日标 +${formatHoursValue(loggedHours - 8)}${context.unit.short}'
                                          : '今日进度 $progressPct%'),
                                  style: TextStyle(
                                    color: overTarget && !hero.onSaturated
                                        ? colors.warning
                                        : hero.foreground3,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    fontFeatures: tabularFigures,
                                  ),
                                ),
                                const Spacer(),
                                if (!kHoursOnly && pay > 0)
                                  AnimatedNumericText(
                                    value: pay,
                                    formatter: (value) =>
                                        '预计工资 ${formatAmount(value.toDouble(), withSymbol: true)}',
                                    style: TextStyle(
                                      color: hero.onSaturated
                                          ? hero.foreground
                                          : colors.income,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: ShapeDecoration(
                              color: hero.well,
                              shape: Radii.pillShape,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < quickSteps.length; i++) ...[
                                  if (i > 0)
                                    Container(
                                      width: 0.5,
                                      height: 16,
                                      color: hero.foreground3.withValues(
                                        alpha: 0.34,
                                      ),
                                    ),
                                  _QuickStepChip(
                                    label:
                                        '${i == quickSteps.length - 1 ? '设' : '+'}'
                                        '${formatHoursValue(quickSteps[i])}'
                                        '${context.unit.short}',
                                    enabled: canQuickEdit,
                                    setter: i == quickSteps.length - 1,
                                    foreground: hero.foreground,
                                    foreground2: hero.foreground2,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      widget.onQuickAmount(
                                        quickSteps[i],
                                        replace: i == quickSteps.length - 1,
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _ToolbarMiniAction(
                        icon: Icons.edit_rounded,
                        label: '编辑',
                        background: hero.well,
                        foreground: hero.foreground,
                        border: hero.onSaturated
                            ? hero.stroke
                            : colors.primary.withValues(
                                alpha: colors.isDark ? 0.28 : 0.16,
                              ),
                        onTap: widget.onOpenToday,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ChronographPill(
                    active: active,
                    running: running,
                    disabled: timerDisabled,
                    label: timerDisabled
                        ? (readOnly ? '只读' : '已锁定')
                        : running
                        ? '暂停计时'
                        : active
                        ? '继续计时'
                        : '开始计时',
                    timer: timer,
                    hero: hero,
                    onPrimary: timerDisabled
                        ? null
                        : (running ? _pause : _startOrResume),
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
  }
}

/// 独立计时读数子组件：仅在计时运行期间每秒自刷新，彻底隔离主卡与背景玻璃层的重绘。
class _LiveTimerReadout extends StatefulWidget {
  const _LiveTimerReadout({
    required this.timer,
    required this.currentHours,
    required this.activeRate,
    required this.crossDay,
    required this.hero,
    this.whisper,
  });

  final ActiveTimer timer;
  final double currentHours;
  final double activeRate;
  final bool crossDay;
  final HeroSurface hero;
  final String? whisper;

  @override
  State<_LiveTimerReadout> createState() => _LiveTimerReadoutState();
}

class _LiveTimerReadoutState extends State<_LiveTimerReadout> {
  Timer? _ticker;
  bool _tickerEnabled = true;
  late final ValueNotifier<String> _clockText = ValueNotifier(
    _hours(widget.timer.hours),
  );

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _LiveTimerReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    _clockText.value = _hours(widget.timer.hours);
    _syncTicker();
  }

  void _syncTicker() {
    final needed = widget.timer.running && _tickerEnabled;
    if (needed && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        final next = _hours(widget.timer.hours);
        if (_clockText.value != next) _clockText.value = next;
      });
    } else if (!needed) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clockText.dispose();
    super.dispose();
  }

  /// 今日累计 = 已记录工时 + 本次计时进行中的部分。
  String _hours(double live) => formatHoursValue(widget.currentHours + live);

  @override
  Widget build(BuildContext context) {
    final hero = widget.hero;
    final timer = widget.timer;
    final running = timer.running;
    final liveEstimate = widget.activeRate > 0
        ? roundMoney(timer.hours * widget.activeRate)
        : 0.0;
    final metaParts = <String>[
      if (!kHoursOnly && liveEstimate > 0)
        '本次约 ${formatAmount(liveEstimate, withSymbol: true)}',
      if (widget.crossDay) '归属 ${formatDateLabel(timer.date)}',
    ];
    final subText = metaParts.isEmpty
        ? (running ? '正在记录工作时间' : '计时已暂停')
        : metaParts.join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: ValueListenableBuilder<String>(
                  valueListenable: _clockText,
                  builder: (context, value, _) => RepaintBoundary(
                    child: Text(
                      value,
                      style: TextStyle(
                        color: hero.foreground,
                        fontSize: 42,
                        height: 0.98,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              context.unit.name,
              style: TextStyle(
                color: hero.foreground2,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          widget.whisper ?? subText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: hero.foreground2,
            fontSize: 12,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}

/// 状态指示点：计时运行时带柔和的脉冲光晕，隐藏页签与关闭动效时自动静止。
class _LiveStatusDot extends StatefulWidget {
  const _LiveStatusDot({required this.color, required this.pulsing});

  final Color color;
  final bool pulsing;

  @override
  State<_LiveStatusDot> createState() => _LiveStatusDotState();
}

class _LiveStatusDotState extends State<_LiveStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: Timings.toast * 4,
  );
  bool _tickerEnabled = true;
  bool _disableAnimations = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _LiveStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulsing != widget.pulsing) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final shouldRun = widget.pulsing && _tickerEnabled && !_disableAnimations;
    if (shouldRun) {
      if (!_pulse.isAnimating) {
        _pulse.repeat();
      }
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.pulsing || _disableAnimations) {
      return Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      );
    }
    return RepaintBoundary(
      child: SizedBox(
        width: 14,
        height: 14,
        child: CustomPaint(
          painter: _LiveDotPainter(animation: _pulse, color: widget.color),
        ),
      ),
    );
  }
}

class _LiveDotPainter extends CustomPainter {
  _LiveDotPainter({required this.animation, required this.color})
    : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final t = Curves2.out.transform(animation.value);
    final alpha = ((1.0 - t) * 0.55).clamp(0.0, 1.0);
    if (alpha > 0.01) {
      final radius = 4.0 * (0.7 + 0.9 * t);
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
    canvas.drawCircle(center, 3.0, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LiveDotPainter old) =>
      old.color != color || old.animation != animation;
}

class _QuickStepChip extends StatelessWidget {
  const _QuickStepChip({
    required this.label,
    required this.enabled,
    required this.onTap,
    required this.foreground,
    required this.foreground2,
    this.setter = false,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final Color foreground;
  final Color foreground2;

  /// 直接设定型（设 8h），与累加型（+0.5h / +1h）在字重与色阶上区分开。
  final bool setter;

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shape = Radii.pillShape;
    return AnimatedOpacity(
      duration: motionDuration(Timings.instant, disableAnimations: disable),
      curve: Curves2.soft,
      opacity: enabled ? 1 : 0.42,
      child: Pressable(
        onTap: enabled ? onTap : null,
        haptic: false,
        shape: shape,
        pressedScale: 0.96,
        child: SizedBox(
          height: 32,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: setter ? foreground2 : foreground,
                  fontSize: 12.5,
                  fontWeight: setter ? FontWeight.w500 : FontWeight.w600,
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

class _ToolbarMiniAction extends StatelessWidget {
  const _ToolbarMiniAction({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.background,
    required this.foreground,
    required this.border,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color background;
  final Color foreground;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      shape: Radii.pillShape,
      pressedScale: 0.96,
      child: Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(
          color: background,
          shape: Radii.pillShape.copyWith(
            side: BorderSide(color: border, width: 0.75),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 今日进度环：把「日标完成度」做成 Hero 卡右侧的视觉锚点。
class _HeroProgressRing extends StatelessWidget {
  const _HeroProgressRing({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.label,
    required this.labelColor,
    this.celebrate,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final String label;
  final Color labelColor;

  static const double size = 66;

  /// 达成瞬间的香槟金扫光动画；为空时不绘制。
  final Animation<double>? celebrate;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _HeroRingPainter(
                progress: progress,
                color: color,
                trackColor: trackColor,
                celebrate: celebrate,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(15),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroRingPainter extends CustomPainter {
  _HeroRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    this.celebrate,
  }) : super(repaint: celebrate);

  static const double _stroke = 5;

  final double progress;
  final Color color;
  final Color trackColor;
  final Animation<double>? celebrate;

  static const Color _champagne = Color(0xFFE8C98A);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - _stroke) / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke,
    );
    final sweep = progress.clamp(0.0, 1.0);
    if (sweep <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.round,
    );
    final sweepAnimation = celebrate;
    if (sweepAnimation != null &&
        sweepAnimation.value > 0 &&
        sweepAnimation.value < 1) {
      final t = sweepAnimation.value;
      final head = -math.pi / 2 + 2 * math.pi * t;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        head - math.pi * 0.45,
        math.pi * 0.45,
        false,
        Paint()
          ..shader = SweepGradient(
            startAngle: head - math.pi * 0.45,
            endAngle: head,
            colors: [
              _champagne.withValues(alpha: 0),
              _champagne.withValues(alpha: 0.9 * (1 - t)),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius))
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke + 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_HeroRingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.celebrate != celebrate;
}

/// Chronograph Pill：首页标志性的流体计时胶囊。
///
/// 待机态是高对比度立体胶囊；启动后约 320ms 弹簧水平形变为运行态控条
/// （呼吸状态点 + 等宽实时计时 + 暂停 / 完成）。秒级刷新与流光扫边都关在独立
/// `RepaintBoundary` 内，绝不触发月历、汇总卡片与底部 Dock 重建。
class _ChronographPill extends StatefulWidget {
  const _ChronographPill({
    required this.active,
    required this.running,
    required this.disabled,
    required this.label,
    required this.timer,
    required this.hero,
    required this.onPrimary,
    required this.onFinish,
    required this.finishLabel,
    required this.finishPositive,
  });

  final bool active;
  final bool running;
  final bool disabled;
  final String label;
  final ActiveTimer? timer;
  final HeroSurface hero;
  final VoidCallback? onPrimary;
  final VoidCallback? onFinish;
  final String finishLabel;
  final bool finishPositive;

  @override
  State<_ChronographPill> createState() => _ChronographPillState();
}

class _ChronographPillState extends State<_ChronographPill>
    with TickerProviderStateMixin {
  static const double _height = 48;

  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: widget.active ? 1.0 : 0.0,
  );
  late final AnimationController _press = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: Timings.toast * 7,
  );
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final Listenable _drive = Listenable.merge([_morph, _press]);

  bool _tickerEnabled = true;
  bool _disableAnimations = false;
  Timer? _hourWatch;
  Timer? _hapticTimer;
  int _lastWholeHours = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncSheen();
    _syncHourWatch();
  }

  @override
  void didUpdateWidget(covariant _ChronographPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _animateMorph(widget.active ? 1.0 : 0.0);
    }
    if (oldWidget.running != widget.running) {
      _syncSheen();
      _syncHourWatch();
    }
  }

  /// 计时跨过整小时：胶囊掠过一道香槟金扫光 + 双轻触感。
  void _syncHourWatch() {
    final needed = widget.running && widget.timer != null;
    if (needed && _hourWatch == null) {
      _lastWholeHours = widget.timer!.hours.floor();
      _hourWatch = Timer.periodic(const Duration(seconds: 1), (_) {
        final hours = widget.timer?.hours.floor() ?? 0;
        if (hours > _lastWholeHours) {
          _lastWholeHours = hours;
          _celebrateNow();
        }
      });
    } else if (!needed) {
      _hourWatch?.cancel();
      _hourWatch = null;
    }
  }

  void _celebrateNow() {
    if (_disableAnimations) return;
    HapticFeedback.lightImpact();
    _hapticTimer?.cancel();
    _hapticTimer = Timer(Timings.micro, () {
      if (mounted) HapticFeedback.lightImpact();
    });
    _celebrate.forward(from: 0);
  }

  void _animateMorph(double target) {
    if (_disableAnimations) {
      _morph.value = target;
      return;
    }
    _morph.animateWith(
      SpringSimulation(
        LiquidSprings.chronograph,
        _morph.value,
        target,
        _morph.velocity,
      ),
    );
  }

  void _syncSheen() {
    final shouldRun = widget.running && _tickerEnabled && !_disableAnimations;
    if (shouldRun) {
      if (!_sheen.isAnimating) _sheen.repeat();
    } else {
      _sheen.stop();
    }
  }

  void _setPressed(bool pressed) {
    final target = pressed ? 1.0 : 0.0;
    if (_disableAnimations) {
      _press.value = target;
      return;
    }
    _press.animateWith(
      SpringSimulation(
        pressed ? LiquidSprings.snappy : LiquidSprings.pressRelease,
        _press.value,
        target,
        _press.velocity,
      ),
    );
  }

  void _finishHaptic() {
    HapticFeedback.lightImpact();
    _hapticTimer?.cancel();
    _hapticTimer = Timer(Timings.micro, () {
      if (mounted) HapticFeedback.lightImpact();
    });
  }

  @override
  void dispose() {
    _hourWatch?.cancel();
    _hapticTimer?.cancel();
    _morph.dispose();
    _press.dispose();
    _sheen.dispose();
    _celebrate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hero = widget.hero;
    final disabled = widget.disabled;
    final paused = widget.active && !widget.running;

    final List<Color> fill;
    final Color foreground;
    if (disabled) {
      fill = [colors.block, colors.block];
      foreground = colors.text3;
    } else if (colors.isDark) {
      if (paused) {
        fill = [
          Color.lerp(colors.card, Colors.white, 0.16)!,
          Color.lerp(colors.card, Colors.white, 0.05)!,
        ];
        foreground = colors.text;
      } else {
        fill = [
          Color.lerp(colors.primary, Colors.white, 0.22)!,
          Color.lerp(colors.primary, Colors.black, 0.16)!,
        ];
        foreground = colors.onPrimary;
      }
    } else if (paused) {
      fill = const [Color(0xFF2A2F3A), Color(0xFF3B414E)];
      foreground = Colors.white;
    } else {
      fill = const [Color(0xFF111827), Color(0xFF1F2937)];
      foreground = Colors.white;
    }
    final dotColor = paused ? colors.warning : colors.income;
    final borderColor = disabled
        ? colors.cardBorder
        : foreground.withValues(alpha: 0.10);
    final glowColor = hero.onSaturated ? Colors.black : colors.primary;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _drive,
        builder: (context, _) {
          final t = _morph.value.clamp(0.0, 1.0);
          final scale = (1.0 - _press.value * 0.06).clamp(0.90, 1.04);
          final showActive = widget.active || t > 0.02;
          final activeOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
          final idleOpacity = (1.0 - t * 2.2).clamp(0.0, 1.0);
          return Transform.scale(
            scale: scale,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final keyWidth = math.min(108.0, width * 0.31);
                final leadFull = math.max(0.0, width - keyWidth * 2);
                final leadWidth = leadFull * t;
                final primaryWidth = math.max(
                  0.0,
                  width - leadWidth - keyWidth * t,
                );
                return Container(
                  key: const ValueKey('chronograph-pill'),
                  height: _height,
                  decoration: ShapeDecoration(
                    shape: Radii.pillShape,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: fill,
                    ),
                    shadows: disabled
                        ? null
                        : [
                            BoxShadow(
                              color: glowColor.withValues(alpha: 0.16),
                              blurRadius: 12,
                              offset: const Offset(0, 5),
                            ),
                          ],
                  ),
                  child: ClipPath(
                    clipper: ShapeBorderClipper(shape: Radii.pillShape),
                    child: Stack(
                      children: [
                        // 描边画在裁切内：外侧一半被裁掉，正好留下 0.8px 的内描边。
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: Radii.pillShape.copyWith(
                                  side: BorderSide(
                                    color: borderColor,
                                    width: 1.6,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.running && !_disableAnimations)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ChronographSheenPainter(
                                    animation: _sheen,
                                    color: foreground,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!_disableAnimations)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ChampagneSweepPainter(
                                    animation: _celebrate,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 1,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    foreground.withValues(alpha: 0),
                                    foreground.withValues(alpha: 0.34),
                                    foreground.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Row(
                            children: [
                              if (leadWidth > 0.01)
                                SizedBox(
                                  width: leadWidth,
                                  child: ClipRect(
                                    child: OverflowBox(
                                      alignment: Alignment.centerLeft,
                                      minWidth: leadFull,
                                      maxWidth: leadFull,
                                      minHeight: 0,
                                      maxHeight: _height,
                                      child: Opacity(
                                        opacity: ((t - 0.35) / 0.65).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                        child: _ChronographLead(
                                          timer: widget.timer,
                                          color: foreground,
                                          dotColor: dotColor,
                                          running: widget.running,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              SizedBox(
                                width: primaryWidth,
                                child: Semantics(
                                  button: true,
                                  enabled: !disabled,
                                  label: widget.label,
                                  onTap: widget.onPrimary,
                                  excludeSemantics: true,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: disabled
                                        ? null
                                        : (_) {
                                            HapticFeedback.mediumImpact();
                                            _setPressed(true);
                                          },
                                    onTapUp: disabled
                                        ? null
                                        : (_) => _setPressed(false),
                                    onTapCancel: disabled
                                        ? null
                                        : () => _setPressed(false),
                                    onTap: disabled ? null : widget.onPrimary,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        Opacity(
                                          opacity: idleOpacity,
                                          child: _idleContent(foreground),
                                        ),
                                        if (showActive)
                                          Opacity(
                                            opacity: activeOpacity,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  widget.running
                                                      ? Icons.pause_rounded
                                                      : Icons
                                                            .play_arrow_rounded,
                                                  size: 18,
                                                  color: foreground,
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  widget.running ? '暂停' : '继续',
                                                  maxLines: 1,
                                                  style: TextStyle(
                                                    color: foreground,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: keyWidth * t,
                                child: showActive
                                    ? Semantics(
                                        button: true,
                                        label: widget.finishLabel,
                                        onTap: widget.onFinish,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: widget.onFinish == null
                                              ? null
                                              : () {
                                                  _finishHaptic();
                                                  widget.onFinish?.call();
                                                },
                                          child: Opacity(
                                            opacity: activeOpacity,
                                            child: Center(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        widget.finishPositive
                                                            ? Icons
                                                                  .check_rounded
                                                            : Icons
                                                                  .close_rounded,
                                                        size: 17,
                                                        color: foreground,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        widget.finishLabel,
                                                        maxLines: 1,
                                                        style: TextStyle(
                                                          color: foreground,
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _idleContent(Color foreground) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.disabled
                  ? Icons.lock_outline_rounded
                  : Icons.play_arrow_rounded,
              size: 19,
              color: foreground,
            ),
            const SizedBox(width: 8),
            Text(
              widget.label,
              maxLines: 1,
              style: TextStyle(
                color: foreground,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(width: 12),
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              Container(
                width: 2,
                height: 2,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.44),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 运行态左侧读数：呼吸点 + 等宽实时计时，秒级刷新关在独立 `RepaintBoundary`。
class _ChronographLead extends StatefulWidget {
  const _ChronographLead({
    required this.timer,
    required this.color,
    required this.dotColor,
    required this.running,
  });

  final ActiveTimer? timer;
  final Color color;
  final Color dotColor;
  final bool running;

  @override
  State<_ChronographLead> createState() => _ChronographLeadState();
}

class _ChronographLeadState extends State<_ChronographLead> {
  Timer? _ticker;
  bool _tickerEnabled = true;
  late final ValueNotifier<String> _text = ValueNotifier(
    _clock(widget.timer?.elapsed ?? Duration.zero),
  );

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _ChronographLead oldWidget) {
    super.didUpdateWidget(oldWidget);
    _text.value = _clock(widget.timer?.elapsed ?? Duration.zero);
    _syncTicker();
  }

  void _syncTicker() {
    final needed = widget.running && _tickerEnabled;
    if (needed && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        final next = _clock(widget.timer?.elapsed ?? Duration.zero);
        if (_text.value != next) _text.value = next;
      });
    } else if (!needed) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _text.dispose();
    super.dispose();
  }

  String _clock(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(width: 14),
        _LiveStatusDot(color: widget.dotColor, pulsing: widget.running),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: ValueListenableBuilder<String>(
              valueListenable: _text,
              builder: (context, value, _) => RepaintBoundary(
                child: Text(
                  value,
                  style: TextStyle(
                    color: widget.color,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
      ],
    );
  }
}

/// 达成瞬间的香槟金扫光：从左向右掠过整条胶囊。
class _ChampagneSweepPainter extends CustomPainter {
  _ChampagneSweepPainter({required this.animation}) : super(repaint: animation);

  static const Color _champagne = Color(0xFFE8C98A);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final bandWidth = size.width * 0.42;
    final left = -bandWidth + (size.width + bandWidth * 2) * t;
    final band = Rect.fromLTWH(left, 0, bandWidth, size.height);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            _champagne.withValues(alpha: 0),
            _champagne.withValues(alpha: 0.42),
            _champagne.withValues(alpha: 0),
          ],
        ).createShader(band),
    );
  }

  @override
  bool shouldRepaint(_ChampagneSweepPainter old) => old.animation != animation;
}

/// 沿胶囊边沿缓慢流动的微光扫边。
class _ChronographSheenPainter extends CustomPainter {
  _ChronographSheenPainter({required this.animation, required this.color})
    : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.8),
      Radius.circular(size.height / 2),
    );
    final angle = animation.value * 2 * math.pi;
    final shader = SweepGradient(
      startAngle: angle,
      endAngle: angle + 2 * math.pi,
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: 0),
        color.withValues(alpha: 0.55),
        color.withValues(alpha: 0),
        color.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.60, 0.80, 0.99, 1.0],
    ).createShader(rect);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(_ChronographSheenPainter old) =>
      old.animation != animation || old.color != color;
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
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _BentoMicroBadge(icon: Icons.schedule_outlined),
                const SizedBox(width: 7),
                Text(
                  '本月${context.unit.quantity}',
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
            const SizedBox(height: 8),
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
                        fontSize: 24,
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
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.text3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ProgressBar(ratio: progress, color: colors.primary, height: 4),
            const SizedBox(height: 5),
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
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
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
                const SizedBox(width: 7),
                Text(
                  kHoursOnly ? '本月出勤' : '本月工资',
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
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (!kHoursOnly) ...[
                  Text(
                    '¥',
                    style: TextStyle(
                      color: colors.text2,
                      fontSize: 13.5,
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
                              fontSize: 24,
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
                              fontSize: 24,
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
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.text3,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 7),
            ProgressBar(ratio: ratio, color: colors.income, height: 4),
            const SizedBox(height: 5),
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
