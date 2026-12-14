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
      date = word.replaceAll(_separators, '');
    }
    final number = normalizeNumericInput(word).replaceFirst(_currency, '');
    if (amountPattern.hasMatch(number)) {
      money = number;
      if (word.startsWith('-')) income = false;
      if (word.startsWith('+')) income = true;
    }
  }

  static final _monthDay = RegExp(
    r'^(?:(\d{4})[-/年])?(\d{1,2})[-/月](\d{1,2})日?$',
  );
  static final _date = RegExp(r'^\d[\d/年月日-]*$');
  static final _separators = RegExp(r'[/年月日-]');
  static final _currency = RegExp(r'^[+-]?[¥￥]?');
  final String word;
  String date = '';
  String money = '';
  bool? income;
}
