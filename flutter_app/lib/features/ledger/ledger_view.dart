import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../data/dates.dart';
import '../../data/ledger.dart';
import '../../data/ledger_search.dart';
import '../../data/models.dart';
import '../../data/wage_entries.dart';
import '../../platform/back_navigation.dart';
import '../../state/app_controller.dart';
import '../../ui/date_wheel.dart';
import '../../ui/dialog.dart';
import '../../ui/export_sheet.dart';
import '../../ui/glass_menu.dart';
import '../../ui/month_picker.dart';
import '../../ui/entity_icon.dart';
import '../../ui/pinned_header.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/widgets.dart';
import '../charts/charts.dart';
import '../work/budget_panel.dart';
import 'category_manager.dart';

/// 账本页：月份切换与工时页统一 + 收支汇总 + 预算进度 + 按日分组流水。
class LedgerView extends ConsumerStatefulWidget {
  const LedgerView({super.key, this.backNavigation});

  final BackNavigation? backNavigation;

  @override
  ConsumerState<LedgerView> createState() => _LedgerViewState();
}

class _LedgerViewState extends ConsumerState<LedgerView> {
  final TextEditingController _search = TextEditingController();
  LedgerEntry? _undoEntry;
  Timer? _undoTimer;
  Timer? _searchTimer;
  bool _searching = false;
  String _searchQuery = '';
  String _categoryFilter = '';

  @override
  void dispose() {
    widget.backNavigation?.unregister(this);
    _search.dispose();
    _undoTimer?.cancel();
    _searchTimer?.cancel();
    super.dispose();
  }

  void _openSearch() {
    if (_searching) return;
    widget.backNavigation?.register(this, _dismissSearch);
    setState(() => _searching = true);
    // 从长流水中间发起搜索时，首个结果和筛选小计必须可见。
    final scroll = PrimaryScrollController.maybeOf(context);
    if (scroll == null || !scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      unawaited(
        scroll.animateTo(0, duration: Timings.fast, curve: Curves2.out),
      );
    }
  }

  bool _dismissSearch() {
    if (!_searching) return false;
    _resetSearch();
    return true;
  }

  void _resetSearch({bool stayOpen = false, bool clearFilter = false}) {
    _searchTimer?.cancel();
    _search.clear();
    if (!stayOpen) widget.backNavigation?.unregister(this);
    setState(() {
      _searchQuery = '';
      _searching = stayOpen;
      if (clearFilter) _categoryFilter = '';
    });
  }

  void _clearFilters() => _resetSearch(clearFilter: true);

  void _selectFilter(String key) {
    setState(() => _categoryFilter = _categoryFilter == key ? '' : key);
  }

