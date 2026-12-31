/// 账目编辑器弹层（新增 / 编辑一笔收支）。
///
/// 从 ledger_view.dart 拆出：记工页的当日详情与记账页都会打开它，属于跨功能
/// 共享的记账面板，因此放在 features/shared/，避免 work → ledger 的功能间耦合。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../core/calendar.dart';
import '../../data/constants.dart';
import '../../data/ledger.dart';
import '../../data/models.dart';
import '../../state/app_controller.dart';
import '../../ui/date_wheel.dart';
import '../../ui/entity_icon.dart';
import '../../ui/prism_widgets.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import 'category_manager.dart';

// ---------------------------------------------------------------- 编辑器

Future<void> showLedgerEditor(
  BuildContext context, {
  LedgerEntry? entry,
  String? presetDate,
  LedgerType? presetType,
  String? presetCategory,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(archiveReadOnlyProvider)) {
    showArchiveReadOnlyMessage(context);
    return Future<void>.value();
  }
  return showAppSheet<void>(
    context: context,
    dismissible: false,
    detents: const [0.82, 0.94],
    builder: (_) => LedgerEditorSheet(
      entry: entry,
      presetDate: presetDate,
      presetType: presetType,
      presetCategory: presetCategory,
    ),
  );
}

class LedgerEditorSheet extends ConsumerStatefulWidget {
  const LedgerEditorSheet({
    super.key,
    this.entry,
    this.presetDate,
    this.presetType,
    this.presetCategory,
  });

  final LedgerEntry? entry;
  final String? presetDate;
  final LedgerType? presetType;
  final String? presetCategory;

  @override
  ConsumerState<LedgerEditorSheet> createState() => _LedgerEditorSheetState();
}

class _LedgerEditorSheetState extends ConsumerState<LedgerEditorSheet> {
  late final TextEditingController _remark;
  late final FocusNode _remarkFocus;
  late LedgerType _type;
  late String _date;
  late String _category;
  ExpenseMood? _mood;
  String? _error;
  bool _submitted = false;
  bool _remarkFocused = false;

  /// 内置计算器：当前操作数 / 已提交的左操作数 / 挂起的运算符。
  String _operand = '';
  double? _accum;
  String? _op;

  late final String _initialAmount;
  late final String _initialRemark;
  late final LedgerType _initialType;
  late final String _initialDate;
  late final String _initialCategory;
  late final ExpenseMood? _initialMood;

  bool get _isDirty =>
      _amountText != _initialAmount ||
      _remark.text != _initialRemark ||
      _type != _initialType ||
      _date != _initialDate ||
      _category != _initialCategory ||
      _mood != _initialMood;

