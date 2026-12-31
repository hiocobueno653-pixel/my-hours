import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/theme_tokens.dart';
import '../../data/backup.dart';
import '../../data/constants.dart';
import '../../core/calendar.dart';
import '../../data/ledger.dart';
import '../../data/models.dart';
import '../../data/persistence.dart';
import '../../data/records.dart';
import '../../platform/export_service.dart';
import '../../state/app_controller.dart';
import '../../state/timer_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/prism_widgets.dart';

/// 数据与备份：导出 / 导入 / 迁移对账。
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  String? _status;
  MigrationReport? _report;
  List<LocalSnapshot> _snapshots = const [];
  String? _operation;

  bool _begin(String label) {
    if (_operation != null) return false;
    setState(() {
      _operation = label;
      _report = null;
      _status = null;
    });
    return true;
  }

  void _finish() {
    if (mounted) setState(() => _operation = null);
  }

  /// 平台层只返回失败原因，备份业务文案在这里映射（文案与旧版保持一致）。
  String _pickFailureMessage(FilePickException error) {
    switch (error.failure) {
      case PickFileFailure.tooLarge:
        return '备份文件过大（超过 20 MB），请确认选对了文件';
      case PickFileFailure.unreadable:
        return '无法读取所选文件';
      case PickFileFailure.invalidEncoding:
        return '备份文件不是有效的 UTF-8 文本';
    }
  }

  Future<bool> _prepareReplacement(AppController controller) async {
    final saved = await controller.flushPendingPersist(waitForInFlight: true);
    if (!mounted || ModalRoute.isCurrentOf(context) == false) return false;
    if (!saved && controller.canWrite) {
      setState(() => _status = '最近的修改尚未保存，已暂停替换。请先重试保存或导出备份。');
      return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSnapshots());
  }

  String get _month => ref.read(selectedMonthProvider);

  void _refreshSnapshots() {
    if (!mounted) return;
    final snapshots = ref.read(storeProvider).listAutoSnapshots();
    setState(() => _snapshots = snapshots);
  }

  Future<void> _exportJson() async {
    if (!_begin('正在准备备份')) return;
    try {
      final state = ref.read(appControllerProvider);
      final payload = createBackupPayload(
        records: state.records,
        entries: state.entries,
        customCategories: state.customCategories,
        workProfiles: state.workProfiles,
        budgetTargets: state.budgetTargets,
      );
      final text = const JsonEncoder.withIndent('  ').convert(payload.toJson());
      final file = await ExportService.writeText(
        text,
        ExportService.stampedName('时页备份', 'json'),
      );
      await ExportService.share(file, subject: '时页备份');
      if (mounted) setState(() => _status = '已生成备份文件并打开分享面板');
    } on Object {
      if (mounted) setState(() => _status = '导出失败，请稍后重试');
    } finally {
      _finish();
    }
  }

  Future<void> _exportCsv(String kind) async {
    if (!_begin('正在准备报表')) return;
    try {
      final state = ref.read(appControllerProvider);
      final csv = switch (kind) {
        'hours' => buildMonthCsv(
          _month,
          state.records,
          quantity: context.unit.quantity,
        ),
        'ledger' => buildLedgerCsv(
          _month,
          state.entries,
          records: state.records,
          quantity: context.unit.quantity,
          unitName: context.unit.name,
        ),
        _ => buildMonthOverviewCsv(
          _month,
          state.records,
          state.entries,
          quantity: context.unit.quantity,
        ),
      };
      final name = switch (kind) {
        'hours' => ExportService.stampedName(
          '时页-${context.unit.quantity}表-$_month',
          'csv',
        ),
        'ledger' => ExportService.stampedName('时页-账本-$_month', 'csv'),
        _ => ExportService.stampedName('时页-月概览-$_month', 'csv'),
      };
      final file = await ExportService.writeText(csv, name);
      await ExportService.share(file, subject: name);
      if (mounted) setState(() => _status = '已导出 $name');
    } on Object {
      if (mounted) setState(() => _status = '导出失败，请稍后重试');
    } finally {
      _finish();
    }
  }

  Future<void> _import() async {
    if (!_begin('正在导入备份')) return;
    try {
      PickedTextFile? picked;
      try {
        picked = await ExportService.pickTextFile(maxBytes: maxBackupBytes);
      } on FilePickException catch (error) {
        if (mounted) {
          setState(() => _status = '导入失败：${_pickFailureMessage(error)}');
        }
        return;
      } on Object {
        if (mounted) setState(() => _status = '无法读取备份文件，请重试');
        return;
      }
      if (picked == null) return;

      ParsedBackupData parsed;
      try {
        parsed = parseBackupText(picked.text, byteLength: picked.byteLength);
      } on BackupParseException catch (error) {
        if (mounted) setState(() => _status = '导入失败：${error.message}');
        return;
      } on Object {
        if (mounted) setState(() => _status = '导入失败：文件格式无法识别');
        return;
      }

      if (!mounted) return;
      final confirmed = await showConfirmDialog(
        context,
        title: '导入会替换当前全部数据',
        description:
            '备份包含 ${parsed.records.length} 条${context.unit.quantity}'
            '${kHoursOnly ? '。' : '、${parsed.entries.length} 条账目。'}'
            '${parsed.droppedItems > 0 ? '其中 ${parsed.droppedItems} 条无法识别或重复的数据将被跳过。' : ''}'
            '导入后会在下方给出对账结果；不一致会明确标红。',
        confirmLabel: '导入',
        danger: true,
      );
      if (confirmed != true || !mounted) return;

      try {
        final controller = ref.read(appControllerProvider.notifier);
        if (!await _prepareReplacement(controller) || !mounted) return;
        final expected = resolveImportedState(parsed);
        final written = await controller.replaceAll(parsed);
        if (!mounted) return;
        if (written) ref.read(timerProvider.notifier).discard();
        var actual = ref.read(appControllerProvider);
        var diskVerified = written;
        if (written) {
          final reloaded = ref.read(storeProvider).load();
          if (reloaded.status == LoadStatus.ok && reloaded.document != null) {
            actual = AppState.fromDocument(reloaded.document!);
          } else {
            diskVerified = false;
          }
        }
        final report = MigrationReport.compare(
          expected: expected,
          actual: actual,
          hoursOnly: kHoursOnly,
          quantityLabel: context.unit.quantity,
        );
        final failedMessage = controller.lastOperationError;
        setState(() {
          _report = written && diskVerified ? report : null;
          if (!written) {
            _status = failedMessage ?? '导入失败，数据未替换，请重试';
          } else if (!diskVerified) {
            _status = '数据已写入本地，但回读校验失败；请重新打开应用确认数据，必要时重试导入';
          } else {
            _status =
                '${parsed.droppedItems > 0 ? '已跳过 ${parsed.droppedItems} 条不合法或重复数据；' : ''}'
                '${MigrationReport.summaryOf(report)}';
          }
        });
        _refreshSnapshots();
      } on Object {
        if (mounted) setState(() => _status = '导入失败，数据未替换，请重试');
      }
    } finally {
      _finish();
    }
  }

  Future<void> _restoreSnapshot(LocalSnapshot snapshot) async {
    if (!_begin('正在恢复快照')) return;
    try {
      ParsedBackupData parsed;
      try {
        final rawText = await snapshot.file.readAsString();
        parsed = parseBackupText(rawText, byteLength: snapshot.bytes);
      } on BackupParseException catch (error) {
        if (mounted) setState(() => _status = '快照不可用：${error.message}');
        return;
      } on Object {
        if (mounted) setState(() => _status = '快照读取失败，请稍后重试');
        return;
      }

      if (!mounted) return;
      final confirmed = await showConfirmDialog(
        context,
        title: '恢复本机快照？',
        description:
            '快照包含 ${parsed.records.length} 条${context.unit.quantity}'
            '${kHoursOnly ? '。' : '、${parsed.entries.length} 条账目。'}'
            '${parsed.droppedItems > 0 ? '其中 ${parsed.droppedItems} 条无法识别或重复的数据将被跳过。' : ''}'
            '恢复前会先为当前数据再留一份现场，然后替换为这份快照。',
        confirmLabel: '恢复',
        danger: true,
      );
      if (confirmed != true || !mounted) return;

      try {
        final controller = ref.read(appControllerProvider.notifier);
        if (!await _prepareReplacement(controller) || !mounted) return;
        final expected = resolveImportedState(parsed);
        final written = await controller.replaceAll(parsed);
        if (!mounted) return;
        if (written) ref.read(timerProvider.notifier).discard();
        var actual = ref.read(appControllerProvider);
        var diskVerified = written;
        if (written) {
          final reloaded = ref.read(storeProvider).load();
          if (reloaded.status == LoadStatus.ok && reloaded.document != null) {
            actual = AppState.fromDocument(reloaded.document!);
          } else {
            diskVerified = false;
          }
        }
        final report = MigrationReport.compare(
          expected: expected,
          actual: actual,
          hoursOnly: kHoursOnly,
          quantityLabel: context.unit.quantity,
        );
        final failedMessage = controller.lastOperationError;
        setState(() {
          _report = written && diskVerified ? report : null;
          if (!written) {
            _status = failedMessage ?? '恢复失败，当前数据未替换';
          } else if (!diskVerified) {
            _status = '快照已写入本地，但回读校验失败；请重新打开应用确认数据，必要时重试恢复';
          } else {
            _status =
                '${parsed.droppedItems > 0 ? '已跳过 ${parsed.droppedItems} 条不合法或重复数据；' : ''}'
                '已恢复本机快照；${MigrationReport.summaryOf(report)}';
          }
        });
        _refreshSnapshots();
      } on Object {
        if (mounted) setState(() => _status = '恢复失败，当前数据未替换');
      }
    } finally {
      _finish();
    }
  }

  String _snapshotLabel(LocalSnapshot snapshot) {
    final date = snapshot.takenAt;
    final now = DateTime.now();
    final sameDay =
        date.year == now.year && date.month == now.month && date.day == now.day;
    String two(int value) => value.toString().padLeft(2, '0');
    final day = sameDay ? '今天' : '${date.month}月${date.day}日';
    return '$day ${two(date.hour)}:${two(date.minute)}';
  }

  String _snapshotSize(LocalSnapshot snapshot) {
    final kb = snapshot.bytes / 1024;
    return kb < 1 ? '${snapshot.bytes} B' : '${kb.toStringAsFixed(1)} KB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final recordCount = ref.watch(recordsProvider.select((r) => r.length));
    final entryCount = ref.watch(entriesProvider.select((e) => e.length));
    final workCount = ref.watch(workProfilesProvider.select((p) => p.length));
    final categoryCount = ref.watch(
      customCategoriesProvider.select((c) => c.length),
    );
    final monthLabel = formatMonthLabel(ref.watch(selectedMonthProvider));
    return PrismPageScaffold(
      title: _operation ?? '数据与备份',
      leading: PrismIconAction(
        glyph: prismGlyphFor(Icons.arrow_back_ios_new_rounded),
        tooltip: '返回',
        onPressed: widget.onBack,
      ),
      body: PrismPageList(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: pu.ListInsets.of(context).margin,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PrismCard(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '当前数据',
                        style: pu.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: colors.text2),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _Count(
                            label: '${context.unit.quantity}记录',
                            value: recordCount,
                          ),
                          if (!kHoursOnly)
                            _Count(label: '账目', value: entryCount),
                          _Count(label: '工作', value: workCount),
                          if (!kHoursOnly)
                            _Count(label: '自定义分类', value: categoryCount),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PrismCard(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const PrismIconBadge(
                            icon: Icons.history_rounded,
                            size: 32,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '本机自动快照',
                              style: pu.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                          if (_snapshots.isNotEmpty)
                            Text(
                              '${_snapshots.length} 份',
                              style: pu.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: colors.text3),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '每天首次打开或保存时自动留档，保留最近 7 天；恢复前会再保留当前现场。',
                        style: pu.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: colors.text3, height: 1.5),
                      ),
                      if (_snapshots.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            '还没有自动快照',
                            style: pu.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: colors.text2),
                          ),
                        )
                      else
                        for (final snapshot in _snapshots)
                          ListRow(
                            title: _snapshotLabel(snapshot),
                            subtitle: '本机安全副本 · ${_snapshotSize(snapshot)}',
                            leading: const PrismIconBadge(
                              icon: Icons.restore_rounded,
                              size: 32,
                            ),
                            showChevron: true,
                            onTap: () => _restoreSnapshot(snapshot),
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PrismGroupCard(
                  children: [
                    ListRow(
                      title: '保存数据备份（JSON）',
                      subtitle: 'v4 格式，可直接用于本版导入',
                      leading: const PrismIconBadge(
                        icon: Icons.save_alt_rounded,
                      ),
                      showChevron: true,
                      onTap: _exportJson,
                    ),
                    ListRow(
                      title: '导出 $monthLabel ${context.unit.quantity}表（CSV）',
                      subtitle: '含星期、${context.unit.name}、备注与月总计',
                      leading: const PrismIconBadge(
                        icon: Icons.table_rows_rounded,
                      ),
                      showChevron: true,
                      onTap: () => _exportCsv('hours'),
                    ),
                    if (!kHoursOnly) ...[
                      ListRow(
                        title: '导出 $monthLabel 账本（CSV）',
                        subtitle: '含类型、分类、金额与月结余',
                        leading: const PrismIconBadge(
                          icon: Icons.receipt_long_rounded,
                        ),
                        showChevron: true,
                        onTap: () => _exportCsv('ledger'),
                      ),
                      ListRow(
                        title: '导出月度概览（CSV）',
                        subtitle: '${context.unit.quantity} + 收支 + 分类小计',
                        leading: const PrismIconBadge(
                          icon: Icons.assessment_outlined,
                        ),
                        showChevron: true,
                        onTap: () => _exportCsv('overview'),
                      ),
                    ],
                    ListRow(
                      title: '加载备份数据',
                      subtitle: '导入会替换当前全部数据',
                      leading: const PrismIconBadge(
                        icon: Icons.file_open_rounded,
                      ),
                      showChevron: true,
                      onTap: _import,
                    ),
                  ],
                ),
                if (_status != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _status!,
                    style: pu.AppTextStyle.footnote
                        .of(context)
                        .copyWith(
                          color: _report != null && !_report!.ok
                              ? colors.expense
                              : colors.text2,
                          height: 1.5,
                        ),
                  ),
                ],
                if (_report != null) ...[
                  const SizedBox(height: 10),
                  PrismCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '迁移对账',
                          style: pu.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '对比「备份文件」与「导入后数据」，任一项不一致即需人工核对。',
                          style: pu.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: colors.text3, height: 1.5),
                        ),
                        const SizedBox(height: 10),
                        for (final row in _report!.rows)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    row.label,
                                    style: pu.AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: colors.text2),
                                  ),
                                ),
                                Text(
                                  row.expected,
                                  style: pu.AppTextStyle.caption1
                                      .of(context)
                                      .copyWith(
                                        color: colors.text3,
                                        fontFeatures: tabularFigures,
                                      ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: PrismGlyphOrIcon(
                                    row.ok
                                        ? Icons.check_rounded
                                        : Icons.close_rounded,
                                    size: 15,
                                    color: row.ok
                                        ? colors.income
                                        : colors.expense,
                                  ),
                                ),
                                Text(
                                  row.actual,
                                  style: pu.AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(
                                        color: row.ok
                                            ? colors.text
                                            : colors.expense,
                                        fontFeatures: tabularFigures,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        if (_report!.monthDiffs.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            '按月份核对（只列出不一致）',
                            style: pu.AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: colors.expense),
                          ),
                          const SizedBox(height: 6),
                          for (final diff in _report!.monthDiffs)
                            _MonthDiffBlock(diff: diff),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                PrismCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '迁移说明',
                        style: pu.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: colors.text2),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '换机或从旧版迁移时：先在旧版「我的 → 数据与设置 → 保存数据备份」导出 JSON，'
                        '再回到本页导入。直接卸载旧版会连同应用私有数据一起删除，无法恢复。',
                        style: pu.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: colors.text3, height: 1.7),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final scheme = pu.Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: pu.AppTextStyle.title3
                .of(context, emphasized: true)
                .copyWith(fontFeatures: tabularFigures),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: pu.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 导入对账报告。
