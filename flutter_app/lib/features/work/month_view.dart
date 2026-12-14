import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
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
import '../../ui/dialog.dart';
import '../../ui/export_sheet.dart';
import '../../ui/glass_menu.dart';
import '../../ui/month_picker.dart';
import '../../ui/pinned_header.dart';
import '../../ui/sheet.dart';
import '../../ui/widgets.dart';
import '../ledger/ledger_view.dart';
import 'budget_panel.dart';
import 'month_detail.dart';
import 'wage_panel.dart';
import 'work_bento_header.dart';

/// 工时主页：今日一体工作台 + 月汇总条 + 可交互月历 + 选中日就地详情。
class MonthView extends ConsumerStatefulWidget {
  const MonthView({super.key, this.onOpenLedger});

  final void Function(String date)? onOpenLedger;

  @override
  ConsumerState<MonthView> createState() => _MonthViewState();
}

class _MonthViewState extends ConsumerState<MonthView> {
  bool _dayFlowOpen = false;
  String? _selectedDate;
  final GlobalKey _selectionKey = GlobalKey();
  bool _editingLayout = false;

  void _openLedger(String date) {
    if (date.compareTo(todayISO()) > 0) return;
    final open = widget.onOpenLedger;
    if (open != null) {
      open(date);
    } else {
      unawaited(showLedgerEditor(context, presetDate: date));
    }
  }