  /// 当前可保存的金额文本；运算符挂起时先求值再交给既有校验口径。
  String get _amountText {
    final op = _op;
    final accum = _accum;
    if (op == null || accum == null) return _operand;
    final rhs = double.tryParse(_operand.isEmpty ? '0' : _operand) ?? 0;
    return formatAmountInput(op == '+' ? accum + rhs : accum - rhs);
  }

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _initialType = entry?.type ?? widget.presetType ?? LedgerType.expense;
    _initialDate = entry?.date ?? widget.presetDate ?? todayISO();
    _initialCategory =
        entry?.category ??
        widget.presetCategory ??
        defaultCategoriesOf(_initialType).first;
    _initialAmount = entry == null ? '' : formatAmountInput(entry.amount);
    _initialRemark = entry?.remark ?? '';
    _initialMood = _initialType == LedgerType.expense ? entry?.mood : null;
    _type = _initialType;
    _date = _initialDate;
    _category = _initialCategory;
    _mood = _initialMood;
    _operand = _initialAmount;
    _remark = TextEditingController(text: _initialRemark);
    _remarkFocus = FocusNode()..addListener(_onRemarkFocusChanged);
  }

  @override
  void dispose() {
    _remarkFocus
      ..removeListener(_onRemarkFocusChanged)
      ..dispose();
    _remark.dispose();
    super.dispose();
  }

  void _onRemarkFocusChanged() {
    if (!mounted) return;
    final focused = _remarkFocus.hasFocus;
    if (focused == _remarkFocused) return;
    // 备注聚焦时收起内置数字键盘，交给系统输入法。
    setState(() => _remarkFocused = focused);
  }

  bool _rejects(String next) {
    final dot = next.indexOf('.');
    return dot < 0 ? next.length > 9 : dot > 9 || next.length - dot - 1 > 2;
  }

  void _pressDigit(String digit) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if ((_operand.isEmpty || _operand == '0') &&
          (digit == '0' || digit == '00')) {
        _operand = '0';
        return;
      }
      final next = (_operand.isEmpty || _operand == '0')
          ? digit
          : '$_operand$digit';
      if (_rejects(next)) return;
      _operand = next;
    });
  }

  void _pressDot() {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_operand.contains('.')) return;
      _operand = _operand.isEmpty ? '0.' : '$_operand.';
    });
  }

  void _pressOperator(String op) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      final rhs = double.tryParse(_operand.isEmpty ? '0' : _operand) ?? 0;
      final pending = _op;
      final accum = _accum;
      _accum = (pending == null || accum == null)
          ? rhs
          : (pending == '+' ? accum + rhs : accum - rhs);
      _op = op;
      _operand = '';
    });
  }

  void _pressBackspace() {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_operand.isNotEmpty) {
        _operand = _operand.substring(0, _operand.length - 1);
        return;
      }
      if (_op != null) {
        // 先撤销运算符，把左操作数放回输入位；负值不带入纯正数输入态。
        final accum = _accum;
        _op = null;
        _accum = null;
        _operand = (accum == null || accum <= 0)
            ? ''
            : formatAmountInput(accum);
      }
    });
  }

  void _applyQuickAmount(double value) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      _op = null;
      _accum = null;
      _operand = formatAmountInput(value);
    });
  }

  void _save() {
    if (_submitted || ModalRoute.isCurrentOf(context) == false) return;
    if (!isValidDateISO(_date) || _date.compareTo(todayISO()) > 0) {
      setState(() => _error = '请选择今天或更早的日期');
      return;
    }
    if (_op != null && _operand.isEmpty) {
      setState(() => _error = '请补全算式，或退格取消运算');
      return;
    }
    final parsed = parseAmountInput(_amountText);
    if (parsed is! AmountInputOk) {
      setState(() => _error = (parsed as AmountInputError).message);
      return;
    }
    final entry = LedgerEntry(
      id: widget.entry?.id ?? createLedgerEntryId(),
      date: _date,
      type: _type,
      amount: parsed.amount,
      category: _category,
      remark: _remark.text.trim(),
      workDate: widget.entry?.workDate,
      mood: _type == LedgerType.expense ? _mood : null,
    );
    ref.read(appControllerProvider.notifier).saveLedgerEntry(entry);
    final targetMonth = _date.substring(0, 7);
    final selectedMonth = ref.read(selectedMonthProvider);
    if (targetMonth != selectedMonth) {
      ref.read(selectedMonthProvider.notifier).setMonth(targetMonth);
      final rootContext = Navigator.of(context, rootNavigator: true).context;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (rootContext.mounted) {
          AppToast.show(
            rootContext,
            '已保存到 ${formatMonthLabel(targetMonth)}',
            tone: AppToastTone.success,
          );
        }
      });
    }
    HapticFeedback.mediumImpact();
    _submitted = true;
    Navigator.of(context).pop();
  }

  Future<void> _pickDate() async {
    final picked = await showDateWheel(
      context,
      initialDate: _date,
      maxDate: todayISO(),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  String _iconKeyOf(AppSettings? settings, String category) {
    final isIncome = _type == LedgerType.income;
    return settings?.entityIconKey(categoryEntityId(category, isIncome: _type == LedgerType.income)) ??
        resolveCategoryIconKey(category, isIncome: isIncome);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final settings = maybeWatchSettings(ref);
    final customCategories = ref.watch(
      appControllerProvider.select((state) => state.customCategories),
    );
    final categories = getAvailableLedgerCategories(
      _type,
      customCategories,
      extraCategory: widget.entry?.type == _type
          ? widget.entry?.category
          : null,
    );
    final expression = _op == null
        ? ''
        : '${formatAmountInput(_accum ?? 0)} $_op';
    final compactSheet =
        MediaQuery.sizeOf(context).height < 660 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.15;

    Widget buildSheet(BuildContext context) => SheetScaffold(
      title: widget.entry == null ? '记一笔' : '编辑账目',
      maxHeightFactor: MediaQuery.sizeOf(context).height < 740 ? 0.96 : 0.88,
      guard: () => _isDirty && !_submitted,
      // 常规屏固定金额，短屏由 SheetScaffold 将其与分类并入同一滚动区域。
      header: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented<LedgerType>(
            values: const [LedgerType.expense, LedgerType.income],
            selected: _type,
            labelOf: (type) => type == LedgerType.expense ? '支出' : '收入',
            onChanged: (type) => setState(() {
              _type = type;
              _category = defaultCategoriesOf(type).first;
              if (type == LedgerType.income) _mood = null;
            }),
          ),
          SizedBox(height: compactSheet ? 8 : Gaps.md),
          _AmountDisplay(
            operand: _operand,
            expression: expression,
            result: _amountText,
            compact: compactSheet,
          ),
          if (_error != null) ...[
            const SizedBox(height: Gaps.xs),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: colors.expense),
            ),
          ],
          const SizedBox(height: Gaps.sm),
          QuickChipStrip(
            values: const [10, 20, 50, 100, 200, 500],
            onSelect: _applyQuickAmount,
            height: compactSheet ? 34 : 40,
          ),
        ],
      ),
      // 始终保留 _EditorToolbar 在 footer 中，备注聚焦时只收起内置数字键盘，
      // 绝不卸载备注输入框本身。
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _EditorToolbar(
            date: _date,
            remarkController: _remark,
            remarkFocus: _remarkFocus,
            remarkFocused: _remarkFocused,
            keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
            onPickDate: _pickDate,
            isExpense: _type == LedgerType.expense,
            mood: _mood,
            onMoodChanged: (next) {
              HapticFeedback.selectionClick();
              setState(() => _mood = _mood == next ? null : next);
            },
          ),
          // 输入法收起是异步的。等可视区域恢复再放回数字键盘，避免两副键盘叠在一起。
          if (!_remarkFocused &&
              MediaQuery.viewInsetsOf(context).bottom == 0) ...[
            const SizedBox(height: Gaps.sm),
            _AmountKeypad(
              onDigit: _pressDigit,
              onDot: _pressDot,
              onOperator: _pressOperator,
              onBackspace: _pressBackspace,
              onConfirm: _save,
              dense: compactSheet,
            ),
          ],
        ],
      ),
      child: _CategoryGrid(
        categories: categories,
        selected: _category,
        iconKeyOf: (category) => _iconKeyOf(settings, category),
        onSelect: (category) {
          if (category == _category) return;
          HapticFeedback.selectionClick();
          setState(() => _category = category);
        },
        onManage: () => showCategoryManager(context),
      ),
    );
    if (settings == null) return buildSheet(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => buildSheet(context),
    );
  }
}

