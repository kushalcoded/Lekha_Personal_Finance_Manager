import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/core/constants/app_icons.dart';
import 'package:personal_expanse_tracker/models/expense/expense_model.dart';
import 'package:personal_expanse_tracker/screens/dashboard/widgets/category_breakdown.dart';
import 'package:personal_expanse_tracker/screens/expenses/widgets/add_expense_modal.dart';
import 'package:personal_expanse_tracker/screens/review/review_card.dart';
import 'package:personal_expanse_tracker/theme/app_theme.dart';
import 'package:personal_expanse_tracker/utils/amount_expression.dart';
import 'package:personal_expanse_tracker/widgets/common/blocks.dart';

Expense _spent(String category) => Expense(
  id: category,
  userId: 'u',
  amount: 10,
  category: category,
  date: DateTime(2026, 12, 1),
  createdAt: DateTime(2026, 12, 1),
);

Future<void> _pump(WidgetTester tester, Widget child, {double text = 1}) async {
  tester.view
    ..physicalSize = const Size(320, 568)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(320, 568),
          textScaler: TextScaler.linear(text),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

void main() {
  group('categories offered for a payment', () {
    const available = ['Bills', 'Food', 'Fuel', 'Shopping', 'Travel'];
    final history = ['Fuel', 'Fuel', 'Food', 'Bills', 'Bills'].map(_spent);
    bool everyday(String c) => c != 'Bills';

    test('the most used everyday ones, and nothing picked', () {
      final s = suggestedCategories(
        lastTime: null,
        history: history,
        available: available,
        isEveryday: everyday,
      );
      expect(s.usual, isNull);
      expect(s.offered, ['Fuel', 'Food', 'Shopping']);
    });

    test('a shop seen before starts on its last category', () {
      final s = suggestedCategories(
        lastTime: 'Travel',
        history: history,
        available: available,
        isEveryday: everyday,
      );
      expect(s.usual, 'Travel');
      expect(s.offered, ['Travel', 'Fuel', 'Food']);
    });

    test('a category deleted since then is not offered', () {
      final s = suggestedCategories(
        lastTime: 'Gone',
        history: const [],
        available: available,
        isEveryday: everyday,
      );
      expect(s.usual, isNull);
      expect(s.offered, isNot(contains('Gone')));
    });
  });

  testWidgets('the number pad types a sum, deletes, and clears', (t) async {
    final amount = TextEditingController();
    addTearDown(amount.dispose);
    await _pump(t, NumberPad(controller: amount, onChanged: () {}));
    for (final key in ['4', '5', '0', '+', '8', '9']) {
      await t.tap(find.text(key));
    }
    expect(amount.text, '450+89');
    expect(parseAmountExpression(amount.text), 539);
    await t.tap(find.byIcon(AppIcons.delete));
    expect(amount.text, '450+8');
    await t.longPress(find.byIcon(AppIcons.delete));
    expect(amount.text, isEmpty);
  });

  // The smallest phone still around, with large text switched on.
  testWidgets('big numbers and long names fit a small phone', (t) async {
    await _pump(
      t,
      Column(
        children: [
          const HeroBlock(
            label: 'Left to spend',
            value: '₹1,23,45,678.90',
            caption: '12 days left · ₹10,28,806 a day',
          ),
          CategoryBreakdown(
            categories: [
              for (var i = 0; i < 12; i++)
                MapEntry('A very long category name $i', 100000.0 - i),
            ],
          ),
        ],
      ),
      text: 1.3,
    );
    expect(t.takeException(), isNull);
    expect(find.text('A very long category name 11'), findsOneWidget);
  });
}
