import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/utils/amount_expression.dart';

void main() {
  test('plain numbers still parse', () {
    expect(parseAmountExpression('480'), 480);
    expect(parseAmountExpression('45.50'), 45.5);
    expect(parseAmountExpression(' 480 '), 480);
    expect(parseAmountExpression('₹480'), 480);
  });

  test('plus, space, and comma all sum', () {
    expect(parseAmountExpression('450+89'), 539);
    expect(parseAmountExpression('450 89'), 539);
    expect(parseAmountExpression('450, 89'), 539);
    expect(parseAmountExpression('450+89+11'), 550);
    expect(parseAmountExpression('10.5 4.5'), 15);
  });

  test('thousands are one number, however they are grouped', () {
    expect(parseAmountExpression('15,000'), 15000);
    expect(parseAmountExpression('1,00,000'), 100000);
    expect(parseAmountExpression('1,234,567'), 1234567);
    expect(parseAmountExpression('₹1,200.50'), 1200.5);
    expect(parseAmountExpression('15,000+500'), 15500);
    // Not how anybody groups digits, so still two amounts.
    expect(parseAmountExpression('450,89'), 539);
    expect(parseAmountExpression('450, 890'), 1340);
    expect(isMultiTermAmount('15,000'), isTrue, reason: 'show what it means');
  });

  test('minus subtracts', () {
    expect(parseAmountExpression('500-60'), 440);
    expect(parseAmountExpression('500-60+10'), 450);
  });

  test('mid-typing separators do not kill the parse', () {
    expect(parseAmountExpression('450+'), 450);
    expect(parseAmountExpression('450,'), 450);
    expect(parseAmountExpression('450 '), 450);
  });

  test('garbage is rejected', () {
    expect(parseAmountExpression(''), isNull);
    expect(parseAmountExpression('abc'), isNull);
    expect(parseAmountExpression('45a'), isNull);
    expect(parseAmountExpression('+'), isNull);
    expect(parseAmountExpression('4..5'), isNull);
  });

  test('multi-term detection drives the live hint', () {
    expect(isMultiTermAmount('450+89'), isTrue);
    expect(isMultiTermAmount('450, 89'), isTrue);
    expect(isMultiTermAmount('480'), isFalse);
    expect(isMultiTermAmount('abc'), isFalse);
  });
}
