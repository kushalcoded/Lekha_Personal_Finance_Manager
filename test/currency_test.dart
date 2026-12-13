import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/screens/expenses/utils/expense_helpers.dart';
import 'package:personal_expanse_tracker/screens/settings/providers/settings_providers.dart';
import 'package:personal_expanse_tracker/utils/amount_expression.dart';
import 'package:personal_expanse_tracker/utils/formatters/formatters.dart';

void main() {
  tearDown(() => AppFormatters.home = 'INR');

  test('your own books are written in your currency', () {
    expect(AppFormatters.formatCurrency(1234567), '₹12,34,567');
    AppFormatters.home = 'USD';
    expect(AppFormatters.formatCurrency(1234567.5), r'$1,234,567.50');
    expect(AppFormatters.formatCurrency(-20), r'-$20');
    expect(AppFormatters.formatIn(70, 'INR'), '₹70');
    AppFormatters.home = 'AED';
    expect(AppFormatters.formatCurrency(40), 'AED\u00A040');
    AppFormatters.home = 'JPY';
    expect(AppFormatters.formatCurrency(1200), '¥1,200');
  });

  test('every currency on offer can be written', () {
    for (final code in currencyNames.keys) {
      AppFormatters.home = code;
      expect(AppFormatters.formatCurrency(1500), endsWith('1,500'));
      expect(AppFormatters.symbol.trim(), isNotEmpty, reason: code);
    }
  });

  test('12,50 is one amount where a comma means a decimal', () {
    AppFormatters.home = 'EUR';
    expect(parseAmountExpression('12,50'), 12.5);
    expect(parseAmountExpression('12,50+3,5'), 16);
    expect(parseAmountExpression('1,200'), 1200);
    expect(parseAmountExpression('1,200.50'), 1200.5);
    expect(parseAmountExpression('12, 50'), 62);
  });

  test('the split note comes off again in any currency', () {
    for (final code in currencyNames.keys) {
      AppFormatters.home = code;
      final note = 'Dinner · Split ${AppFormatters.formatCurrency(1200.5)}';
      expect(note.replaceAll(splitNote, ''), 'Dinner', reason: code);
    }
    expect('Split with 2 friends'.replaceAll(splitNote, ''), contains('with'));
    expect('Split 500'.replaceAll(splitNote, ''), 'Split 500');
  });
}
