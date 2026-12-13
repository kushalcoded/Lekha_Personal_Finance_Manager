/// How many days past a date somebody actually chose, or null when the debt is
/// not late.
///
/// Every debt carries a due date, and most of them nobody picked: a split gets
/// a week and a debt typed in by hand gets today. Counting those turned every
/// open debt red within a week, so "overdue" said nothing about any of them.
/// A split has nowhere to set one, and a hand-typed one left alone still falls
/// on the day it was made.
int? daysLate({
  required DateTime due,
  required DateTime created,
  required String? sourceExpenseId,
  DateTime? now,
}) {
  final dueDay = _day(due);
  if (sourceExpenseId != null || dueDay == _day(created)) return null;
  final late = _day(now ?? DateTime.now()).difference(dueDay).inDays;
  return late > 0 ? late : null;
}

/// UTC, so a night the clocks change is still one whole day.
DateTime _day(DateTime d) {
  final local = d.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}
