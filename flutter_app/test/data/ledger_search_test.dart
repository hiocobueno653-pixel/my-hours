import 'package:flutter_test/flutter_test.dart';
import 'package:my_hours/data/ledger_search.dart';
import 'package:my_hours/data/models.dart';

void main() {
  const lunch = LedgerEntry(
    id: 'lunch',
    date: '2026-01-09',
    type: LedgerType.expense,
    category: '餐饮',
    amount: 1234.5,
    remark: 'Lunch 团建',
    mood: ExpenseMood.joyful,
  );

  test('按分类、备注、收支方向和心情交叉缩小结果', () {
    expect(LedgerSearch(' 餐饮  团建 LUNCH 超满足 支出 ').matches(lunch), isTrue);
    expect(LedgerSearch('午饭 超满足').matches(lunch), isFalse);
    expect(LedgerSearch('团建 收入').matches(lunch), isFalse);
    expect(LedgerSearch('  ').matches(lunch), isTrue);
  });

  test('月日补零、ISO 和紧凑日期都命中，孤立分隔符不再匹配全部', () {
    for (final query in ['1月9日', '1/9', '2026-01-09', '0109', '2026年1月9日']) {
      expect(LedgerSearch(query).matches(lunch), isTrue, reason: query);
    }
    for (final query in ['-', '--', '¥', '1/10', '2025-01-09']) {
      expect(LedgerSearch(query).matches(lunch), isFalse, reason: query);
    }
  });

  test('支持千分位、金额小数尾零以及有方向的收支金额', () {
    for (final query in [
      '1234',
      '1,234.5',
      '￥1，234.50',
      '-¥1,234.50',
      '餐饮 1234.50',
    ]) {
      expect(LedgerSearch(query).matches(lunch), isTrue, reason: query);
    }
    expect(LedgerSearch('+1234.50').matches(lunch), isFalse);
  });

  test('裸数字不再误命中日期，带单位后缀的金额也能搜到', () {
    const entry = LedgerEntry(
      id: 'e',
      date: '2026-12-05',
      type: LedgerType.expense,
      category: '餐饮',
      amount: 50,
    );
    expect(LedgerSearch('12').matches(entry), isFalse);
    expect(LedgerSearch('50元').matches(entry), isTrue);
    expect(LedgerSearch('50块').matches(entry), isTrue);
    expect(LedgerSearch('12月5日').matches(entry), isTrue);
    expect(LedgerSearch('202612').matches(entry), isTrue);
  });
}
