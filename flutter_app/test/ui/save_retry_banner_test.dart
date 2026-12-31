import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/calendar.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/main.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('保存失败提示条的「重试」会真正重新写入最新数据并解除提示', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'my-hours.welcomeSeen': true,
      'my-hours.brandWelcomeSeen': true,
    });
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_retry_banner_');
    final store = LocalStore(dir);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(() {
      container.dispose();
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MyHoursApp(settings: settings),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final controller = container.read(appControllerProvider.notifier);
    late Directory obstacle;
    await tester.runAsync(() async {
      controller.saveDay(todayISO(), 8, '点击重试落盘');
      obstacle = Directory('${store.mainFile.path}.tmp')..createSync();
      expect(await controller.flushPendingPersist(), isFalse);
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('保存失败'), findsWidgets);
    expect(find.text('重试'), findsOneWidget);

    await tester.runAsync(() async {
      obstacle.deleteSync();
    });
    await tester.tap(find.text('重试'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(container.read(saveFailureProvider), isNull);
    expect(find.text('重试'), findsNothing);
    final disk = LocalStore(dir).load().document!;
    expect(disk.records.single.remark, '点击重试落盘');
    expect(disk.records.single.hours, 8);
  });
}
