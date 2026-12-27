import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/theme_tokens.dart';
import '../../data/ledger.dart';
import '../../data/models.dart';
import '../../data/profiles.dart';
import '../../state/app_controller.dart';
import '../../ui/sheet.dart';
import '../../ui/prism_widgets.dart';

/// 预算与目标。
Future<void> showBudgetPanel(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    builder: (_) => const BudgetPanelSheet(),
  );
}

class BudgetPanelSheet extends ConsumerStatefulWidget {
  const BudgetPanelSheet({super.key});

  @override
  ConsumerState<BudgetPanelSheet> createState() => _BudgetPanelSheetState();
}

class _BudgetPanelSheetState extends ConsumerState<BudgetPanelSheet> {
  late final TextEditingController _budget;
  late final TextEditingController _goal;
  late final TextEditingController _wishName;
  late final TextEditingController _wishAmount;
  String? _error;

  @override
  void initState() {
    super.initState();
    final targets = ref.read(budgetTargetsProvider);
    _budget = TextEditingController(
      text: targets.monthlyExpenseBudget > 0
          ? formatAmountInput(targets.monthlyExpenseBudget)
          : '',
    );
    _goal = TextEditingController(
      text: targets.monthlyIncomeGoal > 0
          ? formatAmountInput(targets.monthlyIncomeGoal)
          : '',
    );
    _wishName = TextEditingController(text: targets.wishName ?? '');
    _wishAmount = TextEditingController(
      text: (targets.wishAmount ?? 0) > 0
          ? formatAmountInput(targets.wishAmount!)
          : '',
    );
  }

  @override
  void dispose() {
    _budget.dispose();
    _goal.dispose();
    _wishName.dispose();
    _wishAmount.dispose();
    super.dispose();
  }

