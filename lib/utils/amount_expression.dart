/// Calculator-style amount entry: '450+89', '450 89' and '450, 89' all mean
/// a sum; '500-60' subtracts. '15,000' is fifteen thousand. Used everywhere an
/// amount is typed.
library;

import 'formatters/formatters.dart';

final _separators = RegExp(r'[,\s]+');

/// Commas placed the way thousands are written, 15,000 or 1,00,000, rather than
/// between two amounts. Read as separators, they saved a ₹15,000 budget as ₹15.
///
/// No lookbehind here: iPhones before iOS 16.4 reject the whole pattern.
final _grouped = RegExp(
  r'(^|[^\d.,])(\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})+,\d{3})(?![\d,])',
);

/// 12,50 for 12.50, as most of Europe writes it. Their phone keypads offer no
/// full stop, so outside India it is one amount and not two.
final _decimalComma = RegExp(r'(\d),(\d{1,2})(?![\d,.])');
final _numberToken = RegExp(r'[+-]?\d*\.?\d+');
final _validExpression = RegExp(r'^[+-]?\d*\.?\d+([+-]\d*\.?\d+)*$');

String _normalize(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'[₹$€£¥]'), '');
  s = s.replaceAllMapped(
    _grouped,
    (m) => '${m[1]}${m[2]!.replaceAll(',', '')}',
  );
  if (AppFormatters.home != 'INR') {
    s = s.replaceAllMapped(_decimalComma, (m) => '${m[1]}.${m[2]}');
  }
  s = s.replaceAll(_separators, '+');
  s = s.replaceAll(RegExp(r'\+{2,}'), '+');
  // Trailing/leading separator while mid-typing shouldn't kill the parse.
  s = s.replaceAll(RegExp(r'^\+|[+-]$'), '');
  return s;
}

/// The evaluated amount, or null when [raw] isn't a valid expression.
double? parseAmountExpression(String raw) {
  final s = _normalize(raw);
  if (s.isEmpty || !_validExpression.hasMatch(s)) return null;
  var total = 0.0;
  for (final m in _numberToken.allMatches(s)) {
    total += double.parse(m.group(0)!);
  }
  return total;
}

/// True when a computed-total hint is worth showing: there is more than one
/// term, or a comma, which could have been meant either way.
bool isMultiTermAmount(String raw) {
  final s = _normalize(raw);
  if (!_validExpression.hasMatch(s)) return false;
  return _numberToken.allMatches(s).length > 1 || raw.contains(',');
}
