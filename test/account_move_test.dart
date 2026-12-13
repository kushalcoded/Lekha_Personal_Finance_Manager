import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:personal_expanse_tracker/models/expense/expense_model.dart';
import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/services/backup/rehome_snapshot.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';
import 'package:personal_expanse_tracker/services/sync/snapshot_merge.dart';

Expense _expense(String id, String userId, {double amount = 100}) => Expense(
  id: id,
  userId: userId,
  amount: amount,
  category: 'Food',
  date: DateTime(2026, 9, 14),
  createdAt: DateTime(2026, 9, 14),
);

/// Moving data between account ids. Everyone went through this when the app
/// moved to a new backend and every account id changed, with the copy on the
/// device often the only one left.
void main() {
  final hive = HiveService();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lekha_move');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    await HiveService.initialize();
  });

  setUp(() async {
    for (final name in ['receivables', 'expenses', 'payables']) {
      expect(Hive.isBoxOpen(name), isTrue);
    }
    for (final id in {
      ...hive.otherAccountsWithData(''),
      localUserId,
      'old',
      'new',
      'other',
    }) {
      await hive.clearDataFor(id);
    }
    await Hive.box<Map>('sync_metadata').clear();
    await hive.clearLocalMutationMarker();
  });

  Map<String, dynamic> cloudOf(String userId, List<String> ids) => {
    ...hive.createLocalBackupSnapshot(userId),
    'expenses': [
      for (final id in ids)
        {
          'id': id,
          'userId': userId,
          'amount': 1.0,
          'category': 'Food',
          'date': '2026-09-14T00:00:00.000',
          'createdAt': '2026-09-14T00:00:00.000',
        },
    ],
  };

  test('a download leaves another account\'s records alone', () async {
    // It emptied every box first. After the backend moved, the first sign-in
    // would have wiped the only copy of everything the person had.
    await hive.addExpense(_expense('mine-from-before', 'old'));
    await hive.setMonthlyBudget('old', DateTime(2026, 9), 15000);

    await hive.restoreFromBackup(cloudOf('new', ['from-cloud']));

    expect(hive.getAllExpenses('new').single.id, 'from-cloud');
    expect(hive.getAllExpenses('old').single.id, 'mine-from-before');
    expect(hive.getMonthlyBudget('old', DateTime(2026, 9)), 15000);
    expect(hive.otherAccountsWithData('new'), {'old'});
  });

  test('records, budgets and history all move to the new account', () async {
    await hive.addExpense(_expense('e1', 'old'));
    await hive.setMonthlyBudget('old', DateTime(2026, 9), 15000);
    await hive.saveSettings('old', {
      'currentCycleBudget': 15000,
      'cycleHistory': [
        {'id': 'cycle_1', 'userId': 'old'},
      ],
    });

    await hive.adoptUserData('old', 'new');

    expect(hive.getAllExpenses('new').single.id, 'e1');
    expect(hive.getAllExpenses('old'), isEmpty);
    expect(hive.getMonthlyBudget('new', DateTime(2026, 9)), 15000);
    expect(hive.getSettings('new')['currentCycleBudget'], 15000);
    expect(
      (hive.getSettings('new')['cycleHistory'] as List).single['userId'],
      'new',
    );
    expect(hive.getSettings('old'), isEmpty);
    expect(hive.otherAccountsWithData('new'), isEmpty);
  });

  test('seeded defaults never replace real settings', () async {
    // Signing back in seeded the default categories first; finding settings
    // already there, the move then skipped the real ones altogether.
    await hive.saveSettings('old', {
      'currentCycleBudget': 15000,
      'categories': ['Rakhi'],
    });
    await hive.seedSetting('new', 'categories', ['Food', 'Rent']);

    await hive.adoptUserData('old', 'new');

    expect(hive.getSettings('new')['categories'], ['Rakhi']);
    expect(hive.getSettings('new')['currentCycleBudget'], 15000);
  });

  test('a seed is not an edit', () async {
    await hive.clearLocalMutationMarker();
    await hive.seedSetting('new', 'categories', ['Food']);
    expect(hive.lastLocalMutationAt, isNull);
    expect(
      hive.createLocalBackupSnapshot('new')['settingsClock'],
      isNot(contains('categories')),
    );
    await hive.seedSetting('new', 'categories', ['Other']);
    expect(hive.getSettings('new')['categories'], ['Food']);
  });

  test('a second device merges without undoing newer edits', () async {
    // Both devices hold the same expense. The first moved to the new account,
    // edited it and uploaded. The second arrives later with the older copy,
    // plus one expense only it has.
    await hive.addExpense(_expense('shared', 'old', amount: 100));
    await hive.addExpense(_expense('only-here', 'old'));
    await hive.adoptUserData('old', 'new');

    final local = hive.createLocalBackupSnapshot('new');
    final cloud = cloudOf('new', ['shared'])
      ..['recordClock'] = {
        'expense:shared': {
          'at': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 5))
              .toIso8601String(),
          'deleted': false,
        },
      };
    (cloud['expenses'] as List).single['amount'] = 250.0;

    await hive.applyMergedSnapshot(mergeSnapshots(local, cloud), 'new');
    final after = {for (final e in hive.getAllExpenses('new')) e.id: e.amount};
    expect(after, {'shared': 250.0, 'only-here': 100.0});
  });

  test('moving does not re-stamp when records last changed', () async {
    await hive.addExpense(_expense('e1', 'old'));
    final before = hive.createLocalBackupSnapshot('old')['recordClock'] as Map;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await hive.adoptUserData('old', 'new');
    final after = hive.createLocalBackupSnapshot('new')['recordClock'] as Map;
    expect(after['expense:e1'], before['expense:e1']);
  });

  test('a snapshot carries only its own account', () async {
    await hive.addExpense(_expense('theirs', 'other'));
    await hive.setMonthlyBudget('other', DateTime(2026, 9), 9);
    final snapshot = hive.createLocalBackupSnapshot('new');
    expect(snapshot['recordClock'], isEmpty);
    expect(snapshot['monthlyBudgets'], isEmpty);
  });

  test('only data synced to this backend counts as safe to clear', () async {
    expect(hive.isSafeIn('old', 'new.example'), isFalse);
    await hive.markSyncedTo('old', 'gone.example');
    expect(hive.isSafeIn('old', 'new.example'), isFalse);
    await hive.markSyncedTo('old', 'new.example');
    expect(hive.isSafeIn('old', 'new.example'), isTrue);
    await hive.addExpense(_expense('unsynced', 'old'));
    expect(hive.isSafeIn('old', 'new.example'), isFalse);
  });

  group('rehomeSnapshot', () {
    test('re-addresses every record to the account restoring it', () async {
      await hive.addExpense(_expense('e1', 'old'));
      await hive.setMonthlyBudget('old', DateTime(2026, 9), 15000);
      final backup = hive.createLocalBackupSnapshot('old');

      await hive.restoreFromBackup(rehomeSnapshot(backup, 'new'));

      expect(hive.getAllExpenses('new').single.id, 'e1');
      expect(hive.getMonthlyBudget('new', DateTime(2026, 9)), 15000);
    });

    test('refuses a file that is not a backup', () {
      expect(() => rehomeSnapshot({}, 'new'), throwsFormatException);
      expect(
        () => rehomeSnapshot({'userId': 'old'}, 'new'),
        throwsFormatException,
      );
    });
  });

  // Runs only where a real backup is at hand:
  //   LEKHA_BACKUP=<file> flutter test test/account_move_test.dart
  final path = Platform.environment['LEKHA_BACKUP'];
  test('a real backup survives the whole move', () async {
    final payload = Map<String, dynamic>.from(
      (jsonDecode(File(path!).readAsStringSync()) as Map)['payload'] as Map,
    );
    int count(Map snapshot, String key) => (snapshot[key] as List).length;
    // Older debts carry no remaining figure, which means nothing is paid yet.
    double sum(Map snapshot, String key, String field) =>
        (snapshot[key] as List).fold(
          0.0,
          (t, r) => t + ((r[field] ?? r['amount']) as num),
        );

    void same(Map<String, dynamic> after) {
      for (final key in [
        'expenses',
        'receivables',
        'payables',
        'recurringTemplates',
      ]) {
        expect(count(after, key), count(payload, key), reason: key);
        expect(
          (after[key] as List).every((r) => r['userId'] == after['userId']),
          isTrue,
          reason: '$key all belong to the new account',
        );
      }
      expect(
        sum(after, 'expenses', 'amount'),
        closeTo(sum(payload, 'expenses', 'amount'), 0.001),
      );
      expect(
        sum(after, 'receivables', 'remainingAmount'),
        closeTo(sum(payload, 'receivables', 'remainingAmount'), 0.001),
      );
      final was = payload['settings'] as Map;
      final now = after['settings'] as Map;
      for (final key in was.keys.where((k) => k != 'cycleHistory')) {
        expect(now[key], was[key], reason: 'setting $key');
      }
      expect(count(now, 'cycleHistory'), count(was, 'cycleHistory'));
    }

    // Imported into a new account, as on the iPhone.
    await hive.restoreFromBackup(rehomeSnapshot(payload, 'new'));
    same(hive.createLocalBackupSnapshot('new'));

    // Then carried from one account id to another, as on a phone that still
    // has everything from before the move.
    await hive.seedSetting('other', 'categories', ['Food']);
    await hive.adoptUserData('new', 'other');
    same(hive.createLocalBackupSnapshot('other'));
  }, skip: path == null ? 'set LEKHA_BACKUP to run' : false);
}