/// 键盘上方的轻工具条：日期选择胶囊 + 备注输入框 + 支出模式「消费心情」克制单选标签。
class _EditorToolbar extends StatelessWidget {
  const _EditorToolbar({
    required this.date,
    required this.remarkController,
    required this.remarkFocus,
    required this.remarkFocused,
    required this.keyboardVisible,
    required this.onPickDate,
    required this.isExpense,
    required this.mood,
    required this.onMoodChanged,
  });

  final String date;
  final TextEditingController remarkController;
  final FocusNode remarkFocus;
  final bool remarkFocused;
  final bool keyboardVisible;
  final VoidCallback onPickDate;
  final bool isExpense;
  final ExpenseMood? mood;
  final ValueChanged<ExpenseMood?> onMoodChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final compact = remarkFocused || keyboardVisible;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineMood =
            !compact &&
            isExpense &&
            constraints.maxWidth >= 336 &&
            textScale <= 1.12;
        final datePill = Pressable(
          onTap: onPickDate,
          shape: Radii.pillShape,
          pressedScale: 0.95,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: ShapeDecoration(
              color: colors.block,
              shape: Radii.pillShape,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 14.5,
                  color: colors.text2,
                ),
                const SizedBox(width: 5),
                Text(
                  formatDateLabel(date),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.text,
                  ),
                ),
              ],
            ),
          ),
        );
        final remarkBox = Expanded(
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: ShapeDecoration(
              color: colors.block,
              shape: Radii.pillShape.copyWith(
                side: remarkFocused
                    ? BorderSide(color: colors.primary, width: 1.4)
                    : BorderSide.none,
              ),
            ),
            child: Center(
              child: PrismTextField(
                bare: true,
                fieldKey: const ValueKey('ledger-remark-field'),
                controller: remarkController,
                focusNode: remarkFocus,
                maxLength: maxLedgerRemarkLength,
                maxLines: 1,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => remarkFocus.unfocus(),
                style: TextStyle(fontSize: 13, color: colors.text),
                hintText: inlineMood ? '备注' : '备注（选填）',
              ),
            ),
          ),
        );
        final donePill = Pressable(
          onTap: () => remarkFocus.unfocus(),
          shape: Radii.pillShape,
          pressedScale: 0.94,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: colors.primary,
              shape: Radii.pillShape,
            ),
            child: Text(
              '完成',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.onPrimary,
              ),
            ),
          ),
        );
        final moodStrip = _MoodSelectorStrip(
          selected: mood,
          onSelect: onMoodChanged,
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (!remarkFocused) ...[datePill, const SizedBox(width: 6)],
                KeyedSubtree(
                  key: const ValueKey('remark-box'),
                  child: remarkBox,
                ),
                if (remarkFocused) ...[
                  const SizedBox(width: 8),
                  donePill,
                ] else if (inlineMood) ...[
                  const SizedBox(width: 6),
                  moodStrip,
                ],
              ],
            ),
            if (!compact && isExpense && !inlineMood) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  if (constraints.maxWidth >= 270)
                    Text(
                      '消费心情',
                      style: TextStyle(fontSize: 11.5, color: colors.text3),
                    ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(fit: BoxFit.scaleDown, child: moodStrip),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// 支出备注行右侧的 3 枚极克制消费心情单选标签（超满足 / 平常 / 小后悔）。
class _MoodSelectorStrip extends StatelessWidget {
  const _MoodSelectorStrip({required this.selected, required this.onSelect});

  final ExpenseMood? selected;
  final ValueChanged<ExpenseMood?> onSelect;

  Color _accentOf(AppColors colors, ExpenseMood mood) => switch (mood) {
    ExpenseMood.joyful => colors.income,
    ExpenseMood.neutral => colors.primary,
    ExpenseMood.regret => colors.warning,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(color: colors.block, shape: Radii.pillShape),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in ExpenseMood.values)
            _MoodChip(
              label: expenseMoodLabel(item),
              selected: selected == item,
              accent: _accentOf(colors, item),
              onTap: () => onSelect(item),
            ),
        ],
      ),
    );
  }
}

