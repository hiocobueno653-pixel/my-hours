import 'constants.dart';
import 'models.dart';

/// 在本月内按空格组合搜索。只解析一次输入，不在每条账目上重复构造正则。
class LedgerSearch {
  LedgerSearch(String query)
    : _terms = query
          .trim()
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .map(_Term.new)
          .toList();

  final List<_Term> _terms;

  bool matches(LedgerEntry entry) {
    if (_terms.isEmpty) return true;
    final income = entry.type == LedgerType.income;
    final mood = entry.mood;
    final text =
        '${entry.category}\n${entry.remark}\n${income ? '收入' : '支出'}'
                '\n${mood == null ? '' : expenseMoodLabel(mood)}'
            .toLowerCase();
    String? amount;
    String? date;
    for (final term in _terms) {
      if (text.contains(term.word)) continue;
      if (term.date.isNotEmpty &&
          (date ??= entry.date.replaceAll('-', '')).contains(term.date)) {
        continue;
      }
      if (term.money.isNotEmpty &&
          (term.income == null || term.income == income) &&
          (amount ??= entry.amount.toStringAsFixed(2)).contains(term.money)) {
        continue;
      }
      return false;
    }
    return true;
  }
}

class _Term {
  _Term(this.word) {
    final match = _monthDay.firstMatch(word);
    if (match != null) {
      date =
          '${match[1] ?? ''}${match[2]!.padLeft(2, '0')}${match[3]!.padLeft(2, '0')}';
    } else if (_date.hasMatch(word)) {
      final digits = word.replaceAll(_separators, '');
      if (_isPlausibleDateDigits(digits)) date = digits;
    }
    final number = normalizeNumericInput(
      word,
    ).replaceFirst(_currency, '').replaceFirst(_suffix, '');
    if (amountPattern.hasMatch(number)) {
      money = number;
      if (word.startsWith('-')) income = false;
      if (word.startsWith('+')) income = true;
    }
  }

  /// 裸数字只有长得像日期（MMDD / YYYY / YYYYMM / YYYYMMDD）才参与日期匹配。
  /// 否则搜「12」会命中整月每一条 `2026-12-xx`，金额筛选形同虚设。
  static bool _isPlausibleDateDigits(String digits) {
    bool range(String part, int min, int max) {
      final value = int.tryParse(part);
      return value != null && value >= min && value <= max;
    }

    bool validYear(String part) =>
        part.length == 4 && range(part, 1900, 2199);
    switch (digits.length) {
      case 4:
        // MMDD 或单独年份。
        if (range(digits.substring(0, 2), 1, 12) &&
            range(digits.substring(2), 1, 31)) {
          return true;
        }
        return validYear(digits);
      case 6:
        return validYear(digits.substring(0, 4)) &&
            range(digits.substring(4), 1, 12);
      case 8:
        return validYear(digits.substring(0, 4)) &&
            range(digits.substring(4, 6), 1, 12) &&
            range(digits.substring(6), 1, 31);
      default:
        return false;
    }
  }

  static final _monthDay = RegExp(
    r'^(?:(\d{4})[-/年])?(\d{1,2})[-/月](\d{1,2})日?$',
  );
  static final _date = RegExp(r'^\d[\d/年月日-]*$');
  static final _separators = RegExp(r'[/年月日-]');
  static final _currency = RegExp(r'^[+-]?[¥￥]?');
  static final _suffix = RegExp(r'[元块角分]+$');
  final String word;
  String date = '';
  String money = '';
  bool? income;
}
