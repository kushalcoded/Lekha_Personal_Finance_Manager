import 'package:flutter/material.dart' show DateUtils;
import 'package:intl/intl.dart';

/// Formatters for various data types
class AppFormatters {
  /// The currency the user keeps their own books in, from Settings.
  ///
  /// Set once at the app root (see MyApp) rather than passed around: amounts
  /// are written in well over a hundred places, most of them with no `ref`.
  static String home = 'INR';

  /// What goes in front of an amount being typed.
  static String get symbol => _symbol(home, foreign: false);

  /// An amount from the user's own books.
  static String formatCurrency(double amount) => _money(amount, home);

  /// [amount] in the currency it was actually paid in, which may not be the
  /// user's own: "US$20", "€12.50", "AED 40".
  static String formatIn(double amount, String currency) =>
      _money(amount, currency);

  static String _money(double amount, String currency) {
    final value = amount.abs();
    final cents = NumberFormat.simpleCurrency(name: currency).decimalDigits!;
    final whole = cents == 0 || value - value.truncateToDouble() <= 0.0001;
    final digits = NumberFormat.decimalPatternDigits(
      locale: _countsInLakhs.contains(currency) ? 'en_IN' : 'en',
      decimalDigits: whole ? 0 : cents,
    ).format(value);
    final sign = amount < 0 ? '-' : '';
    return '$sign${_symbol(currency, foreign: currency != home)}$digits';
  }

  static const _countsInLakhs = {'INR', 'NPR', 'PKR', 'BDT'};

  static String _symbol(String currency, {required bool foreign}) {
    final symbol = NumberFormat.simpleCurrency(
      locale: 'en',
      name: currency,
    ).currencySymbol;
    // A dozen countries write "$" and two write "¥". At home it is obvious
    // which one; on a payment made abroad it is not.
    if (foreign && symbol == r'$') return '${currency.substring(0, 2)}\$';
    final ambiguous = foreign && symbol == '¥';
    // Letters ("dh", "kr", "Rs") read better, and less alike, as the code.
    if (ambiguous || RegExp(r'^[\p{L}.]+$', unicode: true).hasMatch(symbol)) {
      return '$currency ';
    }
    return symbol;
  }

  /// Pick the wording that matches [count].
  ///
  /// For the noun and for the verb, since English needs both: "1 receivable is
  /// overdue", not "1 receivables are overdue" — which is what the daily
  /// notification actually said.
  static String plural(int count, String one, String many) =>
      count == 1 ? one : many;

  /// Format date to readable format.
  ///
  /// `.toLocal()` because `DateFormat` renders whatever wall-clock fields the
  /// DateTime carries: hand it a UTC value and it prints the UTC day, which
  /// east of Greenwich is yesterday for the whole first part of the morning.
  /// Several timestamps here are deliberately stored UTC, and this is the
  /// boundary where they become something a person reads. A no-op for a value
  /// that is already local.
  static String formatDate(DateTime date, {String format = 'MMM dd, yyyy'}) {
    try {
      final formatter = DateFormat(format);
      return formatter.format(date.toLocal());
    } catch (e) {
      return date.toString();
    }
  }

  /// "Today", "Yesterday", or "Mon 7 Dec", with the year only when it is not
  /// this one.
  static String formatDay(DateTime date) {
    final day = date.toLocal();
    final now = DateTime.now();
    if (DateUtils.isSameDay(day, now)) return 'Today';
    if (DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day - 1))) {
      return 'Yesterday';
    }
    return DateFormat(
      day.year == now.year ? 'EEE d MMM' : 'd MMM yyyy',
    ).format(day);
  }

  /// Format date to time format. Local for the same reason as [formatDate] —
  /// and a clock time is off by the whole offset, not just at the boundary.
  static String formatTime(DateTime time, {String format = 'HH:mm'}) {
    try {
      final formatter = DateFormat(format);
      return formatter.format(time.toLocal());
    } catch (e) {
      return time.toString();
    }
  }

  /// Format date-time
  static String formatDateTime(DateTime dateTime) {
    return '${formatDate(dateTime)} at ${formatTime(dateTime)}';
  }

  /// Get relative time (e.g., "2 hours ago")
  static String getRelativeTime(DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inSeconds < 60) {
      return 'just now';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes}m ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours}h ago';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}d ago';
    } else {
      return formatDate(dateTime);
    }
  }

  /// Format percentage
  static String formatPercentage(double value, {int decimals = 1}) {
    return '${(value * 100).toStringAsFixed(decimals)}%';
  }
}
