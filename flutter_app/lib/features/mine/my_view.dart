import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/app_version.dart';
import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/profiles.dart';
import '../../state/app_controller.dart';
import '../../ui/export_sheet.dart';
import '../../ui/month_picker.dart';
import '../../ui/page_route.dart';
import '../../ui/entity_icon.dart';
import '../../ui/pinned_header.dart';
import '../../ui/prism_scope.dart';
import '../../ui/widgets.dart';
import '../charts/charts.dart';
import '../ledger/category_manager.dart';
import '../work/budget_panel.dart';
import '../work/wage_panel.dart';
import 'about_page.dart';
import 'backup_page.dart';
import 'settings_page.dart';
import 'theme_page.dart';

/// 我的页：工作时薪、工资结算、预算与数据备份管理中心。
class MyView extends ConsumerWidget {
  const MyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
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

    final heroShape = Radii.shape(Radii.hero);
    return LiquidBackdropScaffold(
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.only(
          top: PinnedHeader.contentTopPadding(context),
          bottom: pageBottomInset(context),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 首进错峰第 1 档：月度总览大卡先落位。
                RevealOnMount(
                  delay: Duration.zero,
                  child: GlassCard(
                    radius: Radii.hero,
                    padding: EdgeInsets.zero,
                    child: ClipPath(
                      clipper: ShapeBorderClipper(shape: heroShape),
                      child: Stack(
                        children: [
                          Padding(
                            padding: EdgeInsets.zero,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    15,
                                    18,
                                    15,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          Pressable(
                                            onTap: () async {
                                              final picked =
                                                  await showMonthPicker(
                                                    context,
                                                    initialMonth: month,
                                                  );
                                              if (picked != null &&
                                                  context.mounted) {
                                                ref
                                                    .read(
                                                      selectedMonthProvider
                                                          .notifier,
                                                    )
                                                    .setMonth(picked);
                                              }
                                            },
                                            shape: Radii.pillShape,
                                            pressedScale: 0.96,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 11,
                                                    vertical: 5,
                                                  ),
                                              decoration: ShapeDecoration(
                                                color: colors.block,
                                                shape: Radii.pillShape,
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  AnimatedMonthLabel(
                                                    label: formatMonthLabel(
                                                      month,
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.text,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Icon(
                                                    Icons.unfold_more_rounded,
                                                    size: 14,
                                                    color: colors.text3,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '月度总览',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w500,
                                              letterSpacing: 0,
                                              color: colors.text3,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 15),
                                      IntrinsicHeight(
                                        child: Row(
                                          children: [
                                            _MiniMetric(
                                              label: context.unit.quantity,
                                              numericValue: summary.totalHours,
                                              formatter: (v) =>
                                                  formatHoursValue(
                                                    v.toDouble(),
                                                  ),
                                              unit: context.unit.short,
                                              color: colors.text,
                                              labelColor: colors.text3,
                                            ),
                                            if (!kHoursOnly) ...[
                                              Container(
                                                width: 0.7,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 3,
                                                    ),
                                                color: colors.divider,
                                              ),
                                              _MiniMetric(
                                                label: '工资',
                                                numericValue: pay,
                                                formatter: (v) => formatAmount(
                                                  v.toDouble(),
                                                  withSymbol: true,
                                                ),
                                                color: colors.text,
                                                labelColor: colors.text3,
                                              ),
                                              Container(
                                                width: 0.7,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 3,
                                                    ),
                                                color: colors.divider,
                                              ),
                                              _MiniMetric(
                                                label: '结余',
                                                numericValue: ledger.balance,
                                                formatter: (v) => formatAmount(
                                                  v.toDouble(),
                                                  withSymbol: true,
                                                ),
                                                color: ledger.balance >= 0
                                                    ? colors.text
                                                    : colors.expense,
                                                labelColor: colors.text3,
                                              ),
                                            ] else ...[
                                              Container(
                                                width: 0.7,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 3,
                                                    ),
                                                color: colors.divider,
                                              ),
                                              _MiniMetric(
                                                label: '出勤天数',
                                                numericValue: summary.workDays,
                                                formatter: (v) =>
                                                    '${v.round()}',
                                                unit: '天',
                                                color: colors.text,
                                                labelColor: colors.text3,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!kHoursOnly) ...[
                                  Divider(
                                    height: 1,
                                    thickness: 0.7,
                                    color: colors.divider,
                                  ),
                                  ColoredBox(
                                    color: colors.heroWell,
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        18,
                                        11,
                                        18,
                                        13,
                                      ),
                                      child: Column(
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                '${month == currentMonthKey() ? '本月' : '当月'}工资结算 ${(wageRatio * 100).round()}%',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w500,
                                                  color: colors.text2,
                                                  fontFeatures: tabularFigures,
                                                ),
                                              ),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 3,
                                                children: [
                                                  for (final part in [
                                                    '已结 ${formatAmount(settlement.settled, withSymbol: true)}',
                                                    '待结 ${formatAmount(settlement.pending, withSymbol: true)}',
                                                  ])
                                                    Text(
                                                      part,
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: colors.text3,
                                                        fontFeatures:
                                                            tabularFigures,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 7),
                                          ProgressBar(
                                            ratio: wageRatio,
                                            color: colors.income,
                                            height: 4.5,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Gaps.lg),
                SectionHeading(
                  title: context.unit.id == 'hours'
                      ? '记工与账务'
                      : '${context.unit.quantity}与账务',
                ),
                GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
                  child: Column(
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
                        leading: const LineIconBadge(
                          icon: Icons.work_outline_rounded,
                        ),
                        showChevron: true,
                        onTap: () => showWorkManager(context),
                      ),
                      if (!kHoursOnly) ...[
                        const Divider(height: 1, thickness: 0.5, indent: 60),
                        ListRow(
                          title: '工资结算明细',
                          subtitle: settlement.pending > 0
                              ? '待结 ${formatAmount(settlement.pending, withSymbol: true)}'
                              : settlement.total > 0
                              ? '全部工资已结清'
                              : '本月暂无应得工资',
                          leading: const LineIconBadge(
                            icon: Icons.payments_outlined,
                          ),
                          showChevron: true,
                          onTap: () => showWagePanel(context, month),
                        ),
                        const Divider(height: 1, thickness: 0.5, indent: 60),
                        ListRow(
                          title: '预算与月目标',
                          subtitle: budget.monthlyExpenseBudget > 0
                              ? '上限 ${formatAmount(budget.monthlyExpenseBudget, withSymbol: true)}'
                              : budget.monthlyIncomeGoal > 0
                              ? '目标 ${formatAmount(budget.monthlyIncomeGoal, withSymbol: true)}'
                              : budget.hasWish
                              ? '心愿 · ${budget.wishName}'
                              : '设置支出上限与本月心愿',
                          leading: const LineIconBadge(
                            icon: Icons.track_changes_rounded,
                          ),
                          showChevron: true,
                          onTap: () => showBudgetPanel(context),
                        ),
                        const Divider(height: 1, thickness: 0.5, indent: 60),
                        ListRow(
                          title: '账目分类管理',
                          subtitle: '管理收支图标与分类',
                          leading: const LineIconBadge(
                            icon: Icons.sell_outlined,
                          ),
                          showChevron: true,
                          onTap: () => showCategoryManager(context),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: Gaps.lg),
                // 第 3 档：数据与安全分组卡。
                RevealOnMount(
                  delay: Timings.micro,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeading(title: '数据与安全'),
                      GlassCard(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            ListRow(
                              title: '数据与备份',
                              subtitle: 'JSON 备份导出、恢复与自动快照',
                              leading: const LineIconBadge(
                                icon: Icons.inventory_2_outlined,
                              ),
                              showChevron: true,
                              onTap: () => _openSubpage(
                                context,
                                (close) => BackupPage(onBack: close),
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: colors.divider,
                              indent: 64,
                              endIndent: 16,
                            ),
                            ListRow(
                              title: '导出月度报表',
                              subtitle: '生成 CSV 表格分享或归档',
                              leading: const LineIconBadge(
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
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Gaps.lg),
                // 第 4 档：个性化与系统分组卡最后落位。
                RevealOnMount(
                  delay: Timings.base,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeading(title: '个性化与系统'),
                      GlassCard(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            ListRow(
                              title: '主题与外观',
                              subtitle: '主题色彩、深色模式与字体缩放',
                              leading: const LineIconBadge(
                                icon: Icons.palette_outlined,
                              ),
                              showChevron: true,
                              onTap: () => _openSubpage(
                                context,
                                (close) => ThemePage(onBack: close),
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: colors.divider,
                              indent: 64,
                              endIndent: 16,
                            ),
                            ListRow(
                              title: '使用设置',
                              subtitle: '计量单位、实时通知、动效与重置',
                              leading: const LineIconBadge(
                                icon: Icons.tune_rounded,
                              ),
                              showChevron: true,
                              onTap: () => _openSubpage(
                                context,
                                (close) => SettingsPage(onBack: close),
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: colors.divider,
                              indent: 64,
                              endIndent: 16,
                            ),
                            ListRow(
                              title: '关于时页',
                              subtitle: '版本、存储机制与开源致谢',
                              leading: const LineIconBadge(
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
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Gaps.xl),
                Center(
                  child: Pressable(
                    onTap: () => _openSubpage(
                      context,
                      (close) => AboutPage(onBack: close),
                    ),
                    shape: Radii.pillShape,
                    pressedScale: 0.97,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        '时页 TIMEPAGE · $kAppVersion · 数据完全本地保存',
                        style: TextStyle(fontSize: 11.5, color: colors.text3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Gaps.sm),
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
          child: PinnedHeader(
            title: '我的',
            actions: [
              HeaderGlassSurface(
                height: 38,
                radius: Radii.pill,
                bright: true,
                interactive: false,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 13,
                      color: colors.income,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '仅本机',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: colors.text2,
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

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({
    required this.label,
    required this.numericValue,
    required this.formatter,
    required this.color,
    this.unit,
    this.labelColor,
  });

  final String label;
  final num numericValue;
  final String Function(num value) formatter;
  final Color color;
  final String? unit;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: labelColor ?? colors.text3),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedNumericText(
                  value: numericValue,
                  formatter: formatter,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: color,
                  ),
                ),
                if (unit != null && unit!.isNotEmpty) ...[
                  const SizedBox(width: 3),
                  Text(
                    unit!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.text3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
