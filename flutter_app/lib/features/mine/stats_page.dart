import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../../ui/widgets.dart';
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
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
                    disableAnimations:
                        MediaQuery.maybeDisableAnimationsOf(context) ?? false,
                  ),
                  switchInCurve: Curves2.linear,
                  switchOutCurve: Curves2.linear,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previousChildren, ?currentChild],
                  ),
                  // 旧卡先退、新卡后进，配合水平位移表达年份方向；
                  // 用 drive(CurveTween) 避免每次重建泄漏 CurvedAnimation 监听器。
                  transitionBuilder: (child, animation) {
                    final disable =
                        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
                    if (disable) return child;
                    final isCurrent =
                        child.key == ValueKey('stats-year-card-$_year');
                    final fade = animation.drive(
                      CurveTween(
                        curve: const Interval(0.50, 1.0, curve: Curves2.out),
                      ),
                    );
                    final offsetSign = isCurrent ? _yearDir : -_yearDir;
                    final slide = Tween<Offset>(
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
                      balance: monthLedger.summary.balance,
                      budgetTargets: budgetTargets,
                      effectiveHourlyRate: effectiveHourlyRate,
                      onOpenBudget: () => showBudgetPanel(context),
                    ),
                  ),
                ],
                const SizedBox(height: Gaps.cardGap),
                // 首进错峰最后一档：趋势卡随区块顺序最晚落位。
                RevealOnMount(
                  delay: Timings.base,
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
                            Text(
                              '每月${context.unit.quantity}趋势',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.text,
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
                            Text(
                              '按工作构成（$_year 年）',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.text,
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
                        Row(
                          children: [
                            Icon(
                              Icons.bar_chart_rounded,
                              color: colors.income,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '每月收支对比',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: colors.text,
                              ),
                            ),
                            const Spacer(),
                            if (hasLedgerData) ...[
                              _Legend(color: colors.income, label: '收入'),
                              const SizedBox(width: Gaps.md),
                              _Legend(color: colors.expense, label: '支出'),
                            ],
                          ],
                        ),
                        const SizedBox(height: Gaps.md),
                        if (hasLedgerData)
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
                            selectedIndex: ledgerTrend.indexWhere(
                              (point) => point.yearMonth == categoryMonth,
                            ),
                            onSelected: (index) {
                              if (index < 0 || index >= ledgerTrend.length) {
                                return;
                              }
                              ref
                                  .read(selectedMonthProvider.notifier)
                                  .setMonth(ledgerTrend[index].yearMonth);
                            },
                          )
                        else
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
                        Row(
                          children: [
                            Icon(
                              Icons.donut_large_rounded,
                              color: _categoryType == LedgerType.expense
                                  ? colors.expense
                                  : colors.income,
                              size: 16,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Pressable(
                                    onTap: () {
                                      final next = shiftMonth(
                                        categoryMonth,
                                        -1,
                                      );
                                      final nextParsed = parseMonthKey(next);
                                      if (nextParsed == null) return;
                                      setState(
                                        () => _year = nextParsed.year
                                            .clamp(_minYear, _maxYear)
                                            .toInt(),
                                      );
                                      ref
                                          .read(selectedMonthProvider.notifier)
                                          .setMonth(next);
                                    },
                                    shape: Radii.pillShape,
                                    pressedScale: 0.88,
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.chevron_left_rounded,
                                        size: 17,
                                        color: colors.text2,
                                      ),
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      '${parseMonthKey(categoryMonth)?.month ?? 1}月 '
                                      '${_categoryType == LedgerType.expense ? '支出' : '收入'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: colors.text,
                                      ),
                                    ),
                                  ),
                                  Pressable(
                                    onTap: () {
                                      final next = shiftMonth(categoryMonth, 1);
                                      final nextParsed = parseMonthKey(next);
                                      if (nextParsed == null) return;
                                      setState(
                                        () => _year = nextParsed.year
                                            .clamp(_minYear, _maxYear)
                                            .toInt(),
                                      );
                                      ref
                                          .read(selectedMonthProvider.notifier)
                                          .setMonth(next);
                                    },
                                    shape: Radii.pillShape,
                                    pressedScale: 0.88,
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.chevron_right_rounded,
                                        size: 17,
                                        color: colors.text2,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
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
                              final donutSize = math.min(
                                138.0,
                                constraints.maxWidth * 0.40,
                              );
                              return Row(
                                children: [
                                  DonutChart(
                                    size: donutSize,
                                    values: [
                                      for (final row in categories) row.total,
                                    ],
                                    colors: [
                                      for (
                                        var i = 0;
                                        i < categories.length;
                                        i++
                                      )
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
                                    centerLabel:
                                        _categoryType == LedgerType.expense
                                        ? '总支出'
                                        : '总收入',
                                  ),
                                  const SizedBox(width: Gaps.lg),
                                  Expanded(
                                    child: Column(
                                      children: [
                                        for (
                                          var i = 0;
                                          i < categories.length;
                                          i++
                                        )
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
                                                            colors
                                                                .chart
                                                                .length],
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    categories[i].name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      color: colors.text,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  formatAmount(
                                                    categories[i].total,
                                                    withSymbol: true,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.text,
                                                    fontFeatures:
                                                        tabularFigures,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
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
    return Row(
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: colors.text,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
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
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              '${formatHoursValue(row.hours)}$unitName'
              '${!kHoursOnly && row.pay > 0 ? ' · ${formatAmount(row.pay, withSymbol: true)}' : ''}',
              maxLines: 1,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.text,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ),
      ],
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
    return SizedBox(
      height: 7,
      child: Row(
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            if (values[i] > 0)
              Expanded(
                flex: math.max(1, (values[i] / total * 1000).round()),
                child: Container(
                  decoration: BoxDecoration(
                    color: colors[i % colors.length],
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
          ],
        ],
      ),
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
      width: 118,
      child: Segmented<LedgerType>(
        values: const [LedgerType.expense, LedgerType.income],
        selected: value,
        labelOf: (type) => type == LedgerType.expense ? '支出' : '收入',
        onChanged: onChanged,
      ),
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
    Widget step(IconData icon, String label, int delta) {
      return Semantics(
        button: true,
        label: label,
        onTap: () => onShift(delta),
        excludeSemantics: true,
        child: Pressable(
          onTap: () => onShift(delta),
          shape: Radii.pillShape,
          pressedScale: 0.92,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 18, color: colors.text2),
          ),
        ),
      );
    }

    return HeaderGlassSurface(
      height: 44,
      radius: Radii.pill,
      bright: true,
      interactive: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(Icons.chevron_left_rounded, '上一年', -1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedSwitcher(
              duration: motionDuration(
                Timings.fast,
                disableAnimations: disable,
              ),
              switchInCurve: Curves2.out,
              switchOutCurve: Curves2.out,
              child: Text(
                '$year 年',
                key: ValueKey(year),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
          ),
          step(Icons.chevron_right_rounded, '下一年', 1),
        ],
      ),
    );
  }
}

class _YearMetric extends StatelessWidget {
  const _YearMetric({
    required this.label,
    required this.numericValue,
    required this.formatter,
    required this.unit,
    required this.color,
    this.dotColor,
    this.labelColor,
    this.compact = false,
  });

  final String label;
  final num numericValue;
  final String Function(num value) formatter;
  final String unit;
  final Color color;
  final Color? dotColor;
  final Color? labelColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: labelColor ?? colors.text3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedNumericText(
                    value: numericValue,
                    formatter: formatter,
                    style: TextStyle(
                      fontSize: compact ? 16 : 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: color,
                    ),
                  ),
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: 2),
                Text(unit, style: TextStyle(fontSize: 11, color: colors.text3)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 年度收支条：轻量呈现在成就卡下方，全年收入 / 支出 / 净结余一排并列。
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
          Row(
            children: [
              _YearMetric(
                label: '全年收入',
                dotColor: colors.income,
                numericValue: summary.totalIncome,
                formatter: (v) => formatAmount(v.toDouble(), withSymbol: true),
                unit: '',
                color: colors.text,
                labelColor: colors.text3,
                compact: true,
              ),
              const SizedBox(width: 8),
              _YearMetric(
                label: '全年支出',
                dotColor: colors.expense,
                numericValue: summary.totalExpense,
                formatter: (v) => formatAmount(v.toDouble(), withSymbol: true),
                unit: '',
                color: colors.text,
                labelColor: colors.text3,
                compact: true,
              ),
              const SizedBox(width: 8),
              _YearMetric(
                label: '年度净结余',
                dotColor: colors.primary,
                numericValue: summary.totalIncome - summary.totalExpense,
                formatter: (v) => formatAmount(v.toDouble(), withSymbol: true),
                unit: '',
                color: summary.totalIncome >= summary.totalExpense
                    ? colors.text
                    : colors.expense,
                labelColor: colors.text3,
                compact: true,
              ),
            ],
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
                  color: colors.isDark
                      ? colors.block
                      : const Color(0xFFF1F3F7),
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
String? _buildMoodReflection(List<LedgerEntry> entries, String yearMonth) {
  final prefix = '$yearMonth-';
  var count = 0;
  var totalAmount = 0.0;
  var joyfulAmount = 0.0;
  var regretAmount = 0.0;
  for (final entry in entries) {
    if (entry.type != LedgerType.expense) continue;
    if (!entry.date.startsWith(prefix)) continue;
    final mood = entry.mood;
    if (mood == null) continue;
    count += 1;
    totalAmount += entry.amount;
    if (mood == ExpenseMood.joyful) joyfulAmount += entry.amount;
    if (mood == ExpenseMood.regret) regretAmount += entry.amount;
  }
  if (count == 0 || totalAmount <= 0) return null;
  final joyfulPct = ((joyfulAmount / totalAmount) * 100).round().clamp(0, 100);
  final regretPct = ((regretAmount / totalAmount) * 100).round().clamp(0, 100);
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
    final isEmptyAll = !hasWish && earned <= 0 && expense <= 0;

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
              child: Icon(
                Icons.flag_outlined,
                size: 18,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$monthLabel 变现对照',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '记录${context.unit.quantity}或设定心愿目标，直观跟踪达成进度',
                    maxLines: 2,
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
    final wishRatio = wishAmount <= 0 ? 0.0 : (earned / wishAmount).clamp(0.0, 1.0);
    final wishPercent = (wishRatio * 100).round().clamp(0, 100);
    final wishRemaining = (wishAmount - earned).clamp(0.0, double.infinity);
    final wishHoursLeft = effectiveHourlyRate > 0
        ? wishRemaining / effectiveHourlyRate
        : null;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '本月变现对照',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              const Spacer(),
              Text(
                monthLabel,
                style: TextStyle(fontSize: 12, color: colors.text3),
              ),
            ],
          ),
          const SizedBox(height: Gaps.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _NarrativeMetric(
                  label: '应得工资',
                  value: formatAmount(earned, withSymbol: true),
                  detail: pending > 0
                      ? '已结算 ${formatAmount(settled, withSymbol: true)}'
                      : (earned > 0 ? '已全部结算' : '暂未记录工资'),
                  emphasize: true,
                ),
              ),
              const SizedBox(width: Gaps.md),
              Expanded(
                child: _NarrativeMetric(
                  label: '本月结余',
                  value: formatAmount(balance, withSymbol: true),
                  detail: '支出 ${formatAmount(expense, withSymbol: true)}',
                  emphasize: false,
                  negative: balance < 0,
                ),
              ),
            ],
          ),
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
                    Row(
                      children: [
                        Icon(
                          Icons.flag_outlined,
                          size: 14,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '本月心愿 · $wishName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.text,
                            ),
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
                    ProgressBar(
                      ratio: wishRatio,
                      color: wishRemaining <= 0 ? colors.income : colors.primary,
                      height: 6,
                    ),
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
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: Text(
                      '设心愿 ›',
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
