import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/app_version.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/profiles.dart';
import '../../state/app_controller.dart';
import '../../ui/export_sheet.dart';
import '../../ui/month_picker.dart';
import '../../ui/page_route.dart';
import '../../ui/prism_scope.dart';
import '../../ui/prism_widgets.dart';
import '../ledger/category_manager.dart';
import '../work/budget_panel.dart';
import '../work/wage_panel.dart';
import 'about_page.dart';
import 'backup_page.dart';
import 'settings_page.dart';
import 'theme_page.dart';

/// 「我的」：月度总览 + 记工与账务 + 数据与安全 + 个性化与系统。
class MyView extends ConsumerWidget {
  const MyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedMonthProvider);
    final workProfiles = ref.watch(workProfilesProvider);
    final summary = ref.watch(currentMonthWorkSummaryProvider);
    final monthWork = ref.watch(currentMonthWorkViewDataProvider);
    final monthLedger = ref.watch(currentMonthLedgerViewDataProvider);
    final pay = monthWork.monthPay;
    final ledger = monthLedger.summary;
    final settlement = monthWork.settlement;
    final budget = ref.watch(budgetTargetsProvider);
    final defaultWork =
        getWorkById(workProfiles, defaultWorkId) ??
        (workProfiles.isEmpty ? null : workProfiles.first);
    final wageRatio = settlement.total <= 0
        ? 0.0
        : (settlement.settled / settlement.total).clamp(0.0, 1.0);

    return PrismCardGlassScope(
      enabled: false,
      child: PrismPageScaffold(
        title: '我的',
      body: PrismPageList(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: pu.ListInsets.of(context).margin,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RevealOnMount(
                  delay: Duration.zero,
                  child: PrismTonalCard(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    tint: 1.2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Pressable(
                              onTap: () async {
                                final picked = await showMonthPicker(
                                  context,
                                  initialMonth: month,
                                );
                                if (picked != null && context.mounted) {
                                  ref
                                      .read(selectedMonthProvider.notifier)
                                      .setMonth(picked);
                                }
                              },
                              shape: pu.AppShape.full,
                              pressedScale: 0.97,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: ShapeDecoration(
                                  color: context.colors.card.withValues(
                                    alpha: context.colors.isDark ? 0.72 : 0.8,
                                  ),
                                  shape: pu.AppShape.full.copyWith(
                                    side: BorderSide(
                                      color: context.colors.cardBorder,
                                      width: 0.7,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedMonthLabel(
                                      label: formatMonthLabel(month),
                                      style: pu.AppTextStyle.footnote.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    PrismGlyphOrIcon(
                                      Icons.unfold_more_rounded,
                                      size: 14,
                                      color: context.colors.text3,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '月度总览',
                              style: pu.AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(color: context.colors.text3),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final scale =
                                MediaQuery.textScalerOf(context).scale(14) / 14;
                            final compact =
                                constraints.maxWidth <
                                (kHoursOnly ? 200.0 : 285.0) * scale;
                            final metrics = <_MiniMetric>[
                              _MiniMetric(
                                label: context.unit.quantity,
                                value: formatHoursValue(summary.totalHours),
                                unit: context.unit.short,
                                emphasized: true,
                                compact: compact,
                              ),
                              if (!kHoursOnly) ...[
                                _MiniMetric(
                                  label: '工资',
                                  value: formatAmount(pay, withSymbol: true),
                                  compact: compact,
                                ),
                                _MiniMetric(
                                  label: '结余',
                                  value: formatAmount(
                                    ledger.balance,
                                    withSymbol: true,
                                  ),
                                  color: ledger.balance < 0
                                      ? context.colors.expense
                                      : null,
                                  compact: compact,
                                ),
                              ] else
                                _MiniMetric(
                                  label: '出勤天数',
                                  value: '${summary.workDays}',
                                  unit: '天',
                                  compact: compact,
                                ),
                            ];
                            if (compact) {
                              return Column(
                                children: [
                                  for (var i = 0; i < metrics.length; i++) ...[
                                    if (i > 0) const SizedBox(height: Gaps.sm),
                                    metrics[i],
                                  ],
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var i = 0; i < metrics.length; i++) ...[
                                  if (i > 0) const _MetricDivider(),
                                  metrics[i],
                                ],
                              ],
                            );
                          },
                        ),
                        if (!kHoursOnly) ...[
                          const SizedBox(height: 16),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                '工资结算 ${(wageRatio * 100).round()}%',
                                style: pu.AppTextStyle.footnote
                                    .of(context)
                                    .copyWith(color: context.colors.text2),
                              ),
                              Text(
                                '已结 ${formatAmount(settlement.settled, withSymbol: true)} · 待结 ${formatAmount(settlement.pending, withSymbol: true)}',
                                style: pu.AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color: context.colors.text3,
                                      fontFeatures: tabularFigures,
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          pu.LinearProgressIndicator(
                            value: wageRatio,
                            minHeight: 5,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SectionHeading(
                  title: context.unit.id == 'hours'
                      ? '记工与账务'
                      : '${context.unit.quantity}与账务',
                ),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: kHoursOnly
                          ? '工作类型管理'
                          : '工作与${context.unit.rateName}',
                      subtitle: kHoursOnly
                          ? '共 ${workProfiles.length} 项工作'
                          : defaultWork == null || defaultWork.hourlyRate <= 0
                          ? '配置默认${context.unit.rateName}'
                          : '${defaultWork.name} · ¥${formatRate(defaultWork.hourlyRate)}/${context.unit.rateShort}',
                      leading: const PrismIconBadge(
                        icon: Icons.work_outline_rounded,
                      ),
                      showChevron: true,
                      onTap: () => showWorkManager(context),
                    ),
                    if (!kHoursOnly) ...[
                      ListRow(
                        title: '工资结算明细',
                        subtitle: settlement.pending > 0
                            ? '待结 ${formatAmount(settlement.pending, withSymbol: true)}'
                            : settlement.total > 0
                            ? '全部工资已结清'
                            : '本月暂无应得工资',
                        leading: const PrismIconBadge(
                          icon: Icons.payments_outlined,
                        ),
                        showChevron: true,
                        onTap: () => showWagePanel(context, month),
                      ),
                      ListRow(
                        title: '预算与月目标',
                        subtitle: budget.monthlyExpenseBudget > 0
                            ? '支出已用 ${formatAmount(ledger.expense, withSymbol: true)} / ${formatAmount(budget.monthlyExpenseBudget, withSymbol: true)}'
                            : budget.monthlyIncomeGoal > 0
                            ? '收入目标 ${formatAmount(budget.monthlyIncomeGoal, withSymbol: true)}'
                            : budget.hasWish
                            ? '心愿 · ${budget.wishName}'
                            : '设置支出上限与本月心愿',
                        leading: const PrismIconBadge(
                          icon: Icons.track_changes_rounded,
                        ),
                        showChevron: true,
                        onTap: () => showBudgetPanel(context),
                      ),
                      ListRow(
                        title: '账目分类管理',
                        subtitle: '管理收支图标与分类',
                        leading: const PrismIconBadge(
                          icon: Icons.sell_outlined,
                        ),
                        showChevron: true,
                        onTap: () => showCategoryManager(context),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                const SectionHeading(title: '数据与安全'),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: '数据与备份',
                      subtitle: 'JSON 备份导出、恢复与自动快照',
                      leading: const PrismIconBadge(
                        icon: Icons.inventory_2_outlined,
                      ),
                      showChevron: true,
                      onTap: () => _openSubpage(
                        context,
                        (close) => BackupPage(onBack: close),
                      ),
                    ),
                    ListRow(
                      title: '导出月度报表',
                      subtitle: '生成 CSV 表格分享或归档',
                      leading: const PrismIconBadge(
                        icon: Icons.download_rounded,
                      ),
                      showChevron: true,
                      onTap: () => showExportSheet(
                        context,
                        month: month,
                        records: ref.read(recordsProvider),
                        entries: ref.read(entriesProvider),
                        includeLedger: !kHoursOnly,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const SectionHeading(title: '个性化与系统'),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: '主题与外观',
                      subtitle: '主题色彩、深色模式与字体缩放',
                      leading: const PrismIconBadge(
                        icon: Icons.palette_outlined,
                      ),
                      showChevron: true,
                      onTap: () => _openSubpage(
                        context,
                        (close) => ThemePage(onBack: close),
                      ),
                    ),
                    ListRow(
                      title: '使用设置',
                      subtitle: '计量单位、实时通知、动效与重置',
                      leading: const PrismIconBadge(icon: Icons.tune_rounded),
                      showChevron: true,
                      onTap: () => _openSubpage(
                        context,
                        (close) => SettingsPage(onBack: close),
                      ),
                    ),
                    ListRow(
                      title: '关于时页',
                      subtitle: '版本、存储机制与开源致谢',
                      leading: const PrismIconBadge(
                        icon: Icons.info_outline_rounded,
                      ),
                      showChevron: true,
                      onTap: () => _openSubpage(
                        context,
                        (close) => AboutPage(onBack: close),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Center(
                  child: Pressable(
                    onTap: () => _openSubpage(
                      context,
                      (close) => AboutPage(onBack: close),
                    ),
                    shape: pu.AppShape.full,
                    pressedScale: 0.97,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        '时页 TIMEPAGE · $kAppVersion · 数据完全本地保存',
                        style: pu.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: context.colors.text3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

void _openSubpage(
  BuildContext context,
  Widget Function(VoidCallback close) builder,
) {
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  if (PrismUiScope.availableOf(context)) {
    Navigator.of(context).push(
      pu.HomeRoute<void>(
        builder: (pageContext) =>
            builder(() => Navigator.of(pageContext).maybePop()),
      ),
    );
    return;
  }
  Navigator.of(context).push(
    AppCardPageRoute<void>(
      disableAnimations: disable,
      builder: (pageContext) =>
          builder(() => Navigator.of(pageContext).maybePop()),
    ),
  );
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 0.7,
      height: 42,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: context.colors.divider,
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.value,
    this.unit,
    this.color,
    this.emphasized = false,
    this.compact = false,
  });

  final String label;
  final String value;
  final String? unit;
  final Color? color;
  final bool emphasized;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: pu.AppTextStyle.caption1
          .of(context)
          .copyWith(color: scheme.onSurfaceVariant),
    );
    final valueWidget = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: compact ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            value,
            style:
                (emphasized ? pu.AppTextStyle.title1 : pu.AppTextStyle.title2)
                    .of(context, emphasized: true)
                    .copyWith(
                      color: color ?? scheme.onSurface,
                      fontFeatures: tabularFigures,
                    ),
          ),
          if (unit != null) ...[
            const SizedBox(width: 3),
            Text(
              unit!,
              style: pu.AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
    if (compact) {
      return Row(
        children: [
          Expanded(child: labelWidget),
          const SizedBox(width: Gaps.md),
          Flexible(child: valueWidget),
        ],
      );
    }
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [labelWidget, const SizedBox(height: 4), valueWidget],
      ),
    );
  }
}