class MigrationReport {
  const MigrationReport({
    required this.rows,
    required this.monthDiffs,
    required this.monthsChecked,
  });

  final List<MigrationRow> rows;
  final List<MonthDiff> monthDiffs;
  final int monthsChecked;

  bool get ok => rows.every((row) => row.ok) && monthDiffs.isEmpty;

  static String summaryOf(MigrationReport report) {
    if (!report.ok) return '导入完成，但存在不一致，请核对下方差异';
    if (report.monthsChecked == 0) return '导入完成，备份里没有可核对的月份';
    return '导入完成，条数一致，${report.monthsChecked} 个月份已逐月核对';
  }

  static MigrationReport compare({
    required AppState expected,
    required AppState actual,
    bool hoursOnly = false,
    String quantityLabel = '工时',
  }) {
    String money(double value) => formatAmount(value);

    MigrationRow row(String label, String a, String b) =>
        MigrationRow(label: label, expected: a, actual: b, ok: a == b);

    final months = _monthsIn(expected);
    final diffs = <MonthDiff>[];
    for (final month in months) {
      final rows = <MigrationRow>[
        row(
          quantityLabel,
          formatHoursValue(getMonthSummary(expected.records, month).totalHours),
          formatHoursValue(getMonthSummary(actual.records, month).totalHours),
        ),
        if (!hoursOnly) ...[
          row(
            '工资',
            money(getMonthPay(expected.records, month, expected.workProfiles)),
            money(getMonthPay(actual.records, month, actual.workProfiles)),
          ),
          row(
            '结余',
            money(getLedgerMonthSummary(expected.entries, month).balance),
            money(getLedgerMonthSummary(actual.entries, month).balance),
          ),
        ],
      ];
      if (rows.any((item) => !item.ok)) {
        diffs.add(MonthDiff(month: month, rows: rows));
      }
    }

    return MigrationReport(
      rows: [
        row(
          '$quantityLabel记录数',
          '${expected.records.length}',
          '${actual.records.length}',
        ),
        if (!hoursOnly) ...[
          row('账目条数', '${expected.entries.length}', '${actual.entries.length}'),
          row(
            '工资账目 vs 已结算',
            money(_wageEntriesSum(actual)),
            money(_settledPaySum(actual)),
          ),
        ],
      ],
      monthDiffs: diffs,
      monthsChecked: months.length,
    );
  }