  void _onSearchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      final next = value.trim();
      if (next == _searchQuery) return;
      setState(() => _searchQuery = next);
    });
  }

  void _showUndo(LedgerEntry entry) {
    setState(() => _undoEntry = entry);
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _undoEntry = null);
    });
  }

  bool _isManagedEntry(LedgerEntry entry) {
    final date = entry.workDate ?? entry.date;
    return isValidDateISO(date) && entry.id == getWageEntryId(date);
  }

  void _hintManagedEntry() {
    HapticFeedback.selectionClick();
    AppToast.show(
      context,
      '这笔工资由结算自动生成，如需调整请先撤销该日结算',
      duration: const Duration(milliseconds: 3000),
    );
  }

  Future<void> _revokeSettlement(LedgerEntry entry) async {
    final date =
        entry.workDate ??
        (entry.id.startsWith(wageEntryIdPrefix)
            ? entry.id.substring(wageEntryIdPrefix.length)
            : '');
    if (!isValidDateISO(date)) {
      if (mounted) {
        AppToast.show(
          context,
          '这笔工资账目缺少有效日期，无法撤销结算',
          tone: AppToastTone.warning,
        );
      }
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: '撤销 ${formatDateLabel(date)} 的结算？',
      description: '会取消这一天的结算状态，并移除这笔工资收入。',
      confirmLabel: '撤销结算',
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    ref.read(appControllerProvider.notifier).setRecordSettled(date, false);
    await HapticFeedback.selectionClick();
  }

  Future<void> _confirmDeleteEntry(LedgerEntry entry) async {
    final confirmed = await showConfirmDialog(
      context,
      title: '删除这条账目？',
      description: '删除后 6 秒内可撤销。',
      confirmLabel: '删除',
      danger: true,
    );
    if (confirmed != true || !mounted) return;
    final removed = ref
        .read(appControllerProvider.notifier)
        .deleteLedgerEntry(entry.id);
    if (removed != null) _showUndo(removed);
  }

  void _showEntryContextMenu(
    BuildContext context, {
    required LedgerEntry entry,
    required bool managed,
    required Offset globalPosition,
  }) {
    HapticFeedback.mediumImpact();
    final items = managed
        ? <GlassMenuAction>[
            GlassMenuAction(
              label: '查看同步说明',
              icon: Icons.info_outline_rounded,
              onSelected: _hintManagedEntry,
            ),
            GlassMenuAction(
              label: '撤销该日结算',
              icon: Icons.undo_rounded,
              danger: true,
              dividerBefore: true,
              onSelected: () => unawaited(_revokeSettlement(entry)),
            ),
          ]
        : <GlassMenuAction>[
            GlassMenuAction(
              label: '编辑账目',
              icon: Icons.edit_outlined,
              onSelected: () => showLedgerEditor(context, entry: entry),
            ),
            GlassMenuAction(
              label: '再记一笔同分类',
              icon: Icons.control_point_duplicate_rounded,
              onSelected: () => showLedgerEditor(
                context,
                presetType: entry.type,
                presetCategory: entry.category,
              ),
            ),
            GlassMenuAction(
              label: '删除账目',
              icon: Icons.delete_outline_rounded,
              danger: true,
              dividerBefore: true,
              onSelected: () => unawaited(_confirmDeleteEntry(entry)),
            ),
          ];
    unawaited(
      showDropletGlassMenu(
        context,
        anchorOffset: globalPosition,
        panelWidth: 184,
        preferRightAlign:
            globalPosition.dx > MediaQuery.sizeOf(context).width * 0.48,
        items: items,
      ),
    );
  }

  Widget _entryRow(
    LedgerEntry entry,
    Map<String, WorkDayRecord> recordsByDate,
    AppSettings? settings,
  ) {
    final managed = _isManagedEntry(entry);
    return _EntryRow(
      entry: entry,
      iconKey: settings?.entityIconKey(
        categoryEntityId(entry.type, entry.category),
      ),
      managed: managed,
      deleteLabel: managed ? '撤销该日结算' : '删除',
      linkedHours: entry.workDate == null
          ? null
          : recordsByDate[entry.workDate!]?.hours,
      onTap: managed
          ? _hintManagedEntry
          : () => showLedgerEditor(context, entry: entry),
      onLongPressStart: (details) => _showEntryContextMenu(
        context,
        entry: entry,
        managed: managed,
        globalPosition: details.globalPosition,
      ),
      onDelete: managed
          ? () {
              unawaited(_revokeSettlement(entry));
            }
          : () {
              unawaited(_confirmDeleteEntry(entry));
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final month = ref.watch(selectedMonthProvider);
    final recordsByDate = ref.watch(recordsByDateProvider);
    final monthLedger = ref.watch(currentMonthLedgerViewDataProvider);
    final settings = maybeWatchSettings(ref);
    ref.listen<String>(selectedMonthProvider, (previous, next) {
      if (previous != next && _categoryFilter.isNotEmpty) {
        setState(() => _categoryFilter = '');
      }
    });
    final summary = monthLedger.summary;
    final budgetTargets = ref.watch(budgetTargetsProvider);
    final budget = budgetTargets.monthlyExpenseBudget;
    final keyword = _searchQuery;
    final baseEntries = ref.watch(currentMonthTimelineProvider);
    final search = keyword.isEmpty ? null : LedgerSearch(keyword);

    final seenCategories = <String>{};
    final categoryChips = <({String key, String label, LedgerType? type})>[];
    for (final entry in baseEntries) {
      final key = 'cat:${ledgerTypeValue(entry.type)}:${entry.category}';
      if (seenCategories.add(key)) {
        categoryChips.add((key: key, label: entry.category, type: entry.type));
      }
    }
    final filterChips = <({String key, String label, LedgerType? type})>[
      (key: '', label: '全部', type: null),
      (key: 'type:expense', label: '支出', type: null),
      (key: 'type:income', label: '收入', type: null),
      ...categoryChips,
    ];

    final today = todayISO();
    final yesterday = shiftDate(today, -1);
    final todayEntries =
        monthLedger.entriesByDate[today] ?? const <LedgerEntry>[];
    var todayIncome = 0.0;
    var todayExpense = 0.0;
    for (final entry in todayEntries) {
      if (entry.type == LedgerType.income) {
        todayIncome += entry.amount;
      } else {
        todayExpense += entry.amount;
      }
    }

    // 按日期分组（保留原本的倒序）
    final groupedDates = <String>[];
    final entriesByDate = <String, List<LedgerEntry>>{};
    var filteredIncome = 0.0;
    var filteredExpense = 0.0;
    var matchCount = 0;
    for (final entry in baseEntries) {
      if (_categoryFilter.isNotEmpty) {
        final type = ledgerTypeValue(entry.type);
        if (_categoryFilter != 'type:$type' &&
            _categoryFilter != 'cat:$type:${entry.category}') {
          continue;
        }
      }
      if (search != null && !search.matches(entry)) continue;
      matchCount++;
      if (entry.type == LedgerType.income) {
        filteredIncome += entry.amount;
      } else {
        filteredExpense += entry.amount;
      }
      if (!entriesByDate.containsKey(entry.date)) {
        groupedDates.add(entry.date);
        entriesByDate[entry.date] = [];
      }
      entriesByDate[entry.date]!.add(entry);
    }
    final hasActiveFilter = _categoryFilter.isNotEmpty || keyword.isNotEmpty;

    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final listInset = pageBottomInset(context);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // 撤销条停在悬浮 Dock 之上；Dock 圆钮已承担新增入口，页面内不再有第二个加号。
    final dockClearance = math.max(
      math.max(14.0, bottomPad + 8.0) + 60 + 16,
      MediaQuery.viewInsetsOf(context).bottom + Gaps.sm,
    );

    Widget buildScaffold(BuildContext context) => LiquidBackdropScaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              0,
              MorphingSearchHeader.contentTopPadding(context),
              0,
              Gaps.md,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_searching && month != currentMonthKey()) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                      child: _LedgerPastMonthBanner(
                        month: month,
                        onTap: () => ref
                            .read(selectedMonthProvider.notifier)
                            .setMonth(currentMonthKey()),
                      ),
                    ),
                    const SizedBox(height: Gaps.sm),
                  ],
                  // 搜索时收起月概览，让键盘上方留给命中的流水。
                  MotionSize(
                    duration: motionDuration(
                      Timings.base,
                      disableAnimations: disable,
                    ),
                    child: _searching
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Gaps.lg,
                            ),
                            child: Wrap(
                              spacing: Gaps.sm,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  formatMonthLabel(month),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: context.colors.text2,
                                  ),
                                ),
                                if (keyword.isEmpty)
                                  Text(
                                    '用空格组合关键词，如「餐饮 午饭」',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: context.colors.text3,
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Gaps.lg,
                            ),
                            child: RepaintBoundary(
                              child: RevealOnMount(
                                delay: Duration.zero,
                                child: _BalanceSummaryCard(
                                  month: month,
                                  summary: summary,
                                  budget: budget,
                                  budgetTargets: budgetTargets,
                                  activeTypeFilter:
                                      _categoryFilter == 'type:income'
                                      ? LedgerType.income
                                      : _categoryFilter == 'type:expense'
                                      ? LedgerType.expense
                                      : null,
                                  entryCount: baseEntries.length,
                                  todayCount: todayEntries.length,
                                  todayIncome: todayIncome,
                                  todayExpense: todayExpense,
                                  onSelectTypeFilter: (type) {
                                    HapticFeedback.selectionClick();
                                    final target = type == LedgerType.income
                                        ? 'type:income'
                                        : 'type:expense';
                                    _selectFilter(target);
                                  },
                                  onOpenBudget: () => showBudgetPanel(context),
                                ),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: Gaps.cardGap),
                  RevealOnMount(
                    delay: Timings.instant,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                      child: Row(
                        children: [
                          for (
                            var index = 0;
                            index < filterChips.length;
                            index++
                          ) ...[
                            if (index == 3)
                              Container(
                                width: 1,
                                height: 16,
                                margin: const EdgeInsets.only(right: 8),
                                color: context.colors.divider,
                              ),
                            Padding(
                              padding: EdgeInsets.only(
                                right: index == filterChips.length - 1 ? 0 : 6,
                              ),
                              child: _FilterChipPill(
                                label: filterChips[index].label,
                                icon: filterChips[index].type == null
                                    ? null
                                    : _categoryVisual(
                                        filterChips[index].label,
                                        filterChips[index].type ==
                                            LedgerType.income,
                                        context.colors,
                                      ).icon,
                                selected:
                                    _categoryFilter == filterChips[index].key,
                                onTap: () =>
                                    _selectFilter(filterChips[index].key),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (hasActiveFilter && matchCount > 0) ...[
                    const SizedBox(height: Gaps.sm),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                      child: _FilteredSubtotalBar(
                        count: matchCount,
                        income: filteredIncome,
                        expense: filteredExpense,
                        onClear: _clearFilters,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (matchCount == 0)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, listInset),
              sliver: SliverToBoxAdapter(
                child: RevealOnMount(
                  delay: Timings.micro,
                  child: GlassCard(
                    padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                    child: baseEntries.isEmpty && !hasActiveFilter
                        ? _LedgerQuickStartEmpty(
                            monthLabel: formatMonthLabel(month),
                            unitQuantity: context.unit.quantity,
                            settings: settings,
                            onAdd: () => showLedgerEditor(context),
                            onQuickCategory: (type, category) =>
                                showLedgerEditor(
                                  context,
                                  presetType: type,
                                  presetCategory: category,
                                ),
                          )
                        : EmptyState(
                            title: '没有匹配的账目',
                            description: '换个关键词或筛选条件试试',
                            action: GhostButton(
                              label: '清除筛选',
                              onPressed: _clearFilters,
                            ),
                          ),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(Gaps.lg, 0, Gaps.lg, listInset),
              sliver: SliverList.builder(
                itemCount: groupedDates.length,
                itemBuilder: (context, index) {
                  final date = groupedDates[index];
                  return _DateGroupSection(
                    date: date,
                    today: today,
                    yesterday: yesterday,
                    entries: entriesByDate[date]!,
                    isFirst: index == 0,
                    isLast: index == groupedDates.length - 1,
                    buildRow: (entry) =>
                        _entryRow(entry, recordsByDate, settings),
                  );
                },
              ),
            ),
        ],
      ),
      overlays: [
        Positioned(
          left: 0,
          right: 0,
          bottom: dockClearance,
          child: IgnorePointer(
            ignoring: _undoEntry == null,
            child: AnimatedSwitcher(
              duration: motionDuration(
                Timings.base,
                disableAnimations: disable,
              ),
              reverseDuration: motionDuration(
                Timings.fast,
                disableAnimations: disable,
              ),
              switchInCurve: Curves2.out,
              switchOutCurve: Curves2.out,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.32),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _undoEntry == null
                  ? const SizedBox.shrink(key: ValueKey('undo-empty'))
                  : UndoBar(
                      key: ValueKey('undo-${_undoEntry!.id}'),
                      message:
                          '已删除 ${_undoEntry!.category} ${formatAmount(_undoEntry!.amount, withSymbol: true)}',
                      onUndo: () {
                        _undoTimer?.cancel();
                        ref
                            .read(appControllerProvider.notifier)
                            .saveLedgerEntry(_undoEntry!);
                        setState(() => _undoEntry = null);
                      },
                    ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: MorphingSearchHeader(
            title: '账本',
            searching: _searching,
            controller: _search,
            hintText: '分类、备注、金额、日期或心情',
            onSearchingChanged: (value) {
              if (value) {
                _openSearch();
              } else {
                _dismissSearch();
              }
            },
            onQueryChanged: _onSearchChanged,
            onClearQuery: () => _resetSearch(stayOpen: true),
            idleActionCluster: GlassActionGroup(
              height: 44,
              children: [
                MonthSwitchPill(
                  month: month,
                  embedded: true,
                  onChanged: (value) =>
                      ref.read(selectedMonthProvider.notifier).setMonth(value),
                  onPick: () async {
                    final picked = await showMonthPicker(
                      context,
                      initialMonth: month,
                    );
                    if (picked != null && context.mounted) {
                      ref.read(selectedMonthProvider.notifier).setMonth(picked);
                    }
                  },
                ),
                GlassGroupIconAction(
                  icon: Icons.search_rounded,
                  tooltip: '搜索',
                  onTap: _openSearch,
                ),
                GlassMenuButton(
                  clustered: true,
                  tooltip: '更多操作',
                  items: [
                    GlassMenuAction(
                      label: '导出本月账本',
                      icon: Icons.download_rounded,
                      onSelected: () => showExportSheet(
                        context,
                        month: month,
                        records: ref.read(recordsProvider),
                        entries: ref.read(entriesProvider),
                      ),
                    ),
                    GlassMenuAction(
                      label: '回到本月',
                      icon: Icons.today_rounded,
                      onSelected: () => ref
                          .read(selectedMonthProvider.notifier)
                          .setMonth(currentMonthKey()),
                    ),
                    GlassMenuAction(
                      label: '分类管理',
                      icon: Icons.sell_outlined,
                      dividerBefore: true,
                      sectionTitle: '快捷管理',
                      onSelected: () => showCategoryManager(context),
                    ),
                    GlassMenuAction(
                      label: '预算设置',
                      icon: Icons.track_changes_rounded,
                      onSelected: () => showBudgetPanel(context),
                    ),
                    if (_categoryFilter.isNotEmpty || _searchQuery.isNotEmpty)
                      GlassMenuAction(
                        label: '清除筛选',
                        icon: Icons.filter_alt_off_rounded,
                        dividerBefore: true,
                        onSelected: _clearFilters,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
    if (settings == null) return buildScaffold(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => buildScaffold(context),
    );
  }
}

class _BalanceSummaryCard extends StatelessWidget {
  const _BalanceSummaryCard({
    required this.month,
    required this.summary,
    required this.budget,
    required this.budgetTargets,
    required this.activeTypeFilter,
    required this.entryCount,
    required this.todayCount,
    required this.todayIncome,
    required this.todayExpense,
    required this.onSelectTypeFilter,
    required this.onOpenBudget,
  });

  final String month;
  final LedgerMonthSummary summary;
  final double budget;
  final BudgetTargets budgetTargets;
  final LedgerType? activeTypeFilter;
  final int entryCount;
  final int todayCount;
  final double todayIncome;
  final double todayExpense;
  final ValueChanged<LedgerType> onSelectTypeFilter;
  final VoidCallback onOpenBudget;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isCurrent = month == currentMonthKey();
    final ratio = budget > 0 ? (summary.expense / budget).clamp(0.0, 1.0) : 0.0;
    final overBudget = budget > 0 && summary.expense > budget;
    final budgetColor = overBudget
        ? colors.expense
        : ratio >= 0.8
        ? colors.warning
        : colors.primary;
    final glowTone = summary.balance > 0
        ? colors.income
        : summary.balance < 0
        ? colors.expense
        : colors.primary;

    final statusText = isCurrent
        ? (todayCount == 0
              ? '今日暂无账目'
              : '今日 $todayCount 笔'
                    '${todayIncome > 0 ? ' · +${formatAmount(todayIncome, withSymbol: true)}' : ''}'
                    '${todayExpense > 0 ? ' · -${formatAmount(todayExpense, withSymbol: true)}' : ''}')
        : '共 $entryCount 笔账目';

    final heroShape = Radii.shape(Radii.hero);
    return Container(
      decoration: ShapeDecoration(
        shape: heroShape.copyWith(
          side: BorderSide(
            color: colors.isDark
                ? Colors.white.withValues(alpha: 0.08)
                : glowTone.withValues(alpha: 0.12),
            width: 0.75,
          ),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.isDark
              ? [Color.lerp(colors.card, Colors.white, 0.03)!, colors.card]
              : [Colors.white, Color.lerp(Colors.white, glowTone, 0.03)!],
        ),
        shadows: context.shadows,
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: heroShape),
        child: Stack(
          children: [
            Positioned(
              top: -64,
              right: -40,
              child: IgnorePointer(
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        glowTone.withValues(alpha: colors.isDark ? 0.14 : 0.09),
                        glowTone.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            isCurrent ? '本月结余' : '当月结余',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: colors.text2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              statusText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                                color: colors.text3,
                                fontFeatures: tabularFigures,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              summary.balance < 0 ? '-¥' : '¥',
                              style: TextStyle(
                                fontSize: 22,
                                height: 1.0,
                                fontWeight: FontWeight.w600,
                                color: summary.balance < 0
                                    ? colors.expense
                                    : colors.text2,
                              ),
                            ),
                            const SizedBox(width: 2),
                            AnimatedNumericText(
                              value: summary.balance.abs(),
                              formatter: (value) => formatAmount(
                                value.toDouble(),
                                withSymbol: false,
                              ),
                              style: TextStyle(
                                fontSize: 42,
                                height: 1.0,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: summary.balance >= 0
                                    ? colors.text
                                    : colors.expense,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _CashflowRatioBar(
                        income: summary.income,
                        expense: summary.expense,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _SideMetric(
                              label: isCurrent ? '本月收入' : '当月收入',
                              value: summary.income,
                              color: colors.income,
                              selected: activeTypeFilter == LedgerType.income,
                              onTap: () =>
                                  onSelectTypeFilter(LedgerType.income),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _SideMetric(
                              label: isCurrent ? '本月支出' : '当月支出',
                              value: summary.expense,
                              color: colors.expense,
                              selected: activeTypeFilter == LedgerType.expense,
                              onTap: () =>
                                  onSelectTypeFilter(LedgerType.expense),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 0.7, color: colors.divider),
                ColoredBox(
                  color: colors.heroWell,
                  child: Pressable(
                    onTap: onOpenBudget,
                    shape: const RoundedRectangleBorder(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 11, 18, 12),
                      child: budget > 0
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      overBudget
                                          ? '已超预算 ${formatAmount(summary.expense - budget, withSymbol: true)}'
                                          : '支出预算已用 ${((summary.expense / budget) * 100).round()}%',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: overBudget
                                            ? colors.expense
                                            : colors.text2,
                                        fontFeatures: tabularFigures,
                                      ),
                                    ),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerRight,
                                      child: Text(
                                        '${formatAmount(summary.expense, withSymbol: true)} / ${formatAmount(budget, withSymbol: true)}',
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.text3,
                                          fontFeatures: tabularFigures,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ProgressBar(
                                  ratio: ratio,
                                  color: budgetColor,
                                  height: 4,
                                ),
                              ],
                            )
                          : budgetTargets.hasWish
                          ? Row(
                              children: [
                                Icon(
                                  Icons.flag_outlined,
                                  size: 15,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '本月心愿 · ${budgetTargets.wishName}（${formatAmount(budgetTargets.wishAmount ?? 0, withSymbol: true)}）',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: colors.text2,
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: colors.text3,
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                Icon(
                                  Icons.track_changes_rounded,
                                  size: 15,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '设置本月预算与心愿目标',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 收支双段比例条：一眼读懂本月流入与流出结构，零数据时保持克制细轨。
class _CashflowRatioBar extends StatelessWidget {
  const _CashflowRatioBar({required this.income, required this.expense});

  final double income;
  final double expense;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final total = income + expense;
    if (total <= 0) {
      return Container(
        height: 3.5,
        decoration: BoxDecoration(
          color: colors.block,
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }
    // 仅有单边收/支时用克制柔和的淡色细轨，避免拉出刺眼的全宽报错红线。
    if (income <= 0 || expense <= 0) {
      final tone = expense > 0 ? colors.expense : colors.income;
      return Container(
        height: 3.5,
        decoration: BoxDecoration(
          color: tone.withValues(alpha: colors.isDark ? 0.34 : 0.24),
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }
    final incomeFlex = math.max(
      1,
      (income / total * 1000).round().clamp(1, 1000),
    );
    final expenseFlex = math.max(
      1,
      (expense / total * 1000).round().clamp(1, 1000),
    );
    return SizedBox(
      height: 4,
      child: Row(
        children: [
          Expanded(
            flex: incomeFlex,
            child: Container(
              decoration: BoxDecoration(
                color: colors.income.withValues(alpha: 0.86),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            flex: expenseFlex,
            child: Container(
              decoration: BoxDecoration(
                color: colors.expense.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SideMetric extends StatelessWidget {
  const _SideMetric({
    required this.label,
    required this.value,
    required this.color,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final double value;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final valueColor = colors.text;
    final shape = Radii.shape(Radii.md);
    return Pressable(
      onTap: onTap,
      haptic: false,
      shape: shape,
      pressedScale: 0.965,
      child: AnimatedContainer(
        duration: motionDuration(Timings.micro, disableAnimations: disable),
        curve: Curves2.out,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: ShapeDecoration(
          color: selected
              ? color.withValues(alpha: colors.isDark ? 0.16 : 0.10)
              : colors.block.withValues(alpha: colors.isDark ? 0.56 : 0.62),
          shape: shape.copyWith(
            side: BorderSide(
              color: selected
                  ? color.withValues(alpha: 0.36)
                  : Colors.transparent,
              width: 0.75,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: selected ? color : colors.text3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AnimatedNumericText(
                value: value,
                formatter: (v) => formatAmount(v.toDouble(), withSymbol: true),
                style: TextStyle(
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                  color: valueColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 账本空态快捷卡：提供 4 枚常用分类一键起笔，避免空洞占位与孤字断行。
class _LedgerQuickStartEmpty extends StatelessWidget {
  const _LedgerQuickStartEmpty({
    required this.monthLabel,
    required this.unitQuantity,
    required this.settings,
    required this.onAdd,
    required this.onQuickCategory,
  });

  final String monthLabel;
  final String unitQuantity;
  final AppSettings? settings;
  final VoidCallback onAdd;
  final void Function(LedgerType type, String category) onQuickCategory;

  static const _quickPresets = [
    (label: '餐饮', type: LedgerType.expense),
    (label: '交通', type: LedgerType.expense),
    (label: '购物', type: LedgerType.expense),
    (label: '兼职', type: LedgerType.income),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: ShapeDecoration(
            color: colors.primaryContainer,
            shape: Radii.shape(14),
          ),
          child: Icon(
            Icons.account_balance_wallet_outlined,
            size: 22,
            color: colors.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '$monthLabel 还没有账目',
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: colors.text,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '记录日常收支，或从$unitQuantity页结算工资',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, height: 1.45, color: colors.text3),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final preset in _quickPresets)
              Pressable(
                onTap: () => onQuickCategory(preset.type, preset.label),
                shape: Radii.pillShape,
                pressedScale: 0.94,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(7, 6, 11, 6),
                  decoration: ShapeDecoration(
                    color: colors.block.withValues(
                      alpha: colors.isDark ? 0.72 : 0.78,
                    ),
                    shape: Radii.pillShape.copyWith(
                      side: BorderSide(
                        color: colors.cardBorder.withValues(alpha: 0.7),
                        width: 0.65,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EntityIcon(
                        iconKey:
                            settings?.entityIconKey(
                              categoryEntityId(preset.type, preset.label),
                            ) ??
                            resolveCategoryIconKey(
                              preset.label,
                              isIncome: preset.type == LedgerType.income,
                            ),
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        preset.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: colors.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        PrimaryButton(label: '记一笔', icon: Icons.add_rounded, onPressed: onAdd),
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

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
        shape: Radii.pillShape,
        pressedScale: 0.93,
        child: AnimatedContainer(
          duration: motionDuration(
            Timings.micro,
            disableAnimations:
                MediaQuery.maybeDisableAnimationsOf(context) ?? false,
          ),
          curve: Curves2.out,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: ShapeDecoration(
            color: selected ? null : colors.card,
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(
                        colors.primary,
                        Colors.white,
                        colors.isDark ? 0.08 : 0.12,
                      )!,
                      colors.primary,
                    ],
                  )
                : null,
            shape: Radii.pillShape.copyWith(
              side: selected
                  ? BorderSide.none
                  : BorderSide(
                      color: colors.cardBorder.withValues(alpha: 0.78),
                      width: 0.8,
                    ),
            ),
            shadows: selected
                ? [
                    BoxShadow(
                      color: colors.primary.withValues(
                        alpha: colors.isDark ? 0.26 : 0.20,
                      ),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? colors.onPrimary : colors.text2,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: TypeScale.label,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? colors.onPrimary : colors.text2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LedgerPastMonthBanner extends StatelessWidget {
  const _LedgerPastMonthBanner({required this.month, required this.onTap});

  final String month;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onTap: onTap,
      shape: Radii.shape(Radii.md),
      pressedScale: 0.985,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: ShapeDecoration(
          color: colors.primaryContainer,
          shape: Radii.shape(Radii.md),
        ),
        child: Row(
          children: [
            Icon(Icons.history_rounded, size: 16, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '正在查看 ${formatMonthLabel(month)} 账本',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
            Text(
              '回到本月',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 16, color: colors.primary),
          ],
        ),
      ),
    );
  }
}

class _FilteredSubtotalBar extends StatelessWidget {
  const _FilteredSubtotalBar({
    required this.count,
    required this.income,
    required this.expense,
    required this.onClear,
  });

  final int count;
  final double income;
  final double expense;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parts = <String>[
      if (income > 0) '收 ${formatAmount(income, withSymbol: true)}',
      if (expense > 0) '支 ${formatAmount(expense, withSymbol: true)}',
    ];
    final balance = roundMoney(income - expense);
    return Container(
      key: const ValueKey('ledger-subtotal'),
      padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: Radii.shape(Radii.md)
            .copyWith(side: BorderSide(color: colors.cardBorder, width: 0.75)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 3,
                    children: [
                      Text(
                        '共 $count 笔',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (parts.length > 1)
                        Text(
                          '净额 ${formatAmount(balance, withSymbol: true)}',
                          style: TextStyle(
                            fontSize: 13,
                            color: balance < 0 ? colors.expense : colors.text,
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      for (final part in parts)
                        Text(
                          part,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.text2,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Pressable(
            onTap: onClear,
            shape: Radii.pillShape,
            pressedScale: 0.92,
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '清除',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DateGroupSection extends StatelessWidget {
  const _DateGroupSection({
    required this.date,
    required this.today,
    required this.yesterday,
    required this.entries,
    required this.isFirst,
    required this.isLast,
    required this.buildRow,
  });

  final String date;
  final String today;
  final String yesterday;
  final List<LedgerEntry> entries;
  final bool isFirst;
  final bool isLast;
  final Widget Function(LedgerEntry entry) buildRow;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parsed = DateTime.tryParse(date);
    final weekday = parsed == null ? '' : '周${weekdayName(parsed.weekday % 7)}';
    final relativeTag = date == today
        ? '今天'
        : date == yesterday
        ? '昨天'
        : null;
    var dayIncome = 0.0;
    var dayExpense = 0.0;
    for (final entry in entries) {
      if (entry.type == LedgerType.income) {
        dayIncome += entry.amount;
      } else {
        dayExpense += entry.amount;
      }
    }
    final summaryParts = <String>[
      if (dayIncome > 0) '收 ${formatAmount(dayIncome, withSymbol: true)}',
      if (dayExpense > 0) '支 ${formatAmount(dayExpense, withSymbol: true)}',
    ];

    return Padding(
      padding: EdgeInsets.only(top: isFirst ? 2 : 12),
      child: RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (relativeTag != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.5,
                            vertical: 2,
                          ),
                          decoration: ShapeDecoration(
                            color: date == today
                                ? colors.primary
                                : colors.block,
                            shape: Radii.shape(6),
                          ),
                          child: Text(
                            relativeTag,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: date == today
                                  ? colors.onPrimary
                                  : colors.text2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          '${formatDateLabel(date)} · $weekday',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.text2,
                            letterSpacing: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      for (final part in summaryParts)
                        Text(
                          part,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: colors.text3,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            GlassCard(
              radius: Radii.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        indent: 50,
                        color: colors.divider,
                      ),
                    buildRow(entries[i]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

({IconData icon, Color color}) _categoryVisual(
  String category,
  bool isIncome,
  AppColors colors,
) {
  final label = category.trim();
  if (isIncome) {
    if (label == '工资' || label.contains('薪') || label.contains('工资')) {
      return (icon: Icons.account_balance_wallet_rounded, color: colors.income);
    }
    if (label == '奖金' || label.contains('奖') || label.contains('红包')) {
      return (icon: Icons.emoji_events_rounded, color: colors.warning);
    }
    if (label == '兼职' || label.contains('兼职') || label.contains('外快')) {
      return (icon: Icons.work_outline_rounded, color: colors.primary);
    }
    if (label == '报销' || label.contains('报销') || label.contains('退')) {
      return (icon: Icons.receipt_long_rounded, color: const Color(0xFF5856D6));
    }
    return (icon: Icons.savings_outlined, color: colors.income);
  }
  if (label == '餐饮' ||
      label.contains('饭') ||
      label.contains('餐') ||
      label.contains('吃') ||
      label.contains('外卖') ||
      label.contains('咖啡') ||
      label.contains('奶茶')) {
    return (icon: Icons.restaurant_rounded, color: const Color(0xFFFF9500));
  }
  if (label == '交通' ||
      label.contains('车') ||
      label.contains('地铁') ||
      label.contains('公交') ||
      label.contains('油') ||
      label.contains('机票') ||
      label.contains('出行')) {
    return (icon: Icons.directions_transit_rounded, color: colors.primary);
  }
  if (label == '购物' ||
      label.contains('买') ||
      label.contains('购') ||
      label.contains('衣') ||
      label.contains('鞋') ||
      label.contains('数码')) {
    return (icon: Icons.shopping_bag_outlined, color: const Color(0xFFEC4899));
  }
  if (label == '居住' ||
      label == '居家' ||
      label.contains('房') ||
      label.contains('水电') ||
      label.contains('租') ||
      label.contains('居')) {
    return (icon: Icons.home_outlined, color: const Color(0xFF5856D6));
  }
  if (label == '医疗' ||
      label.contains('医') ||
      label.contains('药') ||
      label.contains('健康')) {
    return (icon: Icons.medical_services_outlined, color: colors.expense);
  }
  if (label == '学习' ||
      label.contains('书') ||
      label.contains('课') ||
      label.contains('学')) {
    return (icon: Icons.menu_book_rounded, color: const Color(0xFF0EA5E9));
  }
  if (label == '娱乐' ||
      label.contains('影') ||
      label.contains('游') ||
      label.contains('玩') ||
      label.contains('娱')) {
    return (icon: Icons.sports_esports_rounded, color: const Color(0xFFAF52DE));
  }
  return (icon: Icons.local_offer_outlined, color: colors.text2);
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    this.iconKey,
    required this.linkedHours,
    required this.onTap,
    required this.onLongPressStart,
    required this.onDelete,
    this.managed = false,
    this.deleteLabel = '删除',
  });

  final LedgerEntry entry;
  final String? iconKey;
  final double? linkedHours;
  final VoidCallback onTap;
  final GestureLongPressStartCallback onLongPressStart;
  final VoidCallback onDelete;
  final bool managed;
  final String deleteLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isIncome = entry.type == LedgerType.income;
    final visual = _categoryVisual(entry.category, isIncome, colors);
    return Dismissible(
      key: ValueKey(entry.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Gaps.sm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: ShapeDecoration(
            color: managed ? colors.primary : colors.expense,
            shape: Radii.pillShape,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                managed ? Icons.undo_rounded : Icons.delete_outline_rounded,
                size: 16,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
              Text(
                deleteLabel,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
      child: Semantics(
        button: true,
        label:
            '${entry.category}，${isIncome ? '收入' : '支出'} '
            '${formatAmount(entry.amount)}，${formatDateLabel(entry.date)}'
            '${managed ? '，由结算自动生成' : ''}'
            '${entry.remark.isEmpty ? '' : '，${entry.remark}'}'
            '${entry.mood == null ? '' : '，${expenseMoodLabel(entry.mood!)}'}',
        onTap: onTap,
        customSemanticsActions: {
          CustomSemanticsAction(label: deleteLabel): onDelete,
        },
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: onLongPressStart,
          child: Pressable(
            onTap: onTap,
            shape: Radii.shape(Radii.md),
            pressedScale: 0.985,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  EntityIcon(
                    iconKey:
                        iconKey ??
                        resolveCategoryIconKey(
                          entry.category,
                          isIncome: isIncome,
                        ),
                    size: 40,
                    fallbackIcon: visual.icon,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              entry.category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: colors.text,
                              ),
                            ),
                            if (managed) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: ShapeDecoration(
                                  color: colors.block,
                                  shape: Radii.shape(5),
                                ),
                                child: Text(
                                  '结算同步',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                    color: colors.text3,
                                  ),
                                ),
                              ),
                            ] else if (!isIncome && entry.mood != null) ...[
                              _MoodTinyBadge(mood: entry.mood!),
                            ],
                          ],
                        ),
                        if (entry.remark.isNotEmpty || linkedHours != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (entry.remark.isNotEmpty) entry.remark,
                              if (linkedHours != null)
                                '关联 ${formatHoursValue(linkedHours!)} ${context.unit.name}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: TypeScale.caption,
                              color: colors.text3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.42,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: isIncome ? '+¥' : '-¥',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: isIncome
                                    ? colors.income.withValues(alpha: 0.85)
                                    : colors.text2,
                              ),
                            ),
                            TextSpan(
                              text: formatAmount(
                                entry.amount,
                                withSymbol: false,
                              ),
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: isIncome ? colors.income : colors.text,
                                fontFeatures: tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
    return settings?.entityIconKey(categoryEntityId(_type, category)) ??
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
          const SizedBox(height: Gaps.md),
          _AmountDisplay(
            operand: _operand,
            expression: expression,
            result: _amountText,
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
            ),
          ],
        ],
      ),
      child: _CategoryGrid(
        categories: categories,
        selected: _category,
        iconKeyOf: (category) => _iconKeyOf(settings, category),
        onSelect: (category) {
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
    required this.onPickDate,
    required this.isExpense,
    required this.mood,
    required this.onMoodChanged,
  });

  final String date;
  final TextEditingController remarkController;
  final FocusNode remarkFocus;
  final bool remarkFocused;
  final VoidCallback onPickDate;
  final bool isExpense;
  final ExpenseMood? mood;
  final ValueChanged<ExpenseMood?> onMoodChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inlineMood =
            !remarkFocused &&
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
              child: TextField(
                key: const ValueKey('ledger-remark-field'),
                controller: remarkController,
                focusNode: remarkFocus,
                maxLength: maxLedgerRemarkLength,
                maxLines: 1,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => remarkFocus.unfocus(),
                style: TextStyle(fontSize: 13, color: colors.text),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  counterText: '',
                  hintText: inlineMood ? '备注' : '备注（选填）',
                  hintStyle: TextStyle(fontSize: 13, color: colors.text3),
                ),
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
            if (!remarkFocused && isExpense && !inlineMood) ...[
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

class _MoodTinyBadge extends StatelessWidget {
  const _MoodTinyBadge({required this.mood});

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
  });

  final String operand;
  final String expression;
  final String result;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(16),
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
                fontSize: 20,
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
                    fontSize: 46,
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

/// 3D 微拟物分类网格：中性圆底 + 选中动态主题色细环，末尾是单色线性「管理」。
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
          // 上留 6 下留 8：首行选中蓝圈不再被 GridView 边界硬切。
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
                child: const LineIconBadge(
                  icon: Icons.settings_outlined,
                  size: 52,
                  iconSize: 20,
                ),
              );
            }
            final category = categories[index];
            return _CategoryTile(
              key: ValueKey('ledger-category-$category'),
              label: category,
              selected: category == selected,
              onTap: () => onSelect(category),
              child: EntityIcon(
                iconKey: iconKeyOf(category),
                size: 52,
                selected: category == selected,
              ),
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
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Pressable(
      onTap: onTap,
      haptic: false,
      shape: Radii.shape(Radii.chip),
      pressedScale: 0.94,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.text : colors.text2,
            ),
          ),
        ],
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
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onDot;
  final ValueChanged<String> onOperator;
  final VoidCallback onBackspace;
  final VoidCallback onConfirm;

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
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                for (final key in row)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _buildKey(key),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildKey(String key) {
    switch (key) {
      case 'back':
        return _KeypadKey(
          key: const ValueKey('ledger-key-back'),
          semanticLabel: '退格',
          icon: Icons.backspace_outlined,
          onTap: onBackspace,
        );
      case 'ok':
        return _KeypadKey(
          key: const ValueKey('ledger-key-ok'),
          semanticLabel: '保存',
          label: '保存',
          primary: true,
          onTap: onConfirm,
        );
      case '.':
        return _KeypadKey(
          key: const ValueKey('ledger-key-dot'),
          semanticLabel: '小数点',
          label: '.',
          onTap: onDot,
        );
      case '+':
      case '-':
        return _KeypadKey(
          key: ValueKey('ledger-key-$key'),
          semanticLabel: key == '+' ? '加' : '减',
          label: key,
          emphasized: true,
          onTap: () => onOperator(key),
        );
      default:
        return _KeypadKey(
          key: ValueKey('ledger-key-$key'),
          semanticLabel: key,
          label: key,
          onTap: () => onDigit(key),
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
  });

  final String semanticLabel;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final bool primary;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final background = primary
        ? colors.primary
        : emphasized
        ? colors.inset
        : colors.block;
    final foreground = primary ? colors.onPrimary : colors.text;
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        shape: Radii.shape(Radii.chip),
        pressedScale: 0.94,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: background,
            shape: Radii.shape(Radii.chip),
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
