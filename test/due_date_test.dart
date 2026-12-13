import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/models/debt/due_date.dart';

void main() {
  final now = DateTime(2026, 12, 13, 18);
  int? late(DateTime due, {DateTime? created, String? from}) => daysLate(
    due: due,
    created: created ?? DateTime(2026, 11, 1, 9),
    sourceExpenseId: from,
    now: now,
  );

  test('late only against a date somebody chose', () {
    expect(late(DateTime(2026, 12, 10)), 3);
    expect(late(DateTime(2026, 12, 10), from: 'expense-1'), isNull);
    final made = DateTime(2026, 11, 1, 9);
    expect(late(DateTime(2026, 11, 1, 23), created: made), isNull);
  });

  test('due today or later is not late', () {
    expect(late(DateTime(2026, 12, 13, 1)), isNull);
    expect(late(DateTime(2027, 1, 2)), isNull);
  });
}
