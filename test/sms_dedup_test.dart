import 'package:flutter_test/flutter_test.dart';
import 'package:personal_expanse_tracker/models/pending/pending_transaction.dart';
import 'package:personal_expanse_tracker/providers/sms/sms_providers.dart';
import 'package:personal_expanse_tracker/screens/expenses/utils/expense_helpers.dart';
import 'package:personal_expanse_tracker/utils/formatters/formatters.dart';

PendingTransaction _txn(double amount, DateTime dt) => PendingTransaction(
  id: '$amount-$dt',
  amount: amount,
  dateTime: dt,
  rawBody: 'x',
  createdAt: dt,
);

void main() {
  final base = DateTime(2026, 7, 16, 20, 53);

  test('same amount seconds apart is a duplicate (re-sent / bank+UPI)', () {
    final existing = [_txn(820, base)];
    expect(
      isDuplicateTransaction(
        existing,
        820,
        base.add(const Duration(seconds: 40)),
      ),
      isTrue,
    );
  });

  test('same amount well outside the window is NOT a duplicate', () {
    final existing = [_txn(820, base)];
    expect(
      isDuplicateTransaction(
        existing,
        820,
        base.add(const Duration(minutes: 10)),
      ),
      isFalse,
    );
  });

  test('different amount at the same time is NOT a duplicate', () {
    final existing = [_txn(820, base)];
    expect(isDuplicateTransaction(existing, 500, base), isFalse);
  });

  test('empty history is never a duplicate', () {
    expect(isDuplicateTransaction(const [], 820, base), isFalse);
  });

  test('a time from the cloud is shown in local time', () {
    // Left in UTC, a 2:15 pm payment in India read 8:45 am, and one made
    // before dawn landed on the day before.
    final at = parseCloudReceivedAt('2026-12-12T08:45:32+00:00');
    expect(at.isUtc, isFalse);
    expect(at.toUtc(), DateTime.utc(2026, 12, 12, 8, 45, 32));
  });

  test('a card says where it was found', () {
    PendingTransaction from(String id) => PendingTransaction(
      id: id,
      amount: 70,
      dateTime: base,
      rawBody: 'HDFC Bank · UPI',
      createdAt: base,
    );
    expect(detectionSource(from('mail_1')), 'From your bank email');
    expect(detectionSource(from('shot_1')), 'From a screenshot');
    expect(detectionSource(from('abc')), 'Detected from SMS');
    // The label the server writes is kept as it is.
    expect(smsSenderLabel('HDFC Bank · UPI'), 'HDFC Bank · UPI');
  });

  group('a payment in another currency', () {
    PendingTransaction paid(double amount, String currency) =>
        PendingTransaction(
          id: 'mail_1',
          amount: amount,
          dateTime: base,
          rawBody: 'Chase · Card',
          createdAt: base,
          currency: currency,
        );

    test('is shown in that currency, never as rupees', () {
      expect(AppFormatters.formatIn(20, 'USD'), r'US$20');
      expect(AppFormatters.formatIn(20.5, 'CAD'), r'CA$20.50');
      expect(AppFormatters.formatIn(12.5, 'EUR'), '€12.50');
      expect(AppFormatters.formatIn(1200, 'JPY'), 'JPY\u00A01,200');
      expect(AppFormatters.formatIn(40, 'AED'), 'AED\u00A040');
      expect(AppFormatters.formatIn(70, 'INR'), '₹70');
    });

    test('does not fill in the amount', () {
      expect(prefillAmount(paid(20, 'USD'), home: 'INR'), isNull);
      expect(prefillAmount(paid(70, 'INR'), home: 'INR'), 70);
      expect(prefillAmount(paid(20, 'USD'), home: 'USD'), 20);
      expect(
        detectionLabel(paid(20, 'USD'), home: 'INR'),
        contains(r'US$20, enter it in INR'),
      );
      expect(
        detectionLabel(paid(70, 'INR'), home: 'INR'),
        isNot(contains('enter')),
      );
    });

    test('survives being saved, and older cards are rupees', () {
      final json = paid(20, 'USD').toJson();
      expect(PendingTransaction.fromJson(json).currency, 'USD');
      expect(
        PendingTransaction.fromJson(json..remove('currency')).currency,
        'INR',
      );
      expect(
        paid(20, 'USD').copyWith(status: PendingStatus.added).currency,
        'USD',
      );
    });
  });

  group('smsSenderLabel', () {
    test('reads the sender and the channel out of a bank template', () {
      expect(
        smsSenderLabel('HDFC Bank: Rs.450 debited via UPI'),
        'HDFC Bank · UPI',
      );
      expect(smsSenderLabel('SBI - Rs.2000 withdrawn at ATM'), 'SBI · ATM');
    });

    test('trims a long sender and survives a body with no separator', () {
      expect(
        smsSenderLabel('Rs 300 spent on your debit card'),
        'Rs 300 · Card',
      );
      expect(smsSenderLabel('   '), 'Bank SMS');
    });

    // Only the label is uploaded, so a device that pulls a row and pushes it
    // back re-labels a label. That has to be a no-op or the card would erode
    // a word at a time on every sync.
    test('a label survives being labelled again', () {
      for (final body in [
        'HDFC Bank: Rs.450 debited via UPI',
        'SBI - Rs.2000 withdrawn at ATM',
        'Rs 300 spent on your debit card',
        '   ',
      ]) {
        final once = smsSenderLabel(body);
        expect(smsSenderLabel(once), once, reason: body);
      }
    });
  });
}
