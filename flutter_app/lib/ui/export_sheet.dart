import 'package:flutter/material.dart';

import '../core/measure_unit.dart';
import '../core/theme_tokens.dart';
import '../data/backup.dart';
import '../data/models.dart';
import '../platform/export_service.dart';
import 'sheet.dart';
import 'entity_icon.dart';
import 'toast.dart';
import 'prism_widgets.dart';

/// CSV 导出面板：月工时 / 月账本 / 月中概览。
Future<void> showExportSheet(
  BuildContext context, {
  required String month,
  required List<WorkDayRecord> records,
  required List<LedgerEntry> entries,
  bool includeLedger = true,
}) {
  var exporting = false;
  return showAppSheet<void>(
    context: context,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      final unit = sheetContext.unit;
      void triggerExport({required String content, required String name}) {
        if (exporting) return;
        exporting = true;
        _export(context, sheetContext, content: content, name: name);
      }

      return SheetScaffold(
        title: '导出 CSV',
        child: Container(
          decoration: ShapeDecoration(
            color: colors.block.withValues(alpha: colors.isDark ? 0.68 : 0.72),
            shape: Radii.shape(Radii.lg),
          ),
          child: Column(
            children: [
              ListRow(
                title: '本月${unit.quantity}表',
                subtitle: '日期、星期、${unit.name}、备注与月总计',
                leading: const LineIconBadge(icon: Icons.table_rows_rounded),
                showChevron: true,
                onTap: () => triggerExport(
                  content: buildMonthCsv(
                    month,
                    records,
                    quantity: unit.quantity,
                  ),
                  name: ExportService.stampedName(
                    '时页-${unit.quantity}-$month',
                    'csv',
                  ),
                ),
              ),
              if (includeLedger) ...[
                Divider(height: 1, indent: 58, color: colors.divider),
                ListRow(
                  title: '本月账本',
                  subtitle: '类型、分类、金额、关联${unit.name}与结余',
                  leading: const LineIconBadge(
                    icon: Icons.receipt_long_rounded,
                  ),
                  showChevron: true,
                  onTap: () => triggerExport(
                    content: buildLedgerCsv(
                      month,
                      entries,
                      records: records,
                      quantity: unit.quantity,
                      unitName: unit.name,
                    ),
                    name: ExportService.stampedName('时页-账本-$month', 'csv'),
                  ),
                ),
                Divider(height: 1, indent: 58, color: colors.divider),
                ListRow(
                  title: '月度概览',
                  subtitle: '${unit.quantity} + 收支 + 分类小计',
                  leading: const LineIconBadge(icon: Icons.assessment_rounded),
                  showChevron: true,
                  onTap: () => triggerExport(
                    content: buildMonthOverviewCsv(
                      month,
                      records,
                      entries,
                      quantity: unit.quantity,
                    ),
                    name: ExportService.stampedName('时页-概览-$month', 'csv'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

Future<void> _export(
  BuildContext context,
  BuildContext sheetContext, {
  required String content,
  required String name,
}) async {
  Navigator.of(sheetContext).pop();
  try {
    final file = await ExportService.writeText(content, name);
    await ExportService.share(file, subject: name);
    if (context.mounted) {
      AppToast.show(context, '已导出 $name', tone: AppToastTone.success);
    }
  } on Object {
    if (context.mounted) {
      AppToast.show(context, '导出失败，请稍后重试', tone: AppToastTone.warning);
    }
  }
}