class _MoodChip extends StatelessWidget {
  const _MoodChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        shape: Radii.pillShape,
        pressedScale: 0.94,
        child: AnimatedContainer(
          duration: motionDuration(
            Timings.instant,
            disableAnimations:
                MediaQuery.maybeDisableAnimationsOf(context) ?? false,
          ),
          curve: Curves2.out,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 7.5),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected
                ? accent.withValues(alpha: colors.isDark ? 0.24 : 0.14)
                : Colors.transparent,
            shape: Radii.pillShape.copyWith(
              side: selected
                  ? BorderSide(
                      color: accent.withValues(alpha: 0.40),
                      width: 0.7,
                    )
                  : BorderSide.none,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? accent : colors.text3,
            ),
          ),
        ),
      ),
    );
  }
}

/// 支出心情微印记（记账编辑器的选择条与账本流水的条目行共用）。
class MoodTinyBadge extends StatelessWidget {
  const MoodTinyBadge({super.key, required this.mood});

  final ExpenseMood mood;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (fg, bg) = switch (mood) {
      ExpenseMood.joyful => (colors.income, colors.incomeSoft),
      ExpenseMood.neutral => (colors.text3, colors.block),
      ExpenseMood.regret => (colors.warning, colors.warningSoft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: ShapeDecoration(color: bg, shape: Radii.shape(5)),
      child: Text(
        expenseMoodLabel(mood),
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// 居中超大号无框金额：等宽大数字是绝对焦点。
class _AmountDisplay extends StatelessWidget {
  const _AmountDisplay({
    required this.operand,
    required this.expression,
    required this.result,
    this.compact = false,
  });

  final String operand;
  final String expression;
  final String result;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(compact ? 14 : 16),
          child: Text(
            expression.isNotEmpty ? '$expression $operand'.trimRight() : '',
            key: const ValueKey('ledger-expression'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: colors.text3,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '¥',
              style: TextStyle(
                fontSize: compact ? 18 : 20,
                fontWeight: FontWeight.w600,
                color: colors.text2,
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  result.isEmpty ? '0' : result,
                  key: const ValueKey('ledger-result'),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: compact ? 38 : 46,
                    height: 1.02,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.2,
                    color: operand.isEmpty ? colors.text2 : colors.text,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({
    required this.categories,
    required this.selected,
    required this.iconKeyOf,
    required this.onSelect,
    required this.onManage,
  });

  final List<String> categories;
  final String selected;
  final String Function(String category) iconKeyOf;
  final ValueChanged<String> onSelect;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final count = categories.length + 1;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 340
            ? 5
            : constraints.maxWidth >= 248
            ? 4
            : 3;
        return GridView.builder(
          itemCount: count,
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 10,
            crossAxisSpacing: 6,
            mainAxisExtent: 62 + MediaQuery.textScalerOf(context).scale(16),
          ),
          itemBuilder: (context, index) {
            if (index == categories.length) {
              return _CategoryTile(
                key: const ValueKey('ledger-category-manage'),
                label: '管理',
                selected: false,
                onTap: onManage,
                iconKey: 'manage',
              );
            }
            final category = categories[index];
            return _CategoryTile(
              key: ValueKey('ledger-category-$category'),
              label: category,
              selected: category == selected,
              onTap: () => onSelect(category),
              iconKey: iconKeyOf(category),
            );
          },
        );
      },
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.iconKey,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String iconKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selectedInk = colors.onPrimaryContainer;
    final shape = Radii.shape(Radii.md);
    return Semantics(
      selected: iconKey == 'manage' ? null : selected,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        shape: shape,
        pressedScale: 0.96,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: motionDuration(
                Timings.micro,
                disableAnimations: MediaQuery.disableAnimationsOf(context),
              ),
              curve: Curves2.out,
              width: 54,
              height: 48,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                shape: shape,
                color: selected
                    ? colors.primaryContainer
                    : colors.block.withValues(alpha: 0.40),
              ),
              child: iconKey == 'manage'
                  ? Icon(Icons.tune_rounded, size: 24, color: colors.text2)
                  : EntityIcon(iconKey: iconKey, size: 38, bare: true),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? selectedInk : colors.text2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 极简原生风格数字键盘：默认不拉起系统输入法，零键盘跳动。
class _AmountKeypad extends StatelessWidget {
  const _AmountKeypad({
    required this.onDigit,
    required this.onDot,
    required this.onOperator,
    required this.onBackspace,
    required this.onConfirm,
    this.dense = false,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onDot;
  final ValueChanged<String> onOperator;
  final VoidCallback onBackspace;
  final VoidCallback onConfirm;
  final bool dense;

  static const List<List<String>> _rows = <List<String>>[
    <String>['7', '8', '9', 'back'],
    <String>['4', '5', '6', '+'],
    <String>['1', '2', '3', '-'],
    <String>['.', '0', '00', 'ok'],
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in _rows)
          Padding(
            padding: EdgeInsets.only(top: dense ? 5 : 8),
            child: Row(
              children: [
                for (final key in row)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _buildKey(key, dense: dense),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildKey(String key, {required bool dense}) {
    switch (key) {
      case 'back':
        return _KeypadKey(
          key: const ValueKey('ledger-key-back'),
          semanticLabel: '退格',
          icon: Icons.backspace_outlined,
          onTap: onBackspace,
          height: dense ? 40 : 46,
        );
      case 'ok':
        return _KeypadKey(
          key: const ValueKey('ledger-key-ok'),
          semanticLabel: '保存',
          label: '保存',
          primary: true,
          onTap: onConfirm,
          height: dense ? 40 : 46,
        );
      case '.':
        return _KeypadKey(
          key: const ValueKey('ledger-key-dot'),
          semanticLabel: '小数点',
          label: '.',
          onTap: onDot,
          height: dense ? 40 : 46,
        );
      case '+':
      case '-':
        return _KeypadKey(
          key: ValueKey('ledger-key-$key'),
          semanticLabel: key == '+' ? '加' : '减',
          label: key,
          emphasized: true,
          onTap: () => onOperator(key),
          height: dense ? 40 : 46,
        );
      default:
        return _KeypadKey(
          key: ValueKey('ledger-key-$key'),
          semanticLabel: key,
          label: key,
          onTap: () => onDigit(key),
          height: dense ? 40 : 46,
        );
    }
  }
}

class _KeypadKey extends StatelessWidget {
  const _KeypadKey({
    super.key,
    required this.semanticLabel,
    required this.onTap,
    this.label,
    this.icon,
    this.primary = false,
    this.emphasized = false,
    this.height = 46,
  });

  final String semanticLabel;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final bool primary;
  final bool emphasized;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final glassOn = pu.LiquidGlassScope.of(context);
    final background = primary
        ? colors.primary
        : emphasized
        ? colors.block.withValues(alpha: glassOn ? 0.55 : 1)
        : colors.card.withValues(alpha: glassOn ? 0.52 : 1);
    final foreground = primary ? colors.onPrimary : colors.text;
    final shape = Radii.shape(Radii.md);
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        shape: shape,
        pressedScale: 0.94,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: background,
            shape: primary
                ? shape
                : shape.copyWith(
                    side: BorderSide(
                      color: colors.outline.withValues(alpha: 0.26),
                      width: 0.6,
                    ),
                  ),
          ),
          child: icon != null
              ? Icon(icon, size: 20, color: colors.text2)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label ?? '',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: emphasized
                          ? FontWeight.w500
                          : FontWeight.w600,
                      color: foreground,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
