import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/backup.dart';
import 'package:my_hours/data/ledger.dart';
import 'package:my_hours/data/models.dart';
import 'package:my_hours/data/persistence.dart';
import 'package:my_hours/data/profiles.dart';

/// 情绪价值新增持久化字段（心愿目标 / 消费心情）向后兼容测试：
/// 1. 缺省为 null，且未设置时不污染 v4 备份 JSON 键集合；
/// 2. 旧版 v1–v4 备份缺少新字段时 100% 正常解析；
/// 3. 带新字段的备份与本地持久化往返完全保留，异常值静默降级为 null 不丢条。
void main() {
  group('心愿锚点（BudgetTargets）向后兼容', () {
    test('未设置心愿时缺省为 null 且 toJson 不输出多余字段', () {
      const targets = BudgetTargets(
        monthlyExpenseBudget: 3000,
        monthlyIncomeGoal: 8000,
      );
      expect(targets.wishName, isNull);
      expect(targets.wishAmount, isNull);
      expect(targets.hasWish, isFalse);

      final json = targets.toJson();
      expect(json.containsKey('wishName'), isFalse);
      expect(json.containsKey('wishAmount'), isFalse);
      expect(json['monthlyExpenseBudget'], 3000);
      expect(json['monthlyIncomeGoal'], 8000);
    });

    test('旧版无心愿字段的 JSON 归一化兼容', () {
      final parsed = normalizeBudgetTargets({
        'monthlyExpenseBudget': 2500,
        'monthlyIncomeGoal': 7000,
      });
      expect(parsed.monthlyExpenseBudget, 2500);
      expect(parsed.monthlyIncomeGoal, 7000);
      expect(parsed.wishName, isNull);
      expect(parsed.wishAmount, isNull);
      expect(parsed.hasWish, isFalse);
    });

    test('带心愿字段可完整往返，且非法/半残心愿安全回落为 null', () {
      const targets = BudgetTargets(
        monthlyExpenseBudget: 2000,
        monthlyIncomeGoal: 6000,
        wishName: '降噪耳机',
        wishAmount: 1299.5,
      );
      expect(targets.hasWish, isTrue);
      final roundTrip = normalizeBudgetTargets(targets.toJson());
      expect(roundTrip.wishName, '降噪耳机');
      expect(roundTrip.wishAmount, 1299.5);
      expect(roundTrip.hasWish, isTrue);

      final missingAmount = normalizeBudgetTargets({
        'monthlyExpenseBudget': 1000,
        'monthlyIncomeGoal': 0,
        'wishName': '蓝牙音箱',
        'wishAmount': 0,
      });
      expect(missingAmount.wishName, isNull);
      expect(missingAmount.wishAmount, isNull);

      final invalidAmount = normalizeBudgetTargets({
        'monthlyExpenseBudget': 1000,
        'monthlyIncomeGoal': 0,
        'wishName': '相机',
        'wishAmount': -50,
      });
      expect(invalidAmount.wishName, isNull);
      expect(invalidAmount.wishAmount, isNull);
    });
  });

  group('消费心情（LedgerEntry.mood）向后兼容', () {
    test('未设置心情时缺省为 null 且 toJson 不输出 mood 键', () {
      const entry = LedgerEntry(
        id: 'e-1',
        date: '2026-08-02',
        type: LedgerType.expense,
        amount: 42.5,
        category: '餐饮',
        remark: '午饭',
      );
      expect(entry.mood, isNull);
      final json = entry.toJson();
      expect(json.containsKey('mood'), isFalse);
    });

    test('支出心情完整往返；收入条或未知 mood 值静默回落 null 且不丢条', () {
      const joyful = LedgerEntry(
        id: 'e-joy',
        date: '2026-08-03',
        type: LedgerType.expense,
        amount: 68,
        category: '餐饮',
        remark: '火锅',
        mood: ExpenseMood.joyful,
      );
      final parsedJoy = normalizeLedgerEntry(joyful.toJson());
      expect(parsedJoy, isNotNull);
      expect(parsedJoy!.mood, ExpenseMood.joyful);
      expect(parsedJoy.amount, 68);

      final unknownMood = normalizeLedgerEntry({
        ...joyful.toJson(),
        'mood': 'future_mood_v99',
      });
      expect(unknownMood, isNotNull);
      expect(unknownMood!.id, 'e-joy');
      expect(unknownMood.mood, isNull);

      final incomeWithMood = normalizeLedgerEntry({
        'id': 'inc-1',
        'date': '2026-08-04',
        'type': 'income',
        'amount': 500,
        'category': '奖金',
        'remark': '',
        'mood': 'joyful',
      });
      expect(incomeWithMood, isNotNull);
      expect(incomeWithMood!.mood, isNull);
    });

    test('v4 备份与 LocalStore 持久化往返保留心愿与消费心情', () {
      final dir = Directory.systemTemp.createTempSync('my_hours_emotion_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final store = LocalStore(dir);
      const doc = StoreDocument(
        records: [WorkDayRecord(date: '2026-08-05', hours: 8, rate: 30)],
        entries: [
          LedgerEntry(
            id: 'exp-1',
            date: '2026-08-05',
            type: LedgerType.expense,
            amount: 88,
            category: '餐饮',
            remark: '聚餐',
            mood: ExpenseMood.joyful,
          ),
          LedgerEntry(
            id: 'exp-2',
            date: '2026-08-06',
            type: LedgerType.expense,
            amount: 39,
            category: '购物',
            remark: '冲动消费',
            mood: ExpenseMood.regret,
          ),
        ],
        customCategories: [],
        workProfiles: [WorkProfile(id: 'work-default', name: '默认工作', hourlyRate: 30)],
        budgetTargets: BudgetTargets(
          monthlyExpenseBudget: 2000,
          monthlyIncomeGoal: 6000,
          wishName: '降噪耳机',
          wishAmount: 1299,
        ),
      );
      expect(store.save(doc), isTrue);

      final loaded = store.load();
      expect(loaded.status, LoadStatus.ok);
      expect(loaded.document!.budgetTargets.wishName, '降噪耳机');
      expect(loaded.document!.budgetTargets.wishAmount, 1299);
      expect(loaded.document!.entries.first.mood, ExpenseMood.joyful);
      expect(loaded.document!.entries.last.mood, ExpenseMood.regret);

      final backup = createBackupPayload(
        records: doc.records,
        entries: doc.entries,
        customCategories: doc.customCategories,
        workProfiles: doc.workProfiles,
        budgetTargets: doc.budgetTargets,
      );
      final reparsed = parseBackupText(jsonEncode(backup.toJson()));
      expect(reparsed.budgetTargets.wishName, '降噪耳机');
      expect(reparsed.budgetTargets.wishAmount, 1299);
      expect(reparsed.entries[0].mood, ExpenseMood.joyful);
      expect(reparsed.entries[1].mood, ExpenseMood.regret);
    });
  });
}
