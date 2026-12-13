import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

import 'package:personal_expanse_tracker/main.dart' show navigatorKey;
import 'package:personal_expanse_tracker/models/pending/pending_transaction.dart';
import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/screens/review/review_screen.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';
import 'package:personal_expanse_tracker/services/supabase/supabase_service.dart';
import 'package:personal_expanse_tracker/theme/app_theme.dart';

PendingTransaction _payment(String id, double amount, {String? shop}) =>
    PendingTransaction(
      id: id,
      amount: amount,
      dateTime: DateTime(2026, 12, 12, 20),
      rawBody: 'HDFC Bank · UPI',
      createdAt: DateTime(2026, 12, 12, 20),
      merchant: shop,
    );

/// Deciding on a detected payment, against the real on-device storage: this is
/// the one screen where a slip loses money from the books without a trace.
void main() {
  final hive = HiveService();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lekha_review');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(
      fileInput:
          'SUPABASE_URL=http://localhost:54321\nSUPABASE_ANON_KEY=test-key',
    );
    await SupabaseService.initialize();
    await HiveService.initialize();
  });

  PendingStatus statusOf(String id) =>
      hive.getPendingTransactions().firstWhere((t) => t.id == id).status;

  /// Storage writes are real disk work, which only finishes outside the fake
  /// clock the test runs on.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('add in one tap, undo, ignore, undo', (t) async {
    await t.runAsync(() async {
      await hive.savePendingTransaction(_payment('a', 114, shop: 'Swiggy'));
      await hive.savePendingTransaction(_payment('b', 48));
    });
    final container = ProviderContainer(
      overrides: [
        currentUserIdProvider.overrideWithValue('u'),
        isAuthenticatedProvider.overrideWithValue(false),
      ],
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: AppTheme.darkTheme,
          home: const ReviewScreen(),
        ),
      ),
    );
    await t.pump();

    await t.tap(find.text('Food').first);
    await t.pump();
    await t.tap(find.text('Add to Food'));
    await settle(t);

    final added = hive.getAllExpenses('u');
    expect(added, hasLength(1));
    expect(added.single.amount, 114);
    expect(added.single.category, 'Food');
    expect(added.single.date, DateTime(2026, 12, 12, 20));
    expect(added.single.description, isNull, reason: 'shop names stay out');
    expect(statusOf('a'), PendingStatus.added);
    expect(find.text('Swiggy'), findsNothing);

    await t.tap(find.text('Undo'));
    await settle(t);
    expect(hive.getAllExpenses('u'), isEmpty);
    expect(statusOf('a'), PendingStatus.pending);
    expect(find.text('Swiggy'), findsOneWidget);
    // The shop is remembered, so next time Food is already chosen.
    expect(find.text('Add to Food'), findsOneWidget);

    await t.tap(find.text('Ignore').first);
    await settle(t);
    expect([
      statusOf('a'),
      statusOf('b'),
    ], unorderedEquals([PendingStatus.dismissed, PendingStatus.pending]));
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(statusOf('a'), PendingStatus.pending);
    expect(statusOf('b'), PendingStatus.pending);
    expect(hive.getAllExpenses('u'), isEmpty);

    await t.pumpWidget(const SizedBox());
    container.dispose();
    await t.pump(const Duration(seconds: 10));
  });
}
