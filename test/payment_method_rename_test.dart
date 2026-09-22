import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_expanse_tracker/models/expense/expense_model.dart';
import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/providers/payment/payment_method_providers.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lekha_rename');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    await HiveService.initialize();
  });

  /// A user with [methods] and one expense paid with GPay.
  Future<(HiveService, PaymentMethodsNotifier)> seed(
    String userId,
    List<String> methods,
  ) async {
    final hive = HiveService();
    await hive.savePaymentMethods(userId, methods);
    await hive.addExpense(
      Expense(
        id: 'e-$userId',
        userId: userId,
        amount: 100,
        category: 'Food',
        date: DateTime(2026, 9, 1),
        paymentMethod: 'GPay',
        createdAt: DateTime(2026, 9, 1),
      ),
    );
    final container = ProviderContainer(
      overrides: [currentUserIdProvider.overrideWithValue(userId)],
    );
    addTearDown(container.dispose);
    return (hive, container.read(paymentMethodsProvider.notifier));
  }

  test('a rename is saved and carries the expenses across', () async {
    const userId = 'rename-user';
    final (hive, notifier) = await seed(userId, ['GPay', 'Cash']);

    expect(await notifier.rename('GPay', 'Google Pay'), isTrue);

    expect(hive.getPaymentMethods(userId), ['Google Pay', 'Cash']);
    expect(notifier.state, ['Google Pay', 'Cash']);
    expect(hive.getAllExpenses(userId).single.paymentMethod, 'Google Pay');
  });

  test('fixing only the case of a name saves', () async {
    const userId = 'case-user';
    final (hive, notifier) = await seed(userId, ['Gpay', 'Cash']);

    expect(await notifier.rename('Gpay', 'GPay'), isTrue);
    expect(hive.getPaymentMethods(userId), ['GPay', 'Cash']);
  });

  test(
    'merging moves the expenses and the default, and drops the old name',
    () async {
      const userId = 'merge-user';
      final (hive, notifier) = await seed(userId, ['GPay', 'UPI', 'Cash']);
      await notifier.setDefault('GPay');

      await notifier.merge('GPay', 'UPI');

      expect(hive.getPaymentMethods(userId), ['UPI', 'Cash']);
      expect(hive.getAllExpenses(userId).single.paymentMethod, 'UPI');
      expect(notifier.defaultFor(userId), 'UPI');
    },
  );
}
