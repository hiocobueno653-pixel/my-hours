import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';

StoreDocument _sample({String remark = 'first'}) => StoreDocument(
  records: [WorkDayRecord(date: '2026-08-15', hours: 8, remark: remark)],
  entries: const [],
  customCategories: const [],
  workProfiles: const [
    WorkProfile(id: 'work-default', name: '默认工作', hourlyRate: 20),
  ],
  budgetTargets: const BudgetTargets(),
);

void main() {
  _syncOverrideWinsOverInFlightAsync();

  test('异步写入落到磁盘且与同步写入结果一致', () async {
    final dir = Directory.systemTemp.createTempSync('my_hours_async_save_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = LocalStore(dir);
    store.load();

    expect(await store.saveAsync(_sample(remark: 'async')), isTrue);

    final result = store.load();
    expect(result.status, LoadStatus.ok);
    expect(result.document!.records.single.remark, 'async');
  });

  test('连续异步写入按入队顺序串行落盘，只保留最后一笔', () async {
    final dir = Directory.systemTemp.createTempSync('my_hours_async_queue_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = LocalStore(dir);
    store.load();

    final results = await Future.wait([
      store.saveAsync(_sample(remark: 'one')),
      store.saveAsync(_sample(remark: 'two')),
      store.saveAsync(_sample(remark: 'three')),
    ]);
    expect(results, everyElement(isTrue));

    final result = store.load();
    expect(result.status, LoadStatus.ok);
    expect(result.document!.records.single.remark, 'three');
  });

  test('内容未变时异步写入直接短路，不产生新的备份代', () async {
    final dir = Directory.systemTemp.createTempSync('my_hours_async_idle_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = LocalStore(dir);
    store.load();

    expect(await store.saveAsync(_sample(remark: 'same')), isTrue);
    expect(store.backupFile.existsSync(), isFalse);
    expect(await store.saveAsync(_sample(remark: 'same')), isTrue);
    expect(store.backupFile.existsSync(), isFalse);
  });

  test('损坏回退后如果临时文件不可写，重试也不轮转坏主文件', () async {
    final dir = Directory.systemTemp.createTempSync('timepage_retry_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LocalStore(dir);
    store.save(_sample());
    store.save(_sample(remark: 'second'));
    store.mainFile.writeAsStringSync('{broken');
    expect(store.load().source, 'bak');
    final original = store.backupFile.readAsStringSync();
    final obstacle = Directory('${store.mainFile.path}.tmp')..createSync();
    expect(await store.saveAsync(_sample()), isFalse);
    expect(store.loadSource, 'bak');
    obstacle.deleteSync();
    expect(await store.saveAsync(_sample(remark: 'safe')), isTrue);
    expect(store.backupFile.readAsStringSync(), original);
    expect(store.load().document!.records.single.remark, 'safe');
  });

  test('快照目录异常不影响主存档，重新读取不会误用旧内容指纹', () async {
    final dir = Directory.systemTemp.createTempSync('timepage_snapshot_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LocalStore(dir);
    expect(await store.saveAsync(_sample()), isTrue);
    File('${dir.path}/snapshots').writeAsStringSync('blocked');
    expect(store.createDailySnapshot(), isNull);
    expect(store.listAutoSnapshots(), isEmpty);
    final other = LocalStore(dir);
    expect(other.save(_sample(remark: 'second')), isTrue);
    expect(store.load().document!.records.single.remark, 'second');
    expect(await store.saveAsync(_sample()), isTrue);
    expect(other.load().document!.records.single.remark, 'first');
  });
}

/// 同步覆盖写入（导入/清空）必须压过仍在途的旧异步写入。
void _syncOverrideWinsOverInFlightAsync() {
  test('在途异步写入被后续同步覆盖取代，不会把旧文档写回主文件', () async {
    final dir = Directory.systemTemp.createTempSync('my_hours_async_race_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final store = LocalStore(dir);
    store.load();

    final stale = store.saveAsync(_sample(remark: 'stale'));
    expect(store.save(_sample(remark: 'override')), isTrue);
    expect(await stale, isTrue);

    final result = store.load();
    expect(result.status, LoadStatus.ok);
    expect(result.document!.records.single.remark, 'override');
  });
}
