import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';

StoreDocument _sample({String remark = 'first'}) => StoreDocument(
  records: [
    WorkDayRecord(date: '2026-08-15', hours: 8, remark: remark),
  ],
  entries: const [],
  customCategories: const [],
  workProfiles: const [
    WorkProfile(id: 'work-default', name: '默认工作', hourlyRate: 20),
  ],
  budgetTargets: const BudgetTargets(),
);

void main() {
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
}