  void _selectDay(String date) {
    setState(() => _selectedDate = date);
    // 小屏或六行月历时，选中日经常落在悬浮导航下方。只滚动实际被挡住的部分。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selection = _selectionKey.currentContext;
      if (selection == null ||
          !mounted ||
          _selectedDate != date ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      final box = selection.findRenderObject();
      final position = Scrollable.maybeOf(selection)?.position;
      if (box is! RenderBox ||
          !box.hasSize ||
          position == null ||
          !position.hasContentDimensions) {
        return;
      }
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      final obscured =
          bottom + pageBottomInset(context) - MediaQuery.sizeOf(context).height;
      if (obscured <= 1) return;
      final target = math.min(
        position.maxScrollExtent,
        position.pixels + obscured,
      );
      if (target <= position.pixels) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(target);
      } else {
        unawaited(
          position.animateTo(
            target,
            duration: Timings.base,
            curve: Curves2.out,
          ),
        );
      }
    });
  }

  void _changeMonth(String next) {
    if (parseMonthKey(next) == null) return;
    final current = ref.read(selectedMonthProvider);
    if (next == current) return;
    setState(() {
      _selectedDate = null;
    });
    ref.read(selectedMonthProvider.notifier).setMonth(next);
  }

  void _quickSaveToday(double value, {bool replace = false}) {
    if (ref.read(archiveReadOnlyProvider)) {
      showArchiveReadOnlyMessage(context);
      return;
    }
    final state = ref.read(appControllerProvider);
    final date = todayISO();
    final record = getRecordByDate(state.records, date);
    if (!kHoursOnly && record?.settled == true) return;
    final nextHours = replace ? value : (record?.hours ?? 0) + value;
    ref
        .read(appControllerProvider.notifier)
        .saveDay(
          date,
          nextHours.clamp(0.0, maxDailyHours).toDouble(),
          record?.remark ?? '',
          workId: record?.workId,
          rate: record?.rate,
          fixedPay: record?.fixedPay,
          settled: false,
        );
    setState(() => _selectedDate = date);
  }

  Future<void> _openDay(String date, {bool directEdit = false}) async {
    if (_dayFlowOpen) return;
    _dayFlowOpen = true;
    try {
      final state = ref.read(appControllerProvider);
      final record = getRecordByDate(state.records, date);
      if (record == null || directEdit) {
        await showDayEditor(context, date, record: record);
      } else {
        final edit = await showDayDetail(context, record);
        if (edit == true && mounted) {
          await showDayEditor(context, record.date, record: record);
        }
      }
    } finally {
      _dayFlowOpen = false;
    }
  }

  String _resolveSelectedDate(
    String month,
    String today,
    List<MonthDay> dates,
    Map<String, WorkDayRecord> recordsByDate,
  ) {
    final current = _selectedDate;
    if (current != null && current.startsWith('$month-')) return current;
    if (today.startsWith('$month-')) return today;
    if (recordsByDate.isNotEmpty) {
      final sorted = recordsByDate.keys.toList()..sort();
      return sorted.last;
    }
    return dates.isNotEmpty ? dates.first.date : today;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    AppSettings? settings;
    try {
      settings = ref.read(settingsProvider);
    } on Object {
      settings = null;
    }
    if (settings != null) {
      final listenable = settings;
      return ListenableBuilder(
        listenable: listenable,
        builder: (context, _) => _buildContent(
          context,
          colors,
          listenable,
          listenable.dashboardCards,
        ),
      );
    }
    return _buildContent(context, colors, null, DashboardCardIds.defaults);
  }

  Widget _buildContent(
    BuildContext context,
    AppColors colors,
    AppSettings? settings,
    List<String> dashboardCards,
  ) {
    final records = ref.watch(recordsProvider);
    final allRecordsByDate = ref.watch(recordsByDateProvider);
    final entries = ref.watch(entriesProvider);
    final profiles = ref.watch(workProfilesProvider);
    final month = ref.watch(selectedMonthProvider);
    final today = todayISO();
    final todayRecord = allRecordsByDate[today];
    final summary = ref.watch(currentMonthWorkSummaryProvider);
    final monthWork = ref.watch(currentMonthWorkViewDataProvider);
    final monthLedger = ref.watch(currentMonthLedgerViewDataProvider);
    final monthPay = monthWork.monthPay;
    final settlement = monthWork.settlement;
    final monthDelta = monthWork.monthDelta;
    final ledgerSummary = monthLedger.summary;
    final todayEntries = month == currentMonthKey()
        ? (monthLedger.entriesByDate[today] ?? const <LedgerEntry>[])
        : [
            for (final entry in entries)
              if (entry.date == today) entry,
          ];
    var todayIncome = 0.0;
    var todayExpense = 0.0;
    for (final entry in todayEntries) {
      if (entry.type == LedgerType.income) {
        todayIncome += entry.amount;
      } else {
        todayExpense += entry.amount;
      }
    }
    final deltaText = monthDelta == null
        ? null
        : '${monthDelta.delta >= 0 ? '↑' : '↓'} 比上月 '
              '${monthDelta.delta >= 0 ? '+' : ''}'
              '${formatHoursValue(monthDelta.delta.abs())} ${context.unit.name}'
              '（${monthDelta.percent >= 0 ? '+' : ''}${monthDelta.percent}%）';
    final dates = monthWork.dates;
    final workdays = monthWork.workdays;
    final recordsByDate = monthWork.recordsByDate;
    final entriesByDate = monthLedger.entriesByDate;
    final activeDate = _resolveSelectedDate(month, today, dates, recordsByDate);
    final activeRecord = recordsByDate[activeDate];
    final activeEntries = entriesByDate[activeDate] ?? const <LedgerEntry>[];

    final visibleDashboardCards = [
      for (final id in dashboardCards)
        if (!kHoursOnly ||
            (id != DashboardCardIds.ledgerBalance &&
                id != DashboardCardIds.todayLedger))
          id,
    ];
    final effectiveDashboardCards = visibleDashboardCards.isEmpty
        ? const [DashboardCardIds.monthQuantity, DashboardCardIds.monthSalary]
        : visibleDashboardCards;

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
                if (month != currentMonthKey()) ...[
                  _PastMonthBanner(
                    month: month,
                    onTap: () => _changeMonth(currentMonthKey()),
                  ),
                  const SizedBox(height: Gaps.sm),
                ],
                if (_editingLayout && settings != null)
                  _DashboardLayoutEditor(
                    cards: effectiveDashboardCards,
                    labelOf: (id) => _dashboardCardLabel(context, id),
                    onChanged: (next) {
                      unawaited(settings.setDashboardCards(next));
                      if (mounted) setState(() {});
                    },
                    onDone: () => setState(() => _editingLayout = false),
                  )
                else
                  RepaintBoundary(
                    child: WorkBentoHeader(
                      showToday: month == currentMonthKey(),
                      date: today,
                      record: todayRecord,
                      profiles: profiles,
                      income: todayIncome,
                      expense: todayExpense,
                      entryCount: todayEntries.length,
                      summary: summary,
                      ledgerSummary: ledgerSummary,
                      cards: effectiveDashboardCards,
                      todayEntries: todayEntries,
                      monthPay: monthPay,
                      settlement: settlement,
                      workdays: workdays,
                      onOpenLedger: kHoursOnly
                          ? null
                          : () => _openLedger(today),
                      onOpenToday: () => _openDay(today, directEdit: true),
                      onQuickAmount: _quickSaveToday,
                      onOpenMonthDetail: () => showMonthDetail(context, month),
                      onOpenWage: kHoursOnly
                          ? () => showMonthDetail(context, month)
                          : () => showWagePanel(context, month),
                      onOpenWorkManager: () => showWorkManager(context),
                      deltaText: deltaText,
                      deltaColor: monthDelta != null && monthDelta.delta >= 0
                          ? colors.income
                          : colors.expense,
                    ),
                  ),
                const SizedBox(height: Gaps.cardGap),
                // 首进错峰最后一档：日历卡是工时页的主视觉，最后落位。
                RepaintBoundary(
                  child: RevealOnMount(
                    delay: Timings.base,
                    child: _SwipeableCalendar(
                      month: month,
                      allRecords: records,
                      allEntries: entries,
                      today: today,
                      selectedDate: activeDate,
                      onTapDate: (date) {
                        HapticFeedback.selectionClick();
                        if (date == activeDate && date.compareTo(today) <= 0) {
                          _openDay(date);
                        } else {
                          _selectDay(date);
                        }
                      },
                      onLongPressDate: (date, globalPos) => _showDayContextMenu(
                        context,
                        date: date,
                        record: recordsByDate[date],
                        globalPosition: globalPos,
                      ),
                      onOpenDetail: () => showMonthDetail(context, month),
                      onSelectMonth: _changeMonth,
                    ),
                  ),
                ),
                const SizedBox(height: Gaps.cardGap),
                AnimatedSwitcher(
                  key: _selectionKey,
                  duration: motionDuration(
                    Timings.fast,
                    disableAnimations:
                        MediaQuery.maybeDisableAnimationsOf(context) ?? false,
                  ),
                  switchInCurve: Curves2.linear,
                  switchOutCurve: Curves2.linear,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      for (final child in previousChildren)
                        ExcludeSemantics(child: IgnorePointer(child: child)),
                      ?currentChild,
                    ],
                  ),
                  transitionBuilder: (child, animation) {
                    final fade = animation.drive(
                      CurveTween(curve: Curves2.out),
                    );
                    final slide =
                        Tween<Offset>(
                          begin: const Offset(0, 0.04),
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
                  child: _SelectedDayCard(
                    key: ValueKey('selected-day-$activeDate'),
                    date: activeDate,
                    isToday: activeDate == today,
                    record: activeRecord,
                    entries: activeEntries,
                    profiles: profiles,
                    onEdit: () => _openDay(activeDate, directEdit: true),
                    onDetail: activeRecord == null
                        ? null
                        : () => _openDay(activeDate),
                    onAddLedger: kHoursOnly
                        ? null
                        : () => _openLedger(activeDate),
                  ),
                ),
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
            title: context.unit.quantity,
            animateTitle: true,
            titleHint: '长按切换计量单位',
            onTitleLongPress: settings == null
                ? null
                : (pos) => _showUnitMenu(context, settings, pos),
            actions: [
              if (_editingLayout)
                Pressable(
                  onTap: () => setState(() => _editingLayout = false),
                  shape: Radii.pillShape,
                  pressedScale: 0.94,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: colors.primary,
                      shape: Radii.pillShape,
                    ),
                    child: Text(
                      '完成',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onPrimary,
                      ),
                    ),
                  ),
                )
              else ...[
                GlassActionGroup(
                  height: 44,
                  children: [
                    MonthSwitchPill(
                      month: month,
                      embedded: true,
                      onChanged: _changeMonth,
                      onPick: () async {
                        final picked = await showMonthPicker(
                          context,
                          initialMonth: month,
                        );
                        if (picked != null && context.mounted) {
                          _changeMonth(picked);
                        }
                      },
                    ),
                    GlassMenuButton(
                      clustered: true,
                      tooltip: '更多操作',
                      items: [
                        GlassMenuAction(
                          label: '导出本月数据',
                          icon: Icons.download_rounded,
                          onSelected: () => showExportSheet(
                            context,
                            month: month,
                            records: records,
                            entries: entries,
                            includeLedger: !kHoursOnly,
                          ),
                        ),
                        if (!kHoursOnly && activeDate.compareTo(today) <= 0)
                          GlassMenuAction(
                            label: '快速记一笔账',
                            icon: Icons.add_card_rounded,
                            onSelected: () => _openLedger(activeDate),
                          ),
                        GlassMenuAction(
                          label: kHoursOnly
                              ? '工作类型管理'
                              : '工作与${context.unit.rateName}',
                          icon: Icons.work_outline_rounded,
                          dividerBefore: true,
                          sectionTitle: '快捷管理',
                          onSelected: () => showWorkManager(context),
                        ),
                        if (!kHoursOnly) ...[
                          GlassMenuAction(
                            label: '工资结算明细',
                            icon: Icons.payments_outlined,
                            onSelected: () => showWagePanel(context, month),
                          ),
                          GlassMenuAction(
                            label: '预算与月目标',
                            icon: Icons.track_changes_rounded,
                            onSelected: () => showBudgetPanel(context),
                          ),
                        ],
                        if (settings != null)
                          GlassMenuAction(
                            label: '首页指标卡',
                            subtitle: '已启用 ${effectiveDashboardCards.length} 项',
                            icon: Icons.dashboard_customize_outlined,
                            dividerBefore: true,
                            children: [
                              GlassMenuAction(
                                label: '编辑顺序与卡片',
                                icon: Icons.drag_indicator_rounded,
                                onSelected: () =>
                                    setState(() => _editingLayout = true),
                              ),
                              for (final cardId in DashboardCardIds.all)
                                if (!kHoursOnly ||
                                    (cardId != DashboardCardIds.ledgerBalance &&
                                        cardId != DashboardCardIds.todayLedger))
                                  GlassMenuAction(
                                    label: _dashboardCardLabel(context, cardId),
                                    selected: effectiveDashboardCards.contains(
                                      cardId,
                                    ),
                                    onSelected: () {
                                      final next = List<String>.of(
                                        effectiveDashboardCards,
                                      );
                                      if (next.contains(cardId)) {
                                        if (next.length > 1) {
                                          next.remove(cardId);
                                        }
                                      } else {
                                        next.add(cardId);
                                      }
                                      unawaited(
                                        settings.setDashboardCards(next),
                                      );
                                      if (mounted) setState(() {});
                                    },
                                  ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _showUnitMenu(
    BuildContext context,
    AppSettings settings,
    Offset globalPosition,
  ) {
    final current = settings.measureUnit;
    unawaited(
      showDropletGlassMenu(
        context,
        anchorOffset: globalPosition,
        preferRightAlign: false,
        items: [
          for (var i = 0; i < MeasureUnit.presets.length; i++)
            GlassMenuAction(
              label:
                  '${MeasureUnit.presets[i].quantity}（${MeasureUnit.presets[i].name}）',
              sectionTitle: i == 0 ? '切换计量单位' : null,
              selected: MeasureUnit.presets[i].id == current.id,
              onSelected: () {
                unawaited(settings.setMeasureUnit(MeasureUnit.presets[i]));
              },
            ),
        ],
      ),
    );
  }

  String _dashboardCardLabel(BuildContext context, String cardId) {
    return switch (cardId) {
      DashboardCardIds.monthQuantity => '本月${context.unit.quantity}',
      DashboardCardIds.monthSalary => kHoursOnly ? '本月出勤' : '本月工资',
      DashboardCardIds.ledgerBalance => '本月结余',
      DashboardCardIds.todayLedger => '今日账目',
      _ => cardId,
    };
  }

  void _showDayContextMenu(
    BuildContext context, {
    required String date,
    required WorkDayRecord? record,
    required Offset globalPosition,
  }) {
    if (date.compareTo(todayISO()) > 0) return;
    HapticFeedback.mediumImpact();
    setState(() => _selectedDate = date);
    final settled = !kHoursOnly && record?.settled == true;
    final quickFull = context.unit.quickSteps.last;
    final items = <GlassMenuAction>[
      if (record == null)
        GlassMenuAction(
          label: '一键记 ${formatHoursValue(quickFull)}${context.unit.short}',
          icon: Icons.bolt_rounded,
          onSelected: () {
            if (ref.read(archiveReadOnlyProvider)) {
              showArchiveReadOnlyMessage(context);
              return;
            }
            ref
                .read(appControllerProvider.notifier)
                .saveDay(date, quickFull, '');
          },
        ),
      if (record != null)
        GlassMenuAction(
          label: '查看详情',
          icon: Icons.visibility_outlined,
          onSelected: () => _openDay(date),
        ),
      GlassMenuAction(
        label: record == null ? '记一笔${context.unit.quantity}' : '编辑记录',
        icon: Icons.edit_outlined,
        onSelected: () => _openDay(date, directEdit: true),
      ),
      if (!kHoursOnly && record != null && record.hours > 0)
        GlassMenuAction(
          label: settled ? '撤销结算' : '标记已结算',
          icon: settled
              ? Icons.undo_rounded
              : Icons.check_circle_outline_rounded,
          onSelected: () {
            if (ref.read(archiveReadOnlyProvider)) {
              showArchiveReadOnlyMessage(context);
              return;
            }
            HapticFeedback.selectionClick();
            ref
                .read(appControllerProvider.notifier)
                .setRecordSettled(date, !settled);
          },
        ),
      if (!kHoursOnly)
        GlassMenuAction(
          label: '记一笔账',
          icon: Icons.add_card_rounded,
          onSelected: () => _openLedger(date),
        ),
      if (record != null)
        GlassMenuAction(
          label: '删除记录',
          icon: Icons.delete_outline_rounded,
          danger: true,
          dividerBefore: true,
          onSelected: () async {
            if (ref.read(archiveReadOnlyProvider)) {
              showArchiveReadOnlyMessage(context);
              return;
            }
            final confirmed = await showConfirmDialog(
              context,
              title: '删除 ${formatDateLabel(date)} 的记录？',
              description: kHoursOnly ? '删除后可随时重新补录。' : '已结算的工资账目也会一并移除。',
              confirmLabel: '删除',
              danger: true,
            );
            if (confirmed == true && mounted) {
              ref.read(appControllerProvider.notifier).deleteDay(date);
            }
          },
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
}

class _PastMonthBanner extends StatelessWidget {
  const _PastMonthBanner({required this.month, required this.onTap});

  final String month;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isFuture = month.compareTo(currentMonthKey()) > 0;
    return GlassCard(
      flat: true,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Icon(
            isFuture ? Icons.event_outlined : Icons.history_rounded,
            size: 17,
            color: colors.text2,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isFuture
                  ? '正在查看 ${formatMonthLabel(month)} 未来月份'
                  : '正在查看 ${formatMonthLabel(month)} 历史记录',
              style: TextStyle(fontSize: 13, color: colors.text2),
            ),
          ),
          Pressable(
            onTap: onTap,
            shape: Radii.shape(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: ShapeDecoration(
                color: colors.primaryContainer,
                shape: Radii.shape(8),
              ),
              child: Text(
                '回到本月',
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
}

class _SelectedDayCard extends StatelessWidget {
  const _SelectedDayCard({
    super.key,
    required this.date,
    required this.isToday,
    required this.record,
    required this.entries,
    required this.profiles,
    required this.onEdit,
    required this.onDetail,
    required this.onAddLedger,
  });

  final String date;
  final bool isToday;
  final WorkDayRecord? record;
  final List<LedgerEntry> entries;
  final List<WorkProfile> profiles;
  final VoidCallback onEdit;
  final VoidCallback? onDetail;
  final VoidCallback? onAddLedger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parsed = DateTime.tryParse(date);
    final weekday = parsed == null ? '' : '周${weekdayName(parsed.weekday % 7)}';
    final pay = record == null ? 0.0 : recordPay(record!, profiles);
    final settled = !kHoursOnly && record?.settled == true;
    final workName = record == null ? '' : workNameOf(record!, profiles);
    final isFuture = date.compareTo(todayISO()) > 0;

    var netLedger = 0.0;
    for (final entry in entries) {
      netLedger += entry.type == LedgerType.income
          ? entry.amount
          : -entry.amount;
    }

    return GlassCard(
      onTap: isFuture ? null : (onDetail ?? onEdit),
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${formatDateLabel(date)} $weekday',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                      ),
                    ),
                    if (isToday) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: ShapeDecoration(
                          color: colors.primaryContainer,
                          shape: Radii.pillShape,
                        ),
                        child: Text(
                          '今天',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                    if (settled) ...[
                      Text(
                        '已结算',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.income,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (!isFuture) ...[
                if (onAddLedger != null)
                  _InlineAction(
                    label: '记账',
                    icon: Icons.add_rounded,
                    onTap: onAddLedger!,
                  ),
                const SizedBox(width: 4),
                _InlineAction(
                  label: record == null ? '记录' : '编辑',
                  icon: record == null
                      ? Icons.add_task_rounded
                      : Icons.edit_rounded,
                  primary: record == null,
                  onTap: onEdit,
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          if (isFuture)
            Text(
              '未来日期暂不可录入${context.unit.quantity}',
              style: TextStyle(fontSize: 12.5, color: colors.text3),
            )
          else if (record == null && (kHoursOnly || entries.isEmpty))
            Text(
              kHoursOnly
                  ? '暂无${context.unit.quantity}记录，点右上角或再点日历快速录入。'
                  : '暂无${context.unit.quantity}或账目，点右上角或再点日历快速录入。',
              style: TextStyle(fontSize: 12.5, color: colors.text3),
            )
          else ...[
            Wrap(
              spacing: 10,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                if (record != null)
                  Text(
                    record!.hours == 0
                        ? '休息日'
                        : '${formatHoursValue(record!.hours)} ${context.unit.name}'
                              '${!kHoursOnly && pay > 0 ? ' · ${formatAmount(pay, withSymbol: true)}' : ''}'
                              '${workName.isNotEmpty ? ' · $workName' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                      fontFeatures: tabularFigures,
                    ),
                  )
                else
                  Text(
                    '未记录${context.unit.quantity}',
                    style: TextStyle(fontSize: 12.5, color: colors.text3),
                  ),
                if (!kHoursOnly && entries.isNotEmpty)
                  Wrap(
                    spacing: 5,
                    runSpacing: 2,
                    children: [
                      Text(
                        '账目 ${entries.length} 笔',
                        style: TextStyle(fontSize: 12, color: colors.text2),
                      ),
                      Text(
                        '${netLedger >= 0 ? '+' : ''}${formatAmount(netLedger, withSymbol: true)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: netLedger >= 0
                              ? colors.income
                              : colors.expense,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (record != null && record!.remark.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                record!.remark,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.text2),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _InlineAction extends StatelessWidget {
  const _InlineAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = Radii.pillShape;
    return Pressable(
      onTap: onTap,
      shape: shape,
      pressedScale: 0.92,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: ShapeDecoration(
          color: primary
              ? colors.primaryContainer
              : (colors.isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : colors.block),
          shape: shape.copyWith(
            side: BorderSide(
              color: primary
                  ? colors.primary.withValues(
                      alpha: colors.isDark ? 0.24 : 0.14,
                    )
                  : colors.cardBorder.withValues(
                      alpha: colors.isDark ? 0.65 : 0.55,
                    ),
              width: 0.75,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: primary ? colors.primary : colors.text2,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: primary ? colors.primary : colors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const int _calendarTotalMonths = (maxSupportedYear - minSupportedYear + 1) * 12;

int _monthKeyToIndex(String monthKey) {
  final parsed = parseMonthKey(monthKey);
  if (parsed == null) return _monthKeyToIndex(currentMonthKey());
  final index = (parsed.year - minSupportedYear) * 12 + (parsed.month - 1);
  return index.clamp(0, _calendarTotalMonths - 1);
}

String _indexToMonthKey(int index) {
  final clamped = index.clamp(0, _calendarTotalMonths - 1);
  final year = minSupportedYear + clamped ~/ 12;
  final month = (clamped % 12) + 1;
  return '$year-${pad2(month)}';
}

/// 原生日历级阻尼弹簧分页物理：轻扫即翻月、无多余回弹过冲、全程可打断。
class _CalendarPageScrollPhysics extends PageScrollPhysics {
  const _CalendarPageScrollPhysics({super.parent});

  @override
  _CalendarPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _CalendarPageScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 0.72,
    stiffness: 270,
    ratio: 1.04,
  );

  @override
  double get minFlingVelocity => 140;
}

/// 固定外框 + 固定星期行 + 内部真 PageView 丝滑平移月历。
class _SwipeableCalendar extends StatefulWidget {
  const _SwipeableCalendar({
    required this.month,
    required this.allRecords,
    required this.allEntries,
    required this.today,
    required this.selectedDate,
    required this.onTapDate,
    required this.onLongPressDate,
    required this.onOpenDetail,
    required this.onSelectMonth,
  });

  final String month;
  final List<WorkDayRecord> allRecords;
  final List<LedgerEntry> allEntries;
  final String today;
  final String selectedDate;
  final ValueChanged<String> onTapDate;
  final void Function(String date, Offset globalPosition) onLongPressDate;
  final VoidCallback onOpenDetail;
  final ValueChanged<String> onSelectMonth;

  @override
  State<_SwipeableCalendar> createState() => _SwipeableCalendarState();
}

class _SwipeableCalendarState extends State<_SwipeableCalendar> {
  late int _currentIndex = _monthKeyToIndex(widget.month);
  late final PageController _pageController = PageController(
    initialPage: _currentIndex,
  );
  late final ValueNotifier<double> _rowCountNotifier = ValueNotifier<double>(
    _weekRowCount(_currentIndex).toDouble(),
  );
  int? _programmaticTarget;
  int _syncToken = 0;

  final Map<String, List<MonthDay>> _datesCache = {};
  Map<String, Map<String, WorkDayRecord>> _recordsByMonth = const {};
  Map<String, Map<String, List<LedgerEntry>>> _entriesByMonth = const {};

  @override
  void initState() {
    super.initState();
    _rebuildRecordIndex();
    _rebuildEntryIndex();
    _pageController.addListener(_syncRowCount);
  }

  @override
  void didUpdateWidget(covariant _SwipeableCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.allRecords, widget.allRecords)) {
      _rebuildRecordIndex();
    }
    if (!identical(oldWidget.allEntries, widget.allEntries)) {
      _rebuildEntryIndex();
    }
    if (oldWidget.today != widget.today) {
      _datesCache.clear();
    }
    if (oldWidget.month != widget.month) {
      final target = _monthKeyToIndex(widget.month);
      if (target != _currentIndex) {
        _syncExternalPage(target);
      }
    }
  }

  @override
  void dispose() {
    _pageController.removeListener(_syncRowCount);
    _rowCountNotifier.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _syncRowCount() {
    if (!_pageController.hasClients ||
        !_pageController.position.hasContentDimensions) {
      return;
    }
    final page = _pageController.page ?? _currentIndex.toDouble();
    final left = page.floor().clamp(0, _calendarTotalMonths - 1);
    final right = page.ceil().clamp(0, _calendarTotalMonths - 1);
    final fraction = (page - left).clamp(0.0, 1.0);
    final nextRows = lerpDouble(
      _weekRowCount(left).toDouble(),
      _weekRowCount(right).toDouble(),
      fraction,
    )!;
    if ((nextRows - _rowCountNotifier.value).abs() > 0.001) {
      _rowCountNotifier.value = nextRows;
    }
  }

  void _rebuildRecordIndex() {
    final grouped = <String, Map<String, WorkDayRecord>>{};
    for (final record in widget.allRecords) {
      if (record.date.length < 7) continue;
      final monthKey = record.date.substring(0, 7);
      (grouped[monthKey] ??= <String, WorkDayRecord>{})[record.date] = record;
    }
    _recordsByMonth = grouped;
  }

  void _rebuildEntryIndex() {
    final grouped = <String, Map<String, List<LedgerEntry>>>{};
    for (final entry in widget.allEntries) {
      if (entry.date.length < 7) continue;
      final monthKey = entry.date.substring(0, 7);
      final byDate = grouped[monthKey] ??= <String, List<LedgerEntry>>{};
      (byDate[entry.date] ??= <LedgerEntry>[]).add(entry);
    }
    _entriesByMonth = grouped;
  }

  List<MonthDay> _datesFor(String monthKey) {
    return _datesCache.putIfAbsent(monthKey, () => getMonthDates(monthKey));
  }

  int _weekRowCount(int index) {
    final dates = _datesFor(_indexToMonthKey(index));
    if (dates.isEmpty) return 5;
    final leadingBlanks = (dates.first.weekday + 6) % 7;
    return ((leadingBlanks + dates.length) / 7).ceil().clamp(4, 6);
  }

  void _syncExternalPage(int target) {
    _currentIndex = target;
    if (!_pageController.hasClients) return;
    final currentPage = _pageController.page ?? target.toDouble();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final token = ++_syncToken;
    if (disable || (currentPage - target).abs() > 3) {
      _programmaticTarget = null;
      _pageController.jumpToPage(target);
      return;
    }
    _programmaticTarget = target;
    unawaited(
      _pageController
          .animateToPage(
            target,
            duration: Timings.slow,
            curve: LiquidSprings.smoothCurve,
          )
          .whenComplete(() {
            if (mounted && token == _syncToken) {
              _programmaticTarget = null;
            }
          }),
    );
  }

  void _handlePageChanged(int index) {
    if (_programmaticTarget != null) {
      if (index == _programmaticTarget) {
        _programmaticTarget = null;
      }
      return;
    }
    if (index == _currentIndex) return;
    _currentIndex = index;
    HapticFeedback.selectionClick();
    widget.onSelectMonth(_indexToMonthKey(index));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
    final cellExtent = 44.0 * textScale;
    const rowGap = 4.0;
    final viewportHeight = 6 * cellExtent + 5 * rowGap;
    final currentRecords = _recordsByMonth[widget.month] ?? const {};
    final recordedCount = currentRecords.values
        .where((r) => r.hours > 0)
        .length;

    return GlassCard(
      radius: Radii.hero,
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 12),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Text(
                  '本月日历',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '已记 $recordedCount 天',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.text3,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ),
                Pressable(
                  onTap: widget.onOpenDetail,
                  shape: Radii.shape(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '月明细',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.primary,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 15,
                          color: colors.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        const ['一', '二', '三', '四', '五', '六', '日'][i],
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: i >= 5
                              ? colors.text3.withValues(alpha: 0.72)
                              : colors.text3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Divider(height: 1, thickness: 0.5, color: colors.divider),
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<double>(
            valueListenable: _rowCountNotifier,
            builder: (context, rows, child) {
              final height = rows * cellExtent + (rows - 1) * rowGap;
              return SizedBox(
                height: height,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: viewportHeight,
                    maxHeight: viewportHeight,
                    child: child,
                  ),
                ),
              );
            },
            child: PageView.builder(
              controller: _pageController,
              physics: const _CalendarPageScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              itemCount: _calendarTotalMonths,
              onPageChanged: _handlePageChanged,
              itemBuilder: (context, index) {
                final monthKey = _indexToMonthKey(index);
                final dates = _datesFor(monthKey);
                final records = _recordsByMonth[monthKey] ?? const {};
                final entries = _entriesByMonth[monthKey] ?? const {};
                final leadingBlanks = dates.isEmpty
                    ? 0
                    : (dates.first.weekday + 6) % 7;
                // 每页自带左右 12dp 边距，滑动切月时天然形成 24dp 视觉间隔，避免前后月数字混排。
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: RepaintBoundary(
                    child: GridView.builder(
                      key: ValueKey('calendar-grid-$monthKey'),
                      primary: false,
                      padding: EdgeInsets.zero,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: leadingBlanks + dates.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: rowGap,
                        crossAxisSpacing: 3,
                        mainAxisExtent: cellExtent,
                      ),
                      itemBuilder: (context, cellIndex) {
                        if (cellIndex < leadingBlanks) {
                          return const SizedBox.shrink();
                        }
                        final day = dates[cellIndex - leadingBlanks];
                        return _CalendarCell(
                          day: day,
                          record: records[day.date],
                          entries: entries[day.date] ?? const [],
                          isToday: day.date == widget.today,
                          isSelected: day.date == widget.selectedDate,
                          isFuture: day.date.compareTo(widget.today) > 0,
                          isWeekend: day.weekday == 0 || day.weekday == 6,
                          onTap: () => widget.onTapDate(day.date),
                          onLongPress: (pos) =>
                              widget.onLongPressDate(day.date, pos),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Divider(height: 1, thickness: 0.7, color: colors.divider),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 5,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    if (!kHoursOnly) ...[
                      _CalendarLegendDot(color: colors.income, label: '收入'),
                      _CalendarLegendDot(color: colors.expense, label: '支出'),
                      _CalendarLegendDot(
                        color: colors.income,
                        label: '已结算',
                        pill: true,
                      ),
                    ],
                    _CalendarLegendDot(
                      color: colors.warning,
                      label: context.unit.id == 'hours' ? '加班' : '超额',
                      pill: true,
                    ),
                  ],
                ),
                Text(
                  '左右滑动切月 · 长按快记',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 10.5, color: colors.text3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarLegendDot extends StatelessWidget {
  const _CalendarLegendDot({
    required this.color,
    required this.label,
    this.pill = false,
  });

  final Color color;
  final String label;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pill)
          Container(
            width: 9,
            height: 9,
            decoration: ShapeDecoration(
              color: color.withValues(alpha: colors.isDark ? 0.26 : 0.18),
              shape: Radii.shape(3).copyWith(
                side: BorderSide(
                  color: color.withValues(alpha: 0.55),
                  width: 0.75,
                ),
              ),
            ),
          )
        else
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: colors.text3)),
      ],
    );
  }
}

class _CalendarCell extends StatelessWidget {
  const _CalendarCell({
    required this.day,
    required this.record,
    required this.entries,
    required this.isToday,
    required this.isSelected,
    required this.isFuture,
    required this.isWeekend,
    required this.onTap,
    required this.onLongPress,
  });

  final MonthDay day;
  final WorkDayRecord? record;
  final List<LedgerEntry> entries;
  final bool isToday;
  final bool isSelected;
  final bool isFuture;
  final bool isWeekend;
  final VoidCallback onTap;
  final ValueChanged<Offset> onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasRecord = record != null;
    final hours = record?.hours ?? 0;
    final isRest = hasRecord && hours == 0;
    final isSettled = !kHoursOnly && record?.settled == true;
    final dailyThreshold = context.unit.quickSteps.last;
    final isOvertime = hours > dailyThreshold;

    var income = 0.0;
    var expense = 0.0;
    for (final entry in entries) {
      if (entry.type == LedgerType.income) {
        income += entry.amount;
      } else {
        expense += entry.amount;
      }
    }

    // 微光热力月历：
    // - 过去空日柔和浅灰底、未来空日更轻浅底（保持七列矩阵完整不断裂）；
    // - 有工时日按占比呈现三档柔和主题色微光填充，且无多余彩色细线框；
    // - 仅「选中日 / 今天」保留克制主题描边，已结算右上角绿点、加班左上角琥珀点，杜绝蓝底橙字红点撞色。
    final hasWorkHours = hasRecord && hours > 0;
    final heatLevel = !hasWorkHours
        ? 0
        : hours >= dailyThreshold
        ? 3
        : hours > dailyThreshold * 0.5
        ? 2
        : 1;
    final heatAlpha = switch (heatLevel) {
      1 => colors.isDark ? 0.12 : 0.08,
      2 => colors.isDark ? 0.21 : 0.15,
      3 => colors.isDark ? 0.30 : 0.23,
      _ => 0.0,
    };
    final raised = hasRecord || isToday || isSelected;
    final ghostFuture = isFuture && !raised;
    final Color cellBg;
    if (hasWorkHours) {
      cellBg = Color.alphaBlend(
        colors.primary.withValues(alpha: heatAlpha),
        colors.card,
      );
    } else if (raised) {
      cellBg = colors.card;
    } else if (ghostFuture) {
      cellBg = colors.isDark
          ? Colors.white.withValues(alpha: 0.024)
          : colors.block.withValues(alpha: 0.32);
    } else {
      cellBg = colors.isDark
          ? Colors.white.withValues(alpha: 0.05)
          : colors.block.withValues(alpha: 0.58);
    }
    final showAccentBar = isToday || isSelected;

    // 高档微光底上保证数字与工时高对比可读（兼顾浅色与深色高亮自定义色）。
    final cellLum = cellBg.computeLuminance();
    final highHeat = heatLevel == 3;
    final highHeatNeedsWhite = highHeat && !colors.isDark && cellLum < 0.38;
    final highHeatNeedsDark = highHeat && colors.isDark && cellLum > 0.54;
    final dayColor = isFuture
        ? colors.text3.withValues(alpha: 0.62)
        : highHeatNeedsWhite
        ? Colors.white
        : highHeatNeedsDark
        ? const Color(0xFF0F172A)
        : (isToday || isSelected)
        ? colors.primary
        : isWeekend
        ? colors.text2
        : colors.text;

    final hoursColor = isRest
        ? colors.text3
        : highHeatNeedsWhite
        ? Colors.white.withValues(alpha: 0.90)
        : highHeatNeedsDark
        ? const Color(0xFF0F172A).withValues(alpha: 0.85)
        : isSettled
        ? colors.income
        : heatLevel >= 2
        ? (colors.isDark ? colors.text : colors.primary)
        : colors.text2;

    final BorderSide cellSide = isSelected
        ? BorderSide(
            color: colors.primary.withValues(
              alpha: colors.isDark ? 0.72 : 0.58,
            ),
            width: 1.35,
          )
        : isToday
        ? BorderSide(
            color: colors.primary.withValues(
              alpha: colors.isDark ? 0.42 : 0.32,
            ),
            width: 0.95,
          )
        : BorderSide.none;

    final cellShape = Radii.shape(12);
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${day.day}日',
      value: [
        if (isToday) '今天',
        if (isFuture) '未来日期',
        if (isRest) '休息日',
        if (hasWorkHours) '${formatHoursValue(hours)}${context.unit.name}',
        if (isSettled) '已结算',
        if (!kHoursOnly && income > 0) '收入${formatAmount(income)}元',
        if (!kHoursOnly && expense > 0) '支出${formatAmount(expense)}元',
      ].join('，'),
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onLongPressStart: isFuture
            ? null
            : (details) => onLongPress(details.globalPosition),
        child: Pressable(
          onTap: onTap,
          haptic: false,
          shape: cellShape,
          pressedScale: 0.92,
          child: _LazyDecoratedBox(
            decoration: ShapeDecoration(
              color: cellBg,
              shape: cellShape.copyWith(side: cellSide),
              shadows: (isSelected || isToday)
                  ? [
                      BoxShadow(
                        color: colors.primary.withValues(
                          alpha: colors.isDark ? 0.16 : 0.09,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Stack(
              children: [
                if (isOvertime)
                  Positioned(
                    top: 4.5,
                    left: 4.5,
                    child: Container(
                      width: 4.5,
                      height: 4.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.warning,
                      ),
                    ),
                  ),
                if (isSettled)
                  Positioned(
                    top: 4.5,
                    right: 4.5,
                    child: Container(
                      width: 4.5,
                      height: 4.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF4CD98C), Color(0xFF1F9D63)],
                        ),
                      ),
                    ),
                  ),
                Center(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      2,
                      showAccentBar ? 0 : 1,
                      2,
                      hasRecord ? 6.5 : (showAccentBar ? 6 : 2),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.08,
                            fontWeight: (isToday || isSelected)
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: dayColor,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                        if (hasRecord) ...[
                          const SizedBox(height: 1),
                          SizedBox(
                            height: 10.5,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                isRest
                                    ? '休'
                                    : '${formatHoursValue(hours)}${context.unit.short}',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  height: 1.0,
                                  fontWeight: FontWeight.w600,
                                  color: hoursColor,
                                  fontFeatures: tabularFigures,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showAccentBar)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 3.5,
                    child: Center(
                      child: Container(
                        width: 12,
                        height: 2.4,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  )
                else if (!kHoursOnly && (income > 0 || expense > 0))
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 2.5,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (income > 0) _CellDot(color: colors.income),
                        if (expense > 0) _CellDot(color: colors.expense),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// FlClash 风格首页卡片原位编辑区：轻摇摆（3.6s 周期 ±0.7° / 1.25dp）、
/// 拖动抬起 1.03× 缩放 + 阴影、角落移除徽标与底部可添加卡池。
class _DashboardLayoutEditor extends StatefulWidget {
  const _DashboardLayoutEditor({
    required this.cards,
    required this.labelOf,
    required this.onChanged,
    required this.onDone,
  });

  final List<String> cards;
  final String Function(String id) labelOf;
  final ValueChanged<List<String>> onChanged;
  final VoidCallback onDone;

  @override
  State<_DashboardLayoutEditor> createState() => _DashboardLayoutEditorState();
}

class _DashboardLayoutEditorState extends State<_DashboardLayoutEditor>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _swaysPerLoop = [6, 7, 5];
  static const _swayPhaseStep = 1.7;
  static const _swayTurn = 0.7 * math.pi / 180;
  static const _swayBob = 1.25;
  static const _liftGrowth = 0.03;

  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: Timings.toast * 9,
  );
  bool _tickerEnabled = true;
  bool _disable = false;
  bool _appResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncSway();
  }

  void _syncSway() {
    if (_disable || !_tickerEnabled || !_appResumed) {
      _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncSway();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sway.dispose();
    super.dispose();
  }

  IconData _iconOf(String cardId) => switch (cardId) {
    DashboardCardIds.monthSalary =>
      kHoursOnly ? Icons.calendar_today_outlined : Icons.payments_outlined,
    DashboardCardIds.ledgerBalance => Icons.account_balance_wallet_outlined,
    DashboardCardIds.todayLedger => Icons.receipt_long_outlined,
    _ => Icons.schedule_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final available = [
      for (final id in DashboardCardIds.all)
        if (!widget.cards.contains(id) &&
            (!kHoursOnly ||
                (id != DashboardCardIds.ledgerBalance &&
                    id != DashboardCardIds.todayLedger)))
          id,
    ];

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.dashboard_customize_outlined,
                size: 16,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                '编辑首页指标卡',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: colors.text,
                ),
              ),
              const Spacer(),
              Text(
                '拖动排序',
                style: TextStyle(fontSize: 11.5, color: colors.text3),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: widget.cards.length,
            onReorderItem: (oldIndex, newIndex) {
              HapticFeedback.selectionClick();
              final next = List<String>.of(widget.cards);
              final item = next.removeAt(oldIndex);
              next.insert(newIndex, item);
              widget.onChanged(next);
            },
            proxyDecorator: (child, index, animation) {
              return AnimatedBuilder(
                animation: animation,
                builder: (context, inner) {
                  final t = Curves2.out.transform(animation.value);
                  return Transform.scale(
                    scale: 1.0 + _liftGrowth * t,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: Radii.shape(Radii.md),
                        shadows: [
                          for (final shadow in context.floatingShadows)
                            shadow.copyWith(
                              color: shadow.color.withValues(
                                alpha: shadow.color.a * t,
                              ),
                            ),
                        ],
                      ),
                      child: inner,
                    ),
                  );
                },
                child: child,
              );
            },
            itemBuilder: (context, index) {
              final id = widget.cards[index];
              final canRemove = widget.cards.length > 1;
              final row = Container(
                margin: const EdgeInsets.only(bottom: 8),
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: ShapeDecoration(
                  color: colors.block,
                  shape: Radii.shape(Radii.md),
                ),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 18,
                          color: colors.text3,
                        ),
                      ),
                    ),
                    Icon(_iconOf(id), size: 17, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.labelOf(id),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.text,
                        ),
                      ),
                    ),
                    if (canRemove)
                      Pressable(
                        onTap: () {
                          final next = List<String>.of(widget.cards)
                            ..remove(id);
                          widget.onChanged(next);
                        },
                        shape: const CircleBorder(),
                        pressedScale: 0.90,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: colors.expenseSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.remove_rounded,
                            size: 16,
                            color: colors.expense,
                          ),
                        ),
                      ),
                  ],
                ),
              );
              return RepaintBoundary(
                key: ValueKey('edit-card-$id'),
                child: _disable
                    ? row
                    : AnimatedBuilder(
                        animation: _sway,
                        child: row,
                        builder: (context, child) {
                          final swings =
                              _swaysPerLoop[index % _swaysPerLoop.length];
                          final turn =
                              _sway.value * 2 * math.pi * swings +
                              index * _swayPhaseStep;
                          return Transform.translate(
                            offset: Offset(0, math.cos(turn) * _swayBob),
                            child: Transform.rotate(
                              angle: math.sin(turn) * _swayTurn,
                              child: child,
                            ),
                          );
                        },
                      ),
              );
            },
          ),
          if (available.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '可添加卡片',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.text3,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in available)
                  Pressable(
                    onTap: () => widget.onChanged([...widget.cards, id]),
                    shape: Radii.pillShape,
                    pressedScale: 0.94,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      decoration: ShapeDecoration(
                        color: colors.primaryContainer,
                        shape: Radii.pillShape,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 15,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            widget.labelOf(id),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CellDot extends StatelessWidget {
  const _CellDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3.5,
      height: 3.5,
      margin: const EdgeInsets.symmetric(horizontal: 1.2),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// 懒加载装饰过渡容器：静态日历格零 AnimationController / Ticker 开销，
/// 仅在背景色、描边或阴影真正变化时才按 `Timings.micro` 平滑过渡。
class _LazyDecoratedBox extends StatefulWidget {
  const _LazyDecoratedBox({required this.decoration, required this.child});

  final Decoration decoration;
  final Widget child;

  @override
  State<_LazyDecoratedBox> createState() => _LazyDecoratedBoxState();
}

class _LazyDecoratedBoxState extends State<_LazyDecoratedBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  CurvedAnimation? _curved;
  Animation<Decoration>? _animation;

  @override
  void didUpdateWidget(covariant _LazyDecoratedBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.decoration == widget.decoration) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _controller?.stop();
      _animation = null;
      return;
    }
    final from = _animation?.value ?? oldWidget.decoration;
    final controller = _controller ??= AnimationController(
      vsync: this,
      duration: Timings.micro,
    );
    _curved ??= CurvedAnimation(
      parent: controller,
      curve: LiquidSprings.snappyCurve,
    );
    _animation = DecorationTween(
      begin: from,
      end: widget.decoration,
    ).animate(_curved!);
    controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _curved?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBoxTransition(
      decoration:
          _animation ?? AlwaysStoppedAnimation<Decoration>(widget.decoration),
      child: widget.child,
    );
  }
}

// ---------------------------------------------------------------- 编辑器 / 详情

Future<void> showDayEditor(
  BuildContext context,
  String date, {
  WorkDayRecord? record,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(archiveReadOnlyProvider)) {
    showArchiveReadOnlyMessage(context);
    return Future<void>.value();
  }
  return showAppSheet<void>(
    context: context,
    dismissible: false,
    builder: (_) => DayEditorSheet(date: date, record: record),
  );
}

Future<bool?> showDayDetail(BuildContext context, WorkDayRecord record) {
  return showAppSheet<bool>(
    context: context,
    builder: (_) => DayDetailSheet(record: record),
  );
}

class DayEditorSheet extends ConsumerStatefulWidget {
  const DayEditorSheet({super.key, required this.date, this.record});

  final String date;
  final WorkDayRecord? record;

  @override
  ConsumerState<DayEditorSheet> createState() => _DayEditorSheetState();
}

class _DayEditorSheetState extends ConsumerState<DayEditorSheet> {
  late final TextEditingController _hours;
  late final TextEditingController _remark;
  late final TextEditingController _fixedPay;
  final FocusNode _remarkFocus = FocusNode();
  late String _date;
  WorkDayRecord? _record;
  String? _workId;
  bool _settled = false;
  String? _error;
  bool _submitted = false;

  late String _initialHours;
  late String _initialRemark;
  late String _initialFixedPay;
  late String? _initialWorkId;
  late bool _initialSettled;

  bool get _isDirty =>
      _hours.text != _initialHours ||
      _remark.text != _initialRemark ||
      _fixedPay.text != _initialFixedPay ||
      _workId != _initialWorkId ||
      _settled != _initialSettled;

  @override
  void initState() {
    super.initState();
    _date = widget.date;
    _hours = TextEditingController();
    _remark = TextEditingController();
    _fixedPay = TextEditingController();
    _applyRecord(widget.record);
    _hours.addListener(_onDraftInput);
    _fixedPay.addListener(_onDraftInput);
  }

  void _onDraftInput() {
    if (mounted) setState(() {});
  }

  void _applyRecord(WorkDayRecord? record) {
    _record = record;
    _initialHours = record == null ? '' : formatHoursValue(record.hours);
    _initialRemark = record?.remark ?? '';
    _initialFixedPay = record?.fixedPay == null
        ? ''
        : formatAmountInput(record!.fixedPay!);
    _initialWorkId = record?.workId;
    _initialSettled = record?.settled ?? false;
    _hours.text = _initialHours;
    _remark.text = _initialRemark;
    _fixedPay.text = _initialFixedPay;
    _workId = _initialWorkId;
    _settled = _initialSettled;
  }

  @override
  void dispose() {
    _hours.removeListener(_onDraftInput);
    _fixedPay.removeListener(_onDraftInput);
    _hours.dispose();
    _remark.dispose();
    _fixedPay.dispose();
    _remarkFocus.dispose();
    super.dispose();
  }

  double get _previewHours {
    final parsed = parseHoursInput(_hours.text);
    return parsed is HoursInputOk ? parsed.hours : 0;
  }

  double get _previewPay {
    final state = ref.read(appControllerProvider);
    final fixed = double.tryParse(normalizeNumericInput(_fixedPay.text));
    final record = WorkDayRecord(
      date: _date,
      hours: _previewHours,
      workId: _workId,
      rate: _draftRate(state.workProfiles),
      fixedPay: (fixed != null && fixed > 0) ? fixed : null,
    );
    return recordPay(record, state.workProfiles);
  }

  double? _draftRate(List<WorkProfile> workProfiles) {
    final selectedWorkId = _workId ?? defaultWorkId;
    final originalWorkId = _record?.workId ?? defaultWorkId;
    final originalRate = _record?.rate;
    if (_record != null &&
        selectedWorkId == originalWorkId &&
        originalRate != null) {
      return originalRate;
    }
    final profile = workProfiles.firstWhere(
      (item) => item.id == selectedWorkId,
      orElse: () => workProfiles.isEmpty
          ? createDefaultWorkProfile()
          : workProfiles.first,
    );
    return profile.hourlyRate > 0 ? profile.hourlyRate : null;
  }

  Future<void> _switchDay(int delta) async {
    final target = shiftDate(_date, delta);
    if (!isValidDateISO(target) || target.compareTo(todayISO()) > 0) return;
    if (_isDirty && !_submitted) {
      final discard = await showConfirmDialog(
        context,
        title: '放弃未保存的修改？',
        description: '切换日期后，本页尚未保存的输入不会保留。',
        confirmLabel: '切换',
        danger: true,
      );
      if (discard != true || !mounted) return;
    }
    final state = ref.read(appControllerProvider);
    final record = getRecordByDate(state.records, target);
    ref.read(selectedMonthProvider.notifier).setMonth(target.substring(0, 7));
    setState(() {
      _date = target;
      _applyRecord(record);
      _error = null;
    });
  }

  void _save() {
    if (_submitted || ModalRoute.isCurrentOf(context) == false) return;
    final parsed = parseHoursInput(_hours.text);
    if (parsed is! HoursInputOk) {
      setState(() => _error = (parsed as HoursInputError).message);
      return;
    }
    if (_date.compareTo(todayISO()) > 0) {
      setState(() => _error = '不能记录未来日期');
      return;
    }
    final fixedText = normalizeNumericInput(_fixedPay.text);
    double? fixedPay;
    if (fixedText.isNotEmpty) {
      final value = double.tryParse(fixedText);
      if (value == null ||
          !value.isFinite ||
          value < 0 ||
          value > maxFixedPay ||
          (roundMoney(value) - value).abs() > decimalTolerance) {
        setState(() => _error = '当日工资最多两位小数');
        return;
      }
      fixedPay = value;
    }
    final state = ref.read(appControllerProvider);
    final rate = _draftRate(state.workProfiles);
    final pay = recordPay(
      WorkDayRecord(
        date: _date,
        hours: parsed.hours,
        workId: _workId,
        rate: rate,
        fixedPay: fixedPay,
      ),
      state.workProfiles,
    );
    ref
        .read(appControllerProvider.notifier)
        .saveDay(
          _date,
          parsed.hours,
          _remark.text.trim(),
          workId: _workId,
          rate: rate,
          fixedPay: fixedPay,
          settled: pay > 0 && _settled,
        );
    ref.read(selectedMonthProvider.notifier).setMonth(_date.substring(0, 7));
    HapticFeedback.mediumImpact();
    _submitted = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final workProfiles = ref.watch(workProfilesProvider);
    return SheetScaffold(
      title: '${formatDateLabel(_date)} ${context.unit.quantity}',
      guard: () => _isDirty && !_submitted,
      titleWidget: _DayDateNavigator(
        date: _date,
        canGoNext: _date.compareTo(todayISO()) < 0,
        onPrevious: () => _switchDay(-1),
        onNext: () => _switchDay(1),
      ),
      footer: PrimaryButton(label: '保存', expand: true, onPressed: _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FormRow(
            label: context.unit.quantity,
            child: NumberField(
              controller: _hours,
              hintText: '0',
              suffixText: context.unit.name,
              autofocus: _record == null,
              onSubmitted: (_) => _remarkFocus.requestFocus(),
            ),
          ),
          QuickChips(
            values: context.unit.editorSteps,
            selected: _previewHours,
            labelOf: (value) => value == 0
                ? '休息'
                : '${formatHoursValue(value)}${context.unit.short}',
            onSelect: (value) {
              setState(() => _hours.text = formatHoursValue(value));
              _remarkFocus.requestFocus();
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: Gaps.md),
            Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: colors.expense),
            ),
          ],
          const SizedBox(height: Gaps.xl),
          if (!kHoursOnly) ...[
            FormRow(
              label: '工作',
              hint: '${context.unit.rateName}决定自动工资',
              child: Wrap(
                spacing: Gaps.sm,
                runSpacing: Gaps.sm,
                children: [
                  for (final profile in workProfiles)
                    Pressable(
                      onTap: () => setState(() => _workId = profile.id),
                      shape: Radii.shape(Radii.sm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: ShapeDecoration(
                          color: (_workId ?? defaultWorkId) == profile.id
                              ? colors.primaryContainer
                              : colors.block,
                          shape: Radii.shape(Radii.sm).copyWith(
                            side: BorderSide(
                              color: (_workId ?? defaultWorkId) == profile.id
                                  ? colors.primary.withValues(alpha: 0.35)
                                  : colors.cardBorder,
                            ),
                          ),
                        ),
                        child: Text(
                          '${profile.name}${profile.hourlyRate > 0 ? ' · ¥${formatRate(profile.hourlyRate)}/${context.unit.rateShort}' : ''}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: (_workId ?? defaultWorkId) == profile.id
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: (_workId ?? defaultWorkId) == profile.id
                                ? colors.onPrimaryContainer
                                : colors.text2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            FormRow(
              label: '当日工资',
              hint: '留空 = ${context.unit.quantity} × ${context.unit.rateName}',
              child: NumberField(
                controller: _fixedPay,
                hintText: '自动',
                suffixText: '元',
                fontSize: 18,
              ),
            ),
          ],
          FormRow(
            label: '备注',
            child: TextField(
              controller: _remark,
              focusNode: _remarkFocus,
              maxLength: maxRemarkLength,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(
                counterText: '',
                hintText: '做了什么',
              ),
            ),
          ),
          if (!kHoursOnly) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '已结算',
                        style: TextStyle(fontSize: 14, color: colors.text),
                      ),
                      if (_previewPay <= 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '当天工资为 0，无需结算',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.text3,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                LiquidToggle(
                  selected: _settled && _previewPay > 0,
                  backdrop: AppBackdropScope.of(context),
                  semanticLabel: '已结算',
                  onSelect: _previewPay <= 0
                      ? null
                      : (value) => setState(() => _settled = value),
                ),
              ],
            ),
            const SizedBox(height: Gaps.md),
            Container(
              padding: const EdgeInsets.all(Gaps.lg),
              decoration: ShapeDecoration(
                color: colors.block,
                shape: Radii.shape(Radii.md),
              ),
              child: Row(
                children: [
                  Text(
                    '本日工资',
                    style: TextStyle(fontSize: 12.5, color: colors.text2),
                  ),
                  const Spacer(),
                  Text(
                    formatAmount(_previewPay, withSymbol: true),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.income,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayDateNavigator extends StatelessWidget {
  const _DayDateNavigator({
    required this.date,
    required this.canGoNext,
    required this.onPrevious,
    required this.onNext,
  });

  final String date;
  final bool canGoNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 224),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        decoration: ShapeDecoration(
          color: colors.block.withValues(alpha: colors.isDark ? 0.72 : 0.88),
          shape: Radii.pillShape.copyWith(
            side: BorderSide(
              color: colors.cardBorder.withValues(alpha: 0.72),
              width: 0.8,
            ),
          ),
        ),
        child: Row(
          children: [
            _DayStepButton(
              icon: Icons.chevron_left_rounded,
              label: '前一天',
              onTap: onPrevious,
            ),
            Expanded(
              child: Text(
                formatDateLabel(date),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
            ),
            _DayStepButton(
              icon: Icons.chevron_right_rounded,
              label: '后一天',
              onTap: canGoNext ? onNext : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _DayStepButton extends StatelessWidget {
  const _DayStepButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Pressable(
          onTap: onTap,
          shape: Radii.pillShape,
          pressedScale: 0.94,
          child: Opacity(
            opacity: enabled ? 1 : 0.35,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, size: 19, color: colors.text2),
            ),
          ),
        ),
      ),
    );
  }
}

class DayDetailSheet extends ConsumerWidget {
  const DayDetailSheet({super.key, required this.record});

  final WorkDayRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final workProfiles = ref.watch(workProfilesProvider);
    final pay = recordPay(record, workProfiles);
    final work = workProfiles.firstWhere(
      (p) => p.id == (record.workId ?? defaultWorkId),
      orElse: () => workProfiles.first,
    );
    final controller = ref.read(appControllerProvider.notifier);

    return SheetScaffold(
      title: formatDateLabel(record.date),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: ShapeDecoration(
              color: colors.page,
              shape: Radii.shape(
                Radii.lg,
              ).copyWith(side: BorderSide(color: colors.divider, width: 0.7)),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.unit.quantity,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: colors.text3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              formatHoursValue(record.hours),
                              style: TextStyle(
                                fontSize: 28,
                                height: 1.0,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0,
                                color: colors.text,
                                fontFeatures: tabularFigures,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              context.unit.name,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colors.text2,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!kHoursOnly) ...[
                    Container(
                      width: 0.75,
                      margin: const EdgeInsets.symmetric(horizontal: 14),
                      color: colors.divider,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '工资',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.text3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatAmount(pay, withSymbol: true),
                            style: TextStyle(
                              fontSize: 28,
                              height: 1.0,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0,
                              color: colors.income,
                              fontFeatures: tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: Gaps.md),
          if (!kHoursOnly || record.remark.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: ShapeDecoration(
                color: colors.page,
                shape: Radii.shape(
                  Radii.lg,
                ).copyWith(side: BorderSide(color: colors.divider, width: 0.7)),
              ),
              child: Column(
                children: [
                  if (!kHoursOnly) ...[
                    _DetailRow(label: '工作', value: work.name),
                    Divider(height: 1, color: colors.divider),
                    _DetailRow(
                      label: '有效${context.unit.rateName}',
                      value:
                          '¥${formatRate(effectiveRate(record, workProfiles))}'
                          '/${context.unit.rateShort}',
                    ),
                    if (hasFixedPay(record)) ...[
                      Divider(height: 1, color: colors.divider),
                      _DetailRow(
                        label: '自定义日薪',
                        value: formatAmount(record.fixedPay!, withSymbol: true),
                      ),
                    ],
                    Divider(height: 1, color: colors.divider),
                    _DetailRow(
                      label: '结算',
                      value: record.settled
                          ? (pay > 0 ? '已结算' : '已结算（¥0）')
                          : '未结算',
                      valueColor: record.settled ? colors.income : colors.text2,
                    ),
                  ],
                  if (record.remark.isNotEmpty) ...[
                    if (!kHoursOnly) Divider(height: 1, color: colors.divider),
                    _DetailRow(label: '备注', value: record.remark),
                  ],
                ],
              ),
            ),
          const SizedBox(height: Gaps.lg),
          Row(
            children: [
              if (!kHoursOnly) ...[
                Expanded(
                  child: PrimaryButton(
                    label: record.settled
                        ? '取消结算'
                        : (pay > 0 ? '标记结算' : '无需结算'),
                    icon: record.settled
                        ? Icons.undo_rounded
                        : (pay > 0
                              ? Icons.check_rounded
                              : Icons.do_not_disturb_on_outlined),
                    expand: true,
                    onPressed: pay > 0 || record.settled
                        ? () {
                            if (ref.read(archiveReadOnlyProvider)) {
                              showArchiveReadOnlyMessage(context);
                              return;
                            }
                            controller.setRecordSettled(
                              record.date,
                              !record.settled,
                            );
                            HapticFeedback.selectionClick();
                            Navigator.of(context).pop();
                          }
                        : null,
                  ),
                ),
                const SizedBox(width: Gaps.sm),
              ],
              Expanded(
                child: GhostButton(
                  label: '编辑',
                  icon: Icons.edit_outlined,
                  expand: true,
                  onPressed: () {
                    Navigator.of(context).pop(true);
                  },
                ),
              ),
              const SizedBox(width: Gaps.sm),
              Semantics(
                button: true,
                label: '删除记录',
                child: Pressable(
                  onTap: () async {
                    if (ref.read(archiveReadOnlyProvider)) {
                      showArchiveReadOnlyMessage(context);
                      return;
                    }
                    final confirmed = await showConfirmDialog(
                      context,
                      title: '删除这天的记录？',
                      description: kHoursOnly
                          ? '删除后 6 秒内可撤销。'
                          : '删除后 6 秒内可撤销；已结算的工资账目会一并移除。',
                      confirmLabel: '删除',
                      danger: true,
                    );
                    if (confirmed != true || !context.mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    controller.deleteDay(record.date);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                      messenger.showSnackBar(
                        SnackBar(
                          content: const Text('已删除 · 可撤销'),
                          behavior: SnackBarBehavior.floating,
                          duration: const Duration(seconds: 6),
                          action: SnackBarAction(
                            label: '撤销',
                            onPressed: () {
                              controller.saveDay(
                                record.date,
                                record.hours,
                                record.remark,
                                workId: record.workId,
                                rate: record.rate,
                                fixedPay: record.fixedPay,
                                settled: record.settled,
                              );
                            },
                          ),
                        ),
                      );
                    }
                  },
                  shape: Radii.shape(Radii.lg),
                  pressedScale: 0.94,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: ShapeDecoration(
                      color: colors.expenseSoft,
                      shape: Radii.shape(Radii.lg),
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: colors.expense,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: colors.text3),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: valueColor ?? colors.text,
                height: 1.4,
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
