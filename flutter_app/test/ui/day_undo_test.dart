import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/theme_tokens.dart';
import 'package:my_hours/data/dates.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/data/records.dart';
import 'package:my_hours/features/work/month_view.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/ui/prism_widgets.dart';
import 'package:my_hours/ui/undo_host.dart';

/// 日详情删除走统一 UndoBar，并可从弹层关闭后撤销恢复。
void main() {
  testWidgets('日详情删除后展示撤销条，点撤销恢复记录', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dir = Directory.systemTemp.createTempSync('my_hours_day_undo_');
    final container = ProviderContainer(
      overrides: [storeProvider.overrideWithValue(LocalStore(dir))],
    );
    addTearDown(container.dispose);
    addTearDown(() {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } on FileSystemException {
        // 测试结束瞬间后台 isolate 可能还在收尾写盘，留给系统清理临时目录。
      }
    });
    final today = todayISO();
    container
        .read(appControllerProvider.notifier)
        .saveDay(today, 6, '整理仓库');
    await tester.runAsync(
      () => container.read(appControllerProvider.notifier).flushPendingPersist(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppColors.light, AppTokens.lightTokens),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    final record = getRecordByDate(
                      container.read(appControllerProvider).records,
                      today,
                    )!;
                    showDayDetail(context, record);
                  },
                  child: const Text('打开详情'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开详情'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(
      container.read(appControllerProvider).records.any((r) => r.date == today),
      isFalse,
    );
    expect(find.byType(UndoBar), findsOneWidget);
    expect(find.textContaining('可撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.byType(UndoBar), findsNothing);
    final restored = container
        .read(appControllerProvider)
        .records
        .singleWhere((r) => r.date == today);
    expect(restored.hours, 6);
    expect(restored.remark, '整理仓库');
    AppUndo.dismiss();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}
