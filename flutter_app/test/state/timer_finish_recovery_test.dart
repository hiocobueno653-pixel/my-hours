import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/core/settings.dart';
import 'package:my_hours/data/constants.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/state/app_controller.dart';
import 'package:my_hours/state/timer_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _timerJson({String date = '2026-08-10'}) => jsonEncode({
  'date': date,
  'workId': null,
  'startedAt': DateTime.now()
      .subtract(const Duration(hours: 1))
      .toIso8601String(),
  'accumulatedMs': 0,
});

String _intentJson({
  String date = '2026-08-10',
  double baseHours = 0,
  double targetHours = 1,
}) => jsonEncode({
  'date': date,
  'baseHours': baseHours,
  'targetHours': targetHours,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同一会话收工：工时写入并落盘后才清理计时快照与意图', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_finish_');
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);

    final timer = container.read(timerProvider.notifier);
    final controller = container.read(appControllerProvider.notifier);
    timer.start(date: '2026-08-10');
    timer.pause();
    await timer.markFinishing(
      const TimerFinishIntent(
        date: '2026-08-10',
        baseHours: 0,
        targetHours: 1.25,
      ),
    );
    controller.saveDay('2026-08-10', 1.25, '');
    expect(await controller.flushPendingPersist(), isTrue);
    await timer.completeFinish();

    expect(container.read(timerProvider), isNull);
    expect(timer.finishIntent, isNull);
    expect(settings.timerSnapshot, isNull);
    expect(settings.timerFinishSnapshot, isNull);
    final disk = LocalStore(dir).load().document!;
    expect(disk.records.single.hours, 1.25);
  });

  test('收工写入失败时保留计时状态与意图，重试落盘后只清理一次', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_retry_');
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = LocalStore(dir);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);

    final timer = container.read(timerProvider.notifier);
    final controller = container.read(appControllerProvider.notifier);
    timer.start(date: '2026-08-10');
    timer.pause();
    await timer.markFinishing(
      const TimerFinishIntent(date: '2026-08-10', baseHours: 0, targetHours: 2),
    );
    final obstacle = Directory('${store.mainFile.path}.tmp')..createSync();
    controller.saveDay('2026-08-10', 2, '');
    expect(await controller.flushPendingPersist(), isFalse);
    expect(container.read(timerProvider), isNotNull);
    expect(timer.finishIntent, isNotNull);
    expect(settings.timerFinishSnapshot, isNotNull);
    expect(container.read(saveFailureProvider), isNotNull);

    obstacle.deleteSync();
    // 重试同一份内存状态，不会把计时时长再加一遍。
    expect(await controller.retrySave(), isTrue);
    await timer.completeFinish();
    expect(container.read(timerProvider), isNull);
    expect(timer.finishIntent, isNull);
    expect(settings.timerSnapshot, isNull);
    expect(settings.timerFinishSnapshot, isNull);
    expect(LocalStore(dir).load().document!.records.single.hours, 2);
  });

  test('写入后清理前进程被杀：重启识别工时已落盘，清理残留计时且不重复记账', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_crash_a_');
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await settings.setTimerSnapshot(_timerJson());
    await settings.setTimerFinishSnapshot(
      _intentJson(baseHours: 0, targetHours: 1),
    );
    LocalStore(dir).save(
      const StoreDocument(
        records: [WorkDayRecord(date: '2026-08-10', hours: 1, rate: 20)],
        entries: [],
        customCategories: [],
        workProfiles: [
          WorkProfile(id: defaultWorkId, name: defaultWorkName, hourlyRate: 20),
        ],
        budgetTargets: BudgetTargets(),
      ),
    );

    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(timerProvider), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(settings.timerSnapshot, isNull);
    expect(settings.timerFinishSnapshot, isNull);
    expect(container.read(appControllerProvider).records.single.hours, 1);
  });

  test('工时尚未写入时进程被杀：重启保留计时快照并丢弃过期意图，可再次收工', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_crash_b_');
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    await settings.setTimerSnapshot(_timerJson());
    await settings.setTimerFinishSnapshot(
      _intentJson(baseHours: 0, targetHours: 1),
    );

    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    final restored = container.read(timerProvider);
    expect(restored, isNotNull);
    expect(restored!.date, '2026-08-10');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(settings.timerFinishSnapshot, isNull);
    expect(settings.timerSnapshot, isNotNull);
    final timer = container.read(timerProvider.notifier);
    expect(timer.finishIntent, isNull);
  });

  test('快速开始-暂停-继续最终持久化的快照与内存状态一致', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('my_hours_timer_order_');
    addTearDown(() {
      settings.dispose();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(LocalStore(dir)),
        settingsProvider.overrideWithValue(settings),
      ],
    );
    addTearDown(container.dispose);
    final timer = container.read(timerProvider.notifier);
    timer.start(date: '2026-08-10');
    timer.pause();
    timer.resume();
    timer.pause();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final raw = settings.timerSnapshot;
    expect(raw, isNotNull);
    final saved = ActiveTimer.fromJson(raw);
    expect(saved, isNotNull);
    expect(saved!.running, isFalse);
    expect(saved.date, '2026-08-10');

    timer.discard();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(settings.timerSnapshot, isNull);
    expect(container.read(timerProvider), isNull);
  });
}