  void _save() {
    if (ref.read(archiveReadOnlyProvider)) {
      setState(() => _error = '存档当前为只读，请先导入备份恢复');
      return;
    }
    final budget = parseBudgetInput(_budget.text);
    final goal = parseBudgetInput(_goal.text);
    if (budget is! BudgetInputOk) {
      setState(() => _error = '支出预算：${(budget as BudgetInputError).message}');
      return;
    }
    if (goal is! BudgetInputOk) {
      setState(() => _error = '收入目标：${(goal as BudgetInputError).message}');
      return;
    }
    String? wishName;
    double? wishAmount;
    final rawWishName = _wishName.text.trim();
    final rawWishAmount = _wishAmount.text.trim();
    if (rawWishName.isNotEmpty || rawWishAmount.isNotEmpty) {
      if (rawWishName.isEmpty || rawWishAmount.isEmpty) {
        setState(() => _error = '本月心愿请同时填写名称和目标金额，或全部留空');
        return;
      }
      final parsedWish = parseBudgetInput(rawWishAmount);
      if (parsedWish is! BudgetInputOk || parsedWish.amount <= 0) {
        final msg = parsedWish is BudgetInputError
            ? parsedWish.message
            : '金额需大于 0';
        setState(() => _error = '心愿金额：$msg');
        return;
      }
      wishName = rawWishName.length <= 24
          ? rawWishName
          : rawWishName.substring(0, 24);
      wishAmount = parsedWish.amount;
    }
    ref
        .read(appControllerProvider.notifier)
        .saveBudgetTargets(
          BudgetTargets(
            monthlyExpenseBudget: budget.amount,
            monthlyIncomeGoal: goal.amount,
            wishName: wishName,
            wishAmount: wishAmount,
          ),
        );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final targets = ref.watch(budgetTargetsProvider);
    final entries = ref.watch(entriesProvider);
    final month = ref.watch(selectedMonthProvider);
    final summary = getLedgerMonthSummary(entries, month);
    final expenseRatio = targets.monthlyExpenseBudget <= 0
        ? 0.0
        : summary.expense / targets.monthlyExpenseBudget;
    final incomeRatio = targets.monthlyIncomeGoal <= 0
        ? 0.0
        : summary.income / targets.monthlyIncomeGoal;

    return SheetScaffold(
      title: '预算与目标',
      maxHeightFactor: 0.84,
      footer: PrimaryButton(label: '保存', expand: true, onPressed: _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProgressBlock(
            label: '本月支出',
            current: summary.expense,
            target: targets.monthlyExpenseBudget,
            ratio: expenseRatio,
            color: colors.expense,
            overText: '已超预算',
            underText: '剩余',
          ),
          const SizedBox(height: Gaps.md),
          _ProgressBlock(
            label: '本月收入',
            current: summary.income,
            target: targets.monthlyIncomeGoal,
            ratio: incomeRatio,
            color: colors.income,
            overText: '已达成',
            underText: '还差',
            invert: true,
          ),
          const SizedBox(height: Gaps.lg),
          FormRow(
            label: '每月支出预算',
            hint: '留空 = 不设置',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NumberField(
                  controller: _budget,
                  hintText: '金额',
                  suffixText: '元',
                  fontSize: 18,
                ),
                const SizedBox(height: Gaps.sm),
                QuickChips(
                  values: const [1500, 3000, 5000, 8000],
                  onSelect: (value) => _budget.text = formatAmountInput(value),
                ),
              ],
            ),
          ),
          FormRow(
            label: '每月收入目标',
            hint: '留空 = 不设置',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NumberField(
                  controller: _goal,
                  hintText: '金额',
                  suffixText: '元',
                  fontSize: 18,
                ),
                const SizedBox(height: Gaps.sm),
                QuickChips(
                  values: const [3000, 5000, 8000, 10000],
                  onSelect: (value) => _goal.text = formatAmountInput(value),
                ),
              ],
            ),
          ),
          if (!kHoursOnly) ...[
            const SizedBox(height: Gaps.xs),
            Divider(height: 1, thickness: 0.6, color: colors.divider),
            const SizedBox(height: Gaps.md),
            FormRow(
              label: '本月心愿（选填）',
              hint: '会在统计页换算为还差多少${context.unit.quantity}',
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: _WishNameField(controller: _wishName),
                    ),
                    const SizedBox(width: Gaps.sm),
                    Expanded(
                      flex: 4,
                      child: NumberField(
                        controller: _wishAmount,
                        hintText: '金额',
                        suffixText: '元',
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: colors.expense),
            ),
            const SizedBox(height: Gaps.sm),
          ],
        ],
      ),
    );
  }
}

class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({
    required this.label,
    required this.current,
    required this.target,
    required this.ratio,
    required this.color,
    required this.overText,
    required this.underText,
    this.invert = false,
  });

  final String label;
  final double current;
  final double target;
  final double ratio;
  final Color color;
  final String overText;
  final String underText;
  final bool invert;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reached = invert ? ratio >= 1 : ratio > 1;
    final remaining = (target - current).abs();
    final over = current - target;
    final String status;
    if (target <= 0) {
      status = '未设置';
    } else if (!reached) {
      status = '$underText ${formatAmount(remaining, withSymbol: true)}';
    } else if (invert) {
      // 收入目标：达成就是达成，超出部分单独说明，不能把超额写成「已达成 ¥超额」。
      status = over > 0.005
          ? '$overText · 超出 ${formatAmount(over, withSymbol: true)}'
          : overText;
    } else {
      status = '$overText ${formatAmount(remaining, withSymbol: true)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: colors.text2)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: reached ? color : colors.text2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        pu.LinearProgressIndicator(value: ratio.clamp(0.0, 1.0), minHeight: 6),
        const SizedBox(height: 4),
        Text(
          '${formatAmount(current, withSymbol: true)} / ${target <= 0 ? '—' : formatAmount(target, withSymbol: true)}',
          style: TextStyle(
            fontSize: 12,
            color: colors.text2,
            fontFeatures: tabularFigures,
          ),
        ),
      ],
    );
  }
}

/// 心愿名称输入框：统一使用 prism TextField。
class _WishNameField extends StatelessWidget {
  const _WishNameField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return PrismTextField(
      controller: controller,
      maxLength: 24,
      hintText: '如：降噪耳机',
    );
  }
}

