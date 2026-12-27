import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../data/stats.dart';
import '../../state/app_controller.dart';
import '../../ui/pinned_header.dart';
import '../../ui/prism_widgets.dart';
import '../charts/charts.dart';
import '../work/budget_panel.dart';
import 'year_achievement_card.dart';

/// 统计页：可作为一级 Tab（onBack == null）或二级页面（onBack != null）。
class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  static const int _minYear = minSupportedYear;
  static const int _maxYear = maxSupportedYear;

  late int _year;

  /// 最近一次切年的方向（+1 下一年 / -1 上一年 / 0 初次渲染），
  /// 供成就卡的左右方向过渡使用。
  int _yearDir = 0;
  LedgerType _categoryType = LedgerType.expense;

  @override
  void initState() {
    super.initState();
    _year =
        parseMonthKey(ref.read(selectedMonthProvider))?.year ??
        DateTime.now().year;
  }

  void _shiftYear(int delta) {
    final next = (_year + delta).clamp(_minYear, _maxYear).toInt();
    if (next == _year) return;
    setState(() {
      _yearDir = delta.sign;
      _year = next;
    });
    // 年份是整页的上下文：变现对照、分类与预算面板都跟随选中的年月，
    // 只改本页的 _year 会让它们停留在旧年份。
    final selected = parseMonthKey(ref.read(selectedMonthProvider));
    final month = selected?.month ?? DateTime.now().month;
    final target = '$next-${month.toString().padLeft(2, '0')}';
    if (target != ref.read(selectedMonthProvider)) {
      ref.read(selectedMonthProvider.notifier).setMonth(target);
    }
  }

  void _selectMonth(String month) {
    if (parseMonthKey(month) == null) return;
    ref.read(selectedMonthProvider.notifier).setMonth(month);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context);
    final yearStats = ref.watch(yearStatsProvider(_year));
    final entries = ref.watch(entriesProvider);
    final hoursTrend = yearStats.hoursTrend;
    final ledgerTrend = yearStats.ledgerTrend;
    final summary = yearStats.summary;
    final workBreakdown = yearStats.workBreakdown;
    final hasHoursData = hoursTrend.any((point) => point.hours > 0);
    final hasLedgerData = ledgerTrend.any(
      (point) => point.income > 0 || point.expense > 0,
    );
    final selectedMonth = ref.watch(selectedMonthProvider);
    ref.listen<String>(selectedMonthProvider, (previous, next) {
      final parsed = parseMonthKey(next);
      if (parsed != null && parsed.year != _year) {
        setState(() {
          _yearDir = (parsed.year - _year).sign;
          _year = parsed.year.clamp(_minYear, _maxYear).toInt();
        });
      }
    });
    final categoryMonth =
        '$_year-${(parseMonthKey(selectedMonth)?.month ?? DateTime.now().month).toString().padLeft(2, '0')}';
    final cashFlowIndex = ledgerTrend.indexWhere(
      (point) => point.yearMonth == categoryMonth,
    );
    final allCategories = getMonthCategoryTotals(entries, categoryMonth);
    final categories = allCategories
        .where((row) => row.type == _categoryType)
        .toList();
    final categoryTotal = categories.fold<double>(
      0,
      (sum, row) => sum + row.total,
    );
    final isSubpage = widget.onBack != null;
    final monthWork = ref.watch(currentMonthWorkViewDataProvider);
    final monthWorkSummary = ref.watch(currentMonthWorkSummaryProvider);
    final monthLedger = ref.watch(currentMonthLedgerViewDataProvider);
    final budgetTargets = ref.watch(budgetTargetsProvider);
    final workProfiles = ref.watch(workProfilesProvider);
    final defaultWork =
        getWorkById(workProfiles, defaultWorkId) ??
        (workProfiles.isEmpty ? null : workProfiles.first);
    final effectiveHourlyRate =
        monthWorkSummary.totalHours > 0 && monthWork.monthPay > 0
        ? monthWork.monthPay / monthWorkSummary.totalHours
        : (defaultWork?.hourlyRate ?? 0.0);
    final moodReflection = _buildMoodReflection(entries, categoryMonth);
    final headerHeight = isSubpage
        ? PinnedSubHeader.contentTopPadding(context)
        : PinnedHeader.contentTopPadding(context);

    final body = LiquidBackdropScaffold(
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.only(
          top: headerHeight,
          bottom: isSubpage ? 28 : pageBottomInset(context),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isSubpage) ...[
                  Align(
                    alignment: Alignment.center,
                    child: _YearSwitchPill(year: _year, onShift: _shiftYear),
                  ),
                  const SizedBox(height: Gaps.md),
                ],
                // 外层 key 恒定 → 测试永远只找到一个节点；内层按年份
                // 换 key → 切年时才会触发方向过渡。
                AnimatedSwitcher(
                  key: const ValueKey('stats-year-hero'),
                  duration: motionDuration(
                    Timings.base,
                    disableAnimations: disable,
                  ),
                  switchInCurve: Curves2.linear,
                  switchOutCurve: Curves2.linear,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (final previous in previousChildren)
                        ExcludeSemantics(child: IgnorePointer(child: previous)),
                      ?currentChild,
                    ],
                  ),
                  // 旧卡先退、新卡后进，配合水平位移表达年份方向；
                  // 用 drive(CurveTween) 避免每次重建泄漏 CurvedAnimation 监听器。
                  transitionBuilder: (child, animation) {
                    if (disable) return child;
                    final isCurrent =
                        child.key == ValueKey('stats-year-card-$_year');
                    final fade = animation.drive(
                      CurveTween(
                        curve: const Interval(0.50, 1.0, curve: Curves2.out),
                      ),
                    );
                    final offsetSign = isCurrent ? _yearDir : -_yearDir;
                    final slide =
                        Tween<Offset>(
                          begin: Offset(0.08 * offsetSign, 0),
                          end: Offset.zero,
                        ).animate(
                          animation.drive(
                            CurveTween(curve: LiquidSprings.snappyCurve),
                          ),
                        );
                    return FadeTransition(
                      opacity: fade,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: YearAchievementCard(
                    key: ValueKey('stats-year-card-$_year'),
                    year: _year,
                  ),
                ),
                const SizedBox(height: Gaps.cardGap),
                RevealOnMount(
                  delay: Timings.instant,
                  child: GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.show_chart_rounded,
                              color: colors.primary,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '每月${context.unit.quantity}趋势',
                                style: TextStyle(
                                  fontSize: TypeScale.title,
                                  fontWeight: FontWeight.w600,
                                  color: colors.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gaps.md),
                        if (hasHoursData)
                          TrendChart(
                            values: [
                              for (final point in hoursTrend) point.hours,
                            ],
                            labels: [
                              for (final point in hoursTrend)
                                '${int.parse(point.yearMonth.split('-')[1])}',
                            ],
                            color: colors.primary,
                            semanticLabel: '全年${context.unit.quantity}趋势',
                            seriesName: context.unit.quantity,
                            valueFormatter: (value) =>
                                '${formatHoursValue(value)} ${context.unit.short}',
                          )
                        else
                          _ChartEmptyHint(
                            icon: Icons.auto_graph_rounded,
                            title: '还没有${context.unit.quantity}趋势',
                            detail: '记录${context.unit.quantity}后，这里会显示全年走势。',
                            color: colors.primary,
                          ),
                      ],
                    ),
                  ),
                ),
                if (!kHoursOnly) ...[
                  const SizedBox(height: Gaps.cardGap),
                  RevealOnMount(
                    delay: Timings.instant,
                    child: _YearLedgerStrip(year: _year, summary: summary),
                  ),
                ],
                if (!kHoursOnly) ...[
                  const SizedBox(height: Gaps.cardGap),
                  RevealOnMount(
                    delay: Timings.micro,
                    child: _MonthNarrativeCard(
                      monthLabel: formatMonthLabel(selectedMonth),
                      earned: monthWork.monthPay,
                      settled: monthWork.settlement.settled,
                      pending: monthWork.settlement.pending,
                      expense: monthLedger.summary.expense,
                      income: monthLedger.summary.income,
                      balance: monthLedger.summary.balance,
                      budgetTargets: budgetTargets,
                      effectiveHourlyRate: effectiveHourlyRate,
                      onOpenBudget: () => showBudgetPanel(context),
                    ),
                  ),
                ],
                if (workBreakdown.isNotEmpty) ...[
                  const SizedBox(height: Gaps.cardGap),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.pie_chart_outline_rounded,
                              color: colors.chart[1],
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '按工作构成（$_year 年）',
                                style: TextStyle(
                                  fontSize: TypeScale.title,
                                  fontWeight: FontWeight.w600,
                                  color: colors.text,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gaps.md),
                        _StackedShareBar(
                          values: [for (final row in workBreakdown) row.hours],
                          colors: [
                            for (var i = 0; i < workBreakdown.length; i++)
                              colors.chart[i % colors.chart.length],
                          ],
                        ),
                        const SizedBox(height: 12),
                        for (var i = 0; i < workBreakdown.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Divider(
                                height: 1,
                                thickness: 0.6,
                                color: colors.divider,
                              ),
                            ),
                          _WorkBreakdownBar(
                            row: workBreakdown[i],
                            totalHours: summary.totalHours,
                            unitName: context.unit.short,
                            color: colors.chart[i % colors.chart.length],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (!kHoursOnly) ...[
                  const SizedBox(height: Gaps.cardGap),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          spacing: Gaps.sm,
                          overflowSpacing: Gaps.sm,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bar_chart_rounded,
                                  color: colors.text2,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '每月收支对比',
                                  style: TextStyle(
                                    fontSize: TypeScale.title,
                                    fontWeight: FontWeight.w600,
                                    color: colors.text,
                                  ),
                                ),
                              ],
                            ),
                            if (hasLedgerData)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _Legend(color: colors.income, label: '收入'),
                                  const SizedBox(width: Gaps.md),
                                  _Legend(color: colors.expense, label: '支出'),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: Gaps.md),
                        if (hasLedgerData) ...[
                          if (cashFlowIndex >= 0) ...[
                            _MonthlyCashFlowReadout(
                              point: ledgerTrend[cashFlowIndex],
                            ),
                            const SizedBox(height: Gaps.md),
                          ],
                          BarPairChart(
                            labels: [
                              for (final point in ledgerTrend)
                                '${int.parse(point.yearMonth.split('-')[1])}',
                            ],
                            seriesA: [for (final p in ledgerTrend) p.income],
                            seriesB: [for (final p in ledgerTrend) p.expense],
                            colorA: colors.income,
                            colorB: colors.expense,
                            valueFormatter: formatAmount,
                            semanticLabel: '每月收入与支出',
                            seriesAName: '收入',
                            seriesBName: '支出',
                            selectedIndex: cashFlowIndex < 0
                                ? null
                                : cashFlowIndex,
                            onSelected: (index) {
                              if (index < 0 || index >= ledgerTrend.length) {
                                return;
                              }
                              _selectMonth(ledgerTrend[index].yearMonth);
                            },
                          ),
                        ] else
                          _ChartEmptyHint(
                            icon: Icons.bar_chart_rounded,
                            title: '还没有收支数据',
                            detail: '记一笔收支后，这里会显示月度对比。',
                            color: colors.income,
                          ),
                        if (moodReflection != null) ...[
                          const SizedBox(height: Gaps.md),
                          Divider(
                            height: 1,
                            thickness: 0.5,
                            color: colors.divider,
                          ),
                          const SizedBox(height: Gaps.sm),
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: colors.income,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  moodReflection,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.text2,
                                    height: 1.45,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: Gaps.cardGap),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowBar(
                          alignment: MainAxisAlignment.spaceBetween,
                          overflowAlignment: OverflowBarAlignment.center,
                          spacing: Gaps.sm,
                          overflowSpacing: Gaps.xs,
                          children: [
                            _CategoryMonthSwitch(
                              month: categoryMonth,
                              onChanged: _selectMonth,
                            ),
                            _CategoryTypeToggle(
                              value: _categoryType,
                              onChanged: (value) =>
                                  setState(() => _categoryType = value),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gaps.md),
                        if (categories.isEmpty)
                          Text(
                            '该月还没有${_categoryType == LedgerType.expense ? '支出' : '收入'}记录',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.text3,
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final stacked =
                                  constraints.maxWidth <
                                      300 *
                                          MediaQuery.textScalerOf(context)
                                              .scale(13) /
                                          13 ||
                                  formatAmount(categoryTotal).length > 10;
                              final donutSize = math.min(
                                138.0,
                                constraints.maxWidth * (stacked ? 0.65 : 0.40),
                              );
                              final donut = DonutChart(
                                size: donutSize,
                                values: [
                                  for (final row in categories) row.total,
                                ],
                                colors: [
                                  for (var i = 0; i < categories.length; i++)
                                    colors.chart[i % colors.chart.length],
                                ],
                                labels: [
                                  for (final row in categories) row.name,
                                ],
                                semanticLabel:
                                    '${formatMonthLabel(categoryMonth)} '
                                    '${_categoryType == LedgerType.expense ? '支出' : '收入'}分类占比',
                                centerValue: formatAmount(
                                  categoryTotal,
                                  withSymbol: true,
                                ),
                                centerLabel: _categoryType == LedgerType.expense
                                    ? '总支出'
                                    : '总收入',
                              );
                              final legend = Column(
                                children: [
                                  for (var i = 0; i < categories.length; i++)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 3.5,
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color:
                                                  colors.chart[i %
                                                      colors.chart.length],
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              categories[i].name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: colors.text,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: Gaps.xs),
                                          Expanded(
                                            flex: 2,
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: Alignment.centerRight,
                                              child: Text(
                                                formatAmount(
                                                  categories[i].total,
                                                  withSymbol: true,
                                                ),
                                                style: TextStyle(
                                                  fontSize: TypeScale.label,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.text,
                                                  fontFeatures: tabularFigures,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                              if (stacked) {
                                return Column(
                                  children: [
                                    donut,
                                    const SizedBox(height: Gaps.md),
                                    legend,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  donut,
                                  const SizedBox(width: Gaps.lg),
                                  Expanded(child: legend),
                                ],
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      overlays: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: isSubpage
              ? PinnedSubHeader(title: '年度统计', onBack: widget.onBack!)
              : PinnedHeader(
                  title: '统计',
                  actions: [_YearSwitchPill(year: _year, onShift: _shiftYear)],
                ),
        ),
      ],
    );
    if (isSubpage) {
      return Scaffold(
        backgroundColor: colors.page,
        body: AppPageBackground(child: body),
      );
    }
    return body;
  }
}

class _WorkBreakdownBar extends StatelessWidget {
  const _WorkBreakdownBar({
    required this.row,
    required this.totalHours,
    required this.unitName,
    required this.color,
  });

  final WorkBreakdownRow row;
  final double totalHours;
  final String unitName;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ratio = totalHours <= 0
        ? 0.0
        : (row.hours / totalHours).clamp(0.0, 1.0);
    final percent = (ratio * 100).round();
    final detail =
        '${formatHoursValue(row.hours)}$unitName'
        '${!kHoursOnly && row.pay > 0 ? ' · ${formatAmount(row.pay, withSymbol: true)}' : ''}';
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              Expanded(
                child: Text(
                  row.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: TypeScale.label,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6.5,
                  vertical: 2,
                ),
                decoration: ShapeDecoration(
                  color: colors.block,
                  shape: Radii.shape(6),
                ),
                child: Text(
                  '$percent%',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.text2,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: Gaps.lg, top: Gaps.xs),
            child: Text(
              detail,
              style: TextStyle(
                fontSize: TypeScale.label,
                fontWeight: FontWeight.w600,
                color: colors.text2,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 整段工作构成比例条：直观呈现年度各工作的工时占比。
class _StackedShareBar extends StatelessWidget {
  const _StackedShareBar({required this.values, required this.colors});

  final List<double> values;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) {
      return Container(
        height: 7,
        decoration: BoxDecoration(
          color: context.colors.block,
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }
    // prism 原生比例条：分段按整数百分比弹簧过渡。
    return pu.ProportionBar(
      segments: [
        for (var i = 0; i < values.length; i++)
          (
            value: (values[i] / total * 100).round(),
            color: colors[i % colors.length],
          ),
      ],
    );
  }
}

class _CategoryTypeToggle extends StatelessWidget {
  const _CategoryTypeToggle({required this.value, required this.onChanged});

  final LedgerType value;
  final ValueChanged<LedgerType> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: math.max(
        118.0,
        MediaQuery.textScalerOf(context).scale(13) * 4 + 40,
      ),
      child: Segmented<LedgerType>(
        values: const [LedgerType.expense, LedgerType.income],
        selected: value,
        labelOf: (type) => type == LedgerType.expense ? '支出' : '收入',
        onChanged: onChanged,
      ),
    );
  }
}

class _DateStep extends StatelessWidget {
  const _DateStep({
    required this.label,
    required this.next,
    required this.onTap,
  });

  final String label;
  final bool next;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        shape: Radii.pillShape,
        pressedScale: 0.92,
        child: SizedBox.square(
          dimension: 44,
          child: Icon(
            next ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
            size: 18,
            color: onTap == null ? context.colors.text3 : context.colors.text2,
          ),
        ),
      ),
    );
  }
}

class _CategoryMonthSwitch extends StatelessWidget {
  const _CategoryMonthSwitch({required this.month, required this.onChanged});

  final String month;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final previous = shiftMonth(month, -1);
    final next = shiftMonth(month, 1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DateStep(
          label: '上个月',
          next: false,
          onTap: parseMonthKey(previous) == null
              ? null
              : () => onChanged(previous),
        ),
        Flexible(
          child: Semantics(
            liveRegion: true,
            child: Text(
              formatMonthLabel(month),
              style: TextStyle(
                fontSize: TypeScale.title,
                fontWeight: FontWeight.w600,
                color: context.colors.text,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ),
        _DateStep(
          label: '下个月',
          next: true,
          onTap: parseMonthKey(next) == null ? null : () => onChanged(next),
        ),
      ],
    );
  }
}

class _YearSwitchPill extends StatelessWidget {
  const _YearSwitchPill({required this.year, required this.onShift});

  final int year;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return HeaderGlassSurface(
      height: 44,
      radius: Radii.pill,
      bright: true,
      interactive: true,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DateStep(
            label: '上一年',
            next: false,
            onTap: year > minSupportedYear ? () => onShift(-1) : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Semantics(
              liveRegion: true,
              label: '$year 年',
              excludeSemantics: true,
              child: AnimatedSwitcher(
                duration: motionDuration(
                  Timings.fast,
                  disableAnimations: disable,
                ),
                switchInCurve: Curves2.out,
                switchOutCurve: Curves2.out,
                child: ConstrainedBox(
                  key: ValueKey(year),
                  constraints: const BoxConstraints(maxWidth: 100),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$year 年',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _DateStep(
            label: '下一年',
            next: true,
            onTap: year < maxSupportedYear ? () => onShift(1) : null,
          ),
        ],
      ),
    );
  }
}

class _YearMetric extends StatelessWidget {
  const _YearMetric({
    required this.label,
    required this.amount,
    required this.color,
    required this.dotColor,
    required this.stacked,
  });

  final String label;
  final double amount;
  final Color color;
  final Color dotColor;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final caption = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: TypeScale.caption,
            color: context.colors.text2,
          ),
        ),
      ],
    );
    final value = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: stacked ? Alignment.centerRight : Alignment.centerLeft,
      child: AnimatedNumericText(
        value: amount,
        formatter: (v) => formatAmount(v.toDouble(), withSymbol: true),
        style: TextStyle(
          fontSize: TypeScale.body,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
    if (stacked) {
      return Row(
        children: [
          caption,
          const SizedBox(width: Gaps.sm),
          Expanded(child: value),
        ],
      );
    }
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          caption,
          const SizedBox(height: Gaps.xs),
          value,
        ],
      ),
    );
  }
}