  static List<String> _monthsIn(AppState state) {
    final months = <String>{};
    for (final record in state.records) {
      if (record.date.length >= 7) months.add(record.date.substring(0, 7));
    }
    for (final entry in state.entries) {
      if (entry.date.length >= 7) months.add(entry.date.substring(0, 7));
    }
    return months.toList()..sort();
  }

  static double _wageEntriesSum(AppState state) {
    var sum = 0.0;
    for (final entry in state.entries) {
      if (entry.type != LedgerType.income) continue;
      if (!entry.id.startsWith(wageEntryIdPrefix)) continue;
      sum += entry.amount;
    }
    return roundMoney(sum);
  }

  static double _settledPaySum(AppState state) {
    var sum = 0.0;
    for (final record in state.records) {
      if (!record.settled) continue;
      final pay = recordPay(record, state.workProfiles);
      if (pay <= 0) continue;
      sum += pay;
    }
    return roundMoney(sum);
  }
}

class MonthDiff {
  const MonthDiff({required this.month, required this.rows});

  final String month;
  final List<MigrationRow> rows;
}

class MigrationRow {
  const MigrationRow({
    required this.label,
    required this.expected,
    required this.actual,
    required this.ok,
  });

  final String label;
  final String expected;
  final String actual;
  final bool ok;
}

class _MonthDiffBlock extends StatelessWidget {
  const _MonthDiffBlock({required this.diff});

  final MonthDiff diff;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatMonthLabel(diff.month),
            style: pu.AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: colors.text),
          ),
          for (final row in diff.rows)
            if (!row.ok)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${row.label}：${row.expected} → ${row.actual}',
                  style: pu.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: colors.expense, height: 1.4),
                ),
              ),
        ],
      ),
    );
  }
}