/// 宽度不足或金额较长时，三列切成三行，不把金额挤成小字。
class _YearLedgerStrip extends StatelessWidget {
  const _YearLedgerStrip({required this.year, required this.summary});

  final int year;
  final YearSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$year 收支',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.text2,
            ),
          ),
          const SizedBox(height: Gaps.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final net = summary.totalIncome - summary.totalExpense;
              final amounts = [summary.totalIncome, summary.totalExpense, net];
              final stacked =
                  constraints.maxWidth <
                      MediaQuery.textScalerOf(context)
                              .scale(TypeScale.caption) *
                          23 ||
                  amounts.any(
                    (value) =>
                        formatAmount(value, withSymbol: true).length > 10,
                  );
              return Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                spacing: Gaps.sm,
                children: [
                  _YearMetric(
                    label: '全年收入',
                    amount: summary.totalIncome,
                    dotColor: colors.income,
                    color: colors.text,
                    stacked: stacked,
                  ),
                  _YearMetric(
                    label: '全年支出',
                    amount: summary.totalExpense,
                    dotColor: colors.expense,
                    color: colors.text,
                    stacked: stacked,
                  ),
                  _YearMetric(
                    label: '年度净结余',
                    amount: net,
                    dotColor: colors.primary,
                    color: net < 0 ? colors.expense : colors.text,
                    stacked: stacked,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MonthlyCashFlowReadout extends StatelessWidget {
  const _MonthlyCashFlowReadout({required this.point});

  final MonthLedgerPoint point;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: Gaps.md,
        vertical: Gaps.sm,
      ),
      decoration: ShapeDecoration(
        color: colors.block.withValues(alpha: 0.62),
        shape: Radii.shape(Radii.md),
      ),
      child: Wrap(
        spacing: Gaps.md,
        runSpacing: Gaps.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${parseMonthKey(point.yearMonth)?.month ?? point.yearMonth}月',
            style: TextStyle(
              color: colors.text,
              fontSize: TypeScale.caption,
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final (label, amount) in [
            ('收入', point.income),
            ('支出', point.expense),
          ])
            Text.rich(
              TextSpan(
                text: '$label ',
                children: [
                  TextSpan(
                    text: formatAmount(amount, withSymbol: true),
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              style: TextStyle(
                color: colors.text2,
                fontSize: TypeScale.caption,
                fontFeatures: tabularFigures,
              ),
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: colors.text2)),
      ],
    );
  }
}

class _ChartEmptyHint extends StatelessWidget {
  const _ChartEmptyHint({
    required this.icon,
    required this.title,
    required this.detail,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 116),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: ShapeDecoration(
                  color: colors.isDark ? colors.block : const Color(0xFFF1F3F7),
                  shape: Radii.shape(12),
                ),
                child: Icon(icon, size: 19, color: colors.text2),
              ),
              const SizedBox(height: 9),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: colors.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 当月消费心情复盘微语：无心情记录返回 null，克制零说教。
///
/// 百分比以当月**全部支出**为分母，文案「本月 X% 的花销」才名副其实；
/// 只算已标记心情的支出会把一杯咖啡放大成 100%。
String? _buildMoodReflection(List<LedgerEntry> entries, String yearMonth) {
  final prefix = '$yearMonth-';
  var count = 0;
  var totalExpense = 0.0;
  var joyfulAmount = 0.0;
  var regretAmount = 0.0;
  for (final entry in entries) {
    if (entry.type != LedgerType.expense) continue;
    if (!entry.date.startsWith(prefix)) continue;
    totalExpense += entry.amount;
    final mood = entry.mood;
    if (mood == null) continue;
    count += 1;
    if (mood == ExpenseMood.joyful) joyfulAmount += entry.amount;
    if (mood == ExpenseMood.regret) regretAmount += entry.amount;
  }
  if (count == 0 || totalExpense <= 0) return null;
  final joyfulPct = ((joyfulAmount / totalExpense) * 100).round().clamp(0, 100);
  final regretPct = ((regretAmount / totalExpense) * 100).round().clamp(0, 100);
  if (joyfulPct >= 50) {
    return '本月 $joyfulPct% 的花销标记为超满足';
  }
  if (regretPct >= 40) {
    return '本月有 $regretPct% 的花销标记为小后悔';
  }
  if (joyfulPct == 0 && regretPct == 0) {
    return '本月共标记 $count 笔消费心情，整体消费平稳';
  }
  return '本月共标记 $count 笔消费心情，其中 $joyfulPct% 为超满足';
}

/// 本月变现对照：应得 / 已结算工资 vs 支出 / 结余 + 「心愿锚点」进度与工时换算。
class _MonthNarrativeCard extends StatelessWidget {
  const _MonthNarrativeCard({
    required this.monthLabel,
    required this.earned,
    required this.settled,
    required this.pending,
    required this.expense,
    required this.income,
    required this.balance,
    required this.budgetTargets,
    required this.effectiveHourlyRate,
    required this.onOpenBudget,
  });

  final String monthLabel;
  final double earned;
  final double settled;
  final double pending;
  final double expense;
  final double income;
  final double balance;
  final BudgetTargets budgetTargets;
  final double effectiveHourlyRate;
  final VoidCallback onOpenBudget;

  String _narrativeFor(MeasureUnit unit) {
    if (earned <= 0) {
      return '记录${unit.quantity}并设置${unit.rateName}后，这里会显示工资与支出的对照。';
    }
    if (expense <= 0) {
      return '本月还没有支出，工资全部留存。';
    }
    final coverage = (earned / expense * 100).round();
    if (coverage >= 100) {
      return '本月工资可覆盖支出 $coverage%。';
    }
    return '本月工资还差 ${100 - coverage}% 才能覆盖支出。';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasWish = budgetTargets.hasWish;
    final hasBudget =
        budgetTargets.monthlyExpenseBudget > 0 ||
        budgetTargets.monthlyIncomeGoal > 0;
    final isEmptyAll = !hasWish && !hasBudget && earned <= 0 && expense <= 0;

    // 空态且未设心愿：重排为紧凑优雅的轻引导卡，消除大片空白。
    if (isEmptyAll) {
      return GlassCard(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: ShapeDecoration(
                color: colors.primaryContainer,
                shape: Radii.shape(11),
              ),
              child: Icon(Icons.flag_outlined, size: 18, color: colors.primary),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$monthLabel 变现对照',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '记录${context.unit.quantity}或设定心愿目标，直观跟踪达成进度',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.text3,
                      height: 1.38,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Pressable(
              onTap: onOpenBudget,
              shape: Radii.pillShape,
              pressedScale: 0.94,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: ShapeDecoration(
                  color: colors.primaryContainer,
                  shape: Radii.pillShape,
                ),
                child: Text(
                  '设心愿',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final wishName = budgetTargets.wishName ?? '';
    final wishAmount = budgetTargets.wishAmount ?? 0;
    final wishRatio = wishAmount <= 0
        ? 0.0
        : (earned / wishAmount).clamp(0.0, 1.0);
    final wishPercent = (wishRatio * 100).round().clamp(0, 100);
    final wishRemaining = (wishAmount - earned).clamp(0.0, double.infinity);
    final wishHoursLeft = effectiveHourlyRate > 0
        ? wishRemaining / effectiveHourlyRate
        : null;

    return PrismTonalCard(
      padding: const EdgeInsets.all(16),
      tint: 1.15,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OverflowBar(
            spacing: Gaps.sm,
            overflowSpacing: Gaps.xs,
            alignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '本月变现对照',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              Text(
                monthLabel,
                style: TextStyle(fontSize: 12, color: colors.text3),
              ),
            ],
          ),
          const SizedBox(height: Gaps.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final income = formatAmount(earned, withSymbol: true);
              final remainder = formatAmount(balance, withSymbol: true);
              final stacked =
                  constraints.maxWidth <
                      20 *
                          MediaQuery.textScalerOf(context)
                              .scale(TypeScale.caption) ||
                  income.length > 11 ||
                  remainder.length > 11;
              final metrics = [
                _NarrativeMetric(
                  label: '应得工资',
                  value: income,
                  detail: pending > 0
                      ? '已结算 ${formatAmount(settled, withSymbol: true)}'
                      : (earned > 0 ? '已全部结算' : '暂未记录工资'),
                  emphasize: true,
                ),
                _NarrativeMetric(
                  label: '本月结余',
                  value: remainder,
                  detail: '支出 ${formatAmount(expense, withSymbol: true)}',
                  emphasize: false,
                  negative: balance < 0,
                ),
              ];
              return Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Gaps.md,
                children: [
                  for (final metric in metrics)
                    if (stacked) metric else Expanded(child: metric),
                ],
              );
            },
          ),
          if (hasBudget) ...[
            const SizedBox(height: Gaps.md),
            _BudgetGlance(
              expense: expense,
              income: income,
              targets: budgetTargets,
              onTap: onOpenBudget,
            ),
          ],
          if (hasWish) ...[
            const SizedBox(height: Gaps.md),
            Pressable(
              onTap: onOpenBudget,
              shape: Radii.shape(Radii.md),
              pressedScale: 0.985,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: ShapeDecoration(
                  color: colors.block.withValues(
                    alpha: colors.isDark ? 0.72 : 0.65,
                  ),
                  shape: Radii.shape(Radii.md).copyWith(
                    side: BorderSide(
                      color: colors.primary.withValues(alpha: 0.14),
                      width: 0.6,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: Gaps.sm,
                      overflowSpacing: Gaps.xs,
                      children: [
                        Text(
                          '本月心愿 · $wishName',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.text,
                          ),
                        ),
                        Text(
                          '${formatAmount(wishAmount, withSymbol: true)} · $wishPercent%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: wishRemaining <= 0
                                ? colors.income
                                : colors.primary,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    pu.LinearProgressIndicator(value: wishRatio, minHeight: 6),
                    const SizedBox(height: 6),
                    Text(
                      wishRemaining <= 0
                          ? '心愿「$wishName」目标已达成'
                          : wishHoursLeft != null
                          ? '距离「$wishName」还差约 ${wishHoursLeft.toStringAsFixed(1)} ${context.unit.name}'
                          : '距离「$wishName」还差 ${formatAmount(wishRemaining, withSymbol: true)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.text2,
                        height: 1.4,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: Gaps.md),
          Divider(height: 1, thickness: 0.5, color: colors.divider),
          const SizedBox(height: Gaps.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  _narrativeFor(context.unit),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.text2,
                    height: 1.5,
                  ),
                ),
              ),
              if (!hasWish) ...[
                const SizedBox(width: 8),
                Pressable(
                  onTap: onOpenBudget,
                  shape: Radii.pillShape,
                  pressedScale: 0.94,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: Gaps.sm),
                    child: Text(
                      '设心愿',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 预算与月目标执行进度：设置后在统计页直接看到用了多少、还差多少。
class _BudgetGlance extends StatelessWidget {
  const _BudgetGlance({
    required this.expense,
    required this.income,
    required this.targets,
    required this.onTap,
  });

  final double expense;
  final double income;
  final BudgetTargets targets;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final budget = targets.monthlyExpenseBudget;
    final goal = targets.monthlyIncomeGoal;
    return Pressable(
      onTap: onTap,
      shape: Radii.shape(Radii.md),
      pressedScale: 0.985,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
        decoration: ShapeDecoration(
          color: colors.card.withValues(alpha: colors.isDark ? 0.24 : 0.34),
          shape: Radii.shape(Radii.md).copyWith(
            side: BorderSide(
              color: colors.cardBorder.withValues(alpha: 0.7),
              width: 0.6,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (budget > 0)
              _BudgetGlanceRow(
                label: '支出预算',
                current: expense,
                target: budget,
                color: expense > budget ? colors.expense : colors.primary,
                overText: '已超预算',
                underText: '剩余',
              ),
            if (budget > 0 && goal > 0) const SizedBox(height: 10),
            if (goal > 0)
              _BudgetGlanceRow(
                label: '收入目标',
                current: income,
                target: goal,
                color: colors.income,
                overText: '已达成',
                underText: '还差',
                invert: true,
              ),
          ],
        ),
      ),
    );
  }
}

class _BudgetGlanceRow extends StatelessWidget {
  const _BudgetGlanceRow({
    required this.label,
    required this.current,
    required this.target,
    required this.color,
    required this.overText,
    required this.underText,
    this.invert = false,
  });

  final String label;
  final double current;
  final double target;
  final Color color;
  final String overText;
  final String underText;
  final bool invert;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ratio = target <= 0 ? 0.0 : current / target;
    final reached = invert ? ratio >= 1 : ratio > 1;
    final diff = (current - target).abs();
    final status = reached
        ? (invert ? '已达成' : '$overText ${formatAmount(diff, withSymbol: true)}')
        : '$underText ${formatAmount(diff, withSymbol: true)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.text,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: reached ? color : colors.text2,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        pu.LinearProgressIndicator(value: ratio.clamp(0.0, 1.0), minHeight: 5),
        const SizedBox(height: 4),
        Text(
          '${formatAmount(current, withSymbol: true)} / ${formatAmount(target, withSymbol: true)}',
          style: TextStyle(
            fontSize: 11,
            color: colors.text3,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _NarrativeMetric extends StatelessWidget {
  const _NarrativeMetric({
    required this.label,
    required this.value,
    required this.detail,
    required this.emphasize,
    this.negative = false,
  });

  final String label;
  final String value;
  final String detail;
  final bool emphasize;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: colors.text3)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 21,
              height: 1.1,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: negative ? colors.expense : colors.text,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          style: TextStyle(
            fontSize: 11.5,
            color: emphasize ? colors.text2 : colors.text3,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}
