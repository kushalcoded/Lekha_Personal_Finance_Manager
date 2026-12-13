import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import '../../models/category/category_kinds.dart';
import '../../models/category/expense_category.dart';
import '../../models/expense/expense_hive_model.dart';
import '../../models/expense/expense_model.dart';
import '../../models/history/cycle_history_snapshot.dart';
import '../../models/payable/payable_model.dart';
import '../../models/pending/pending_transaction.dart';
import '../../models/recurring/recurring_expense_template.dart';
import '../../models/receivable/receivable_hive_model.dart';
import '../../models/receivable/receivable_model.dart';
import '../../models/sync/sync_models.dart';
import '../sync/snapshot_merge.dart';

/// Device-local UI state (AI chat history, last open tab). Never synced,
/// never backed up — each device keeps its own.
const kLocalPrefsBox = 'local_prefs';

class HiveService {
  static final HiveService _instance = HiveService._internal();

  late Box<ExpenseHive> _expensesBox;
  late Box<ReceivableHive> _receivablesBox;
  late Box<double> _monthlyBudgetsBox;
  late Box<Map> _recurringTemplatesBox;
  late Box<Map> _payablesBox;
  late Box<Map> _settingsBox;
  late Box<Map> _backupsBox;
  late Box<Map> _syncMetadataBox;
  late Box<Map> _syncStateBox;
  late Box<bool> _onboardingBox;
  late Box<Map> _pendingBox;
  late Box<bool> _smsSeenBox;
  bool _initialized = false;
  static const _syncDeviceIdKey = 'syncDeviceId';
  static const _localUserId = 'local_android_user';

  /// Fired after any user-data mutation (add/edit/delete, settings, budgets,
  /// pending SMS). The app wires this to a debounced cloud push so changes
  /// reach other devices without waiting for an app background.
  static void Function()? onDataChanged;
  bool _restoring = false;

  /// When the last local mutation happened. Sync compares this against its
  /// last-synced marker so a pull can never overwrite edits that haven't been
  /// pushed yet (e.g. an expense added seconds ago, still in the debounce).
  ///
  /// Persisted, not just in memory: it used to reset to null on every launch,
  /// so a cold start always looked "clean" and let a pull overwrite work that
  /// had never been pushed — the app forgot changes made just before it closed.
  DateTime? get lastLocalMutationAt {
    if (_memoryMutationAt != null) return _memoryMutationAt;
    if (!_initialized) return null;
    final raw = _syncStateBox.get(_mutationKey)?['at'];
    return raw is String ? DateTime.tryParse(raw)?.toUtc() : null;
  }

  /// Bumped on every mutation. Sync reads it before snapshotting and clears
  /// the marker only if it is still the same number afterwards — an edit made
  /// while the upload was in flight is not in that upload, and must keep the
  /// device dirty. A counter, not a time: web clocks tick in milliseconds.
  int get mutationSeq {
    if (_memoryMutationSeq != null) return _memoryMutationSeq!;
    if (!_initialized) return 0;
    final raw = _syncStateBox.get(_mutationKey)?['seq'];
    return raw is int ? raw : 0;
  }

  DateTime? _memoryMutationAt;
  int? _memoryMutationSeq;
  static const _mutationKey = '__lastLocalMutationAt';

  /// Called once a push succeeds: everything local is now in the cloud, so a
  /// later pull is safe again. Without this the device would never pull.
  ///
  /// Pass [ifSeq] (read before the snapshot was taken) so a mutation that
  /// landed mid-upload is not wiped along with the ones that made it up.
  Future<void> clearLocalMutationMarker({int? ifSeq}) async {
    if (ifSeq != null && mutationSeq != ifSeq) return;
    _memoryMutationAt = null;
    if (!_initialized) return;
    await _syncStateBox.delete(_mutationKey);
  }

  /// For writes that bypass [_notifyChanged] on purpose — restoring a local
  /// backup or importing a file runs under [_restoring] — but are still the
  /// user's own change and must reach the cloud.
  void markLocalMutation() {
    final wasRestoring = _restoring;
    _restoring = false;
    _notifyChanged();
    _restoring = wasRestoring;
  }

  void _notifyChanged() {
    // A restore IS the newest data — pushing it straight back up is noise.
    if (_restoring) return;
    final now = DateTime.now().toUtc();
    final seq = mutationSeq + 1;
    _memoryMutationAt = now;
    _memoryMutationSeq = seq;
    if (_initialized) {
      // Fire-and-forget: the in-memory value already answers this session, and
      // blocking every write on a disk round-trip isn't worth it.
      _syncStateBox.put(_mutationKey, {
        'at': now.toIso8601String(),
        'seq': seq,
      });
    }
    onDataChanged?.call();
  }

  factory HiveService() {
    return _instance;
  }

  HiveService._internal();

  bool get isInitialized => _initialized;

  static Future<void> initialize() async {
    await Hive.initFlutter();

    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(ExpenseHiveAdapter());
    }
    if (!Hive.isAdapterRegistered(1)) {
      Hive.registerAdapter(ReceivableHiveAdapter());
    }

    _instance._expensesBox = await Hive.openBox<ExpenseHive>('expenses');
    _instance._receivablesBox = await Hive.openBox<ReceivableHive>(
      'receivables',
    );
    _instance._monthlyBudgetsBox = await Hive.openBox<double>(
      'monthly_budgets',
    );
    _instance._recurringTemplatesBox = await Hive.openBox<Map>(
      'recurring_templates',
    );
    _instance._payablesBox = await Hive.openBox<Map>('payables');
    _instance._settingsBox = await Hive.openBox<Map>('app_settings');
    _instance._backupsBox = await Hive.openBox<Map>('local_backups');
    _instance._syncMetadataBox = await Hive.openBox<Map>('sync_metadata');
    _instance._syncStateBox = await Hive.openBox<Map>('sync_state');
    _instance._onboardingBox = await Hive.openBox<bool>('onboarding');
    _instance._pendingBox = await Hive.openBox<Map>('pending_transactions');
    _instance._smsSeenBox = await Hive.openBox<bool>('sms_seen');
    // Device-local UI state (chat history, last tab) — deliberately excluded
    // from cloud snapshots and backups.
    await Hive.openBox(kLocalPrefsBox);
    _instance._initialized = true;
  }

  String _budgetKey(String userId, DateTime month) {
    final normalizedMonth = DateTime(month.year, month.month);
    return '$userId-${normalizedMonth.year}-${normalizedMonth.month}';
  }

  // Expense methods
  List<Expense> getAllExpenses(String userId) {
    if (!_initialized) return [];
    return _expensesBox.values
        .where((e) => _belongsToUser(e.userId, userId))
        .map(_hiveToExpense)
        .map((expense) => _normalizeLocalExpense(expense, userId))
        .toList();
  }

  Future<void> addExpense(Expense expense) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final hiveExpense = _expenseToHive(expense);
    await _expensesBox.put(expense.id, hiveExpense);
    await _markSyncPending(
      entityType: SyncEntityType.expense,
      entityId: expense.id,
      userId: expense.userId,
      updatedAt: expense.updatedAt ?? expense.createdAt,
      isDeleted: false,
    );
  }

  Future<void> updateExpense(String id, Expense expense) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final hiveExpense = _expenseToHive(expense);
    await _expensesBox.put(id, hiveExpense);
    await _markSyncPending(
      entityType: SyncEntityType.expense,
      entityId: id,
      userId: expense.userId,
      updatedAt: expense.updatedAt ?? DateTime.now(),
      isDeleted: false,
    );
  }

  Future<void> deleteExpense(String id) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final existing = _expensesBox.get(id);
    await _expensesBox.delete(id);
    if (existing != null) {
      await _markSyncPending(
        entityType: SyncEntityType.expense,
        entityId: id,
        userId: existing.userId,
        updatedAt: existing.updatedAt ?? existing.createdAt,
        isDeleted: true,
      );
    }
  }

  // Receivable methods
  List<Receivable> getAllReceivables(String userId) {
    if (!_initialized) return [];
    return _receivablesBox.values
        .where((r) => _belongsToUser(r.userId, userId))
        .map(_hiveToReceivable)
        .map((receivable) => _normalizeLocalReceivable(receivable, userId))
        .toList();
  }

  Future<void> addReceivable(Receivable receivable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final hiveReceivable = _receivableToHive(receivable);
    await _receivablesBox.put(receivable.id, hiveReceivable);
    await _markSyncPending(
      entityType: SyncEntityType.receivable,
      entityId: receivable.id,
      userId: receivable.userId,
      updatedAt: receivable.updatedAt ?? receivable.createdAt,
      isDeleted: false,
    );
  }

  Future<void> updateReceivable(String id, Receivable receivable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final hiveReceivable = _receivableToHive(receivable);
    await _receivablesBox.put(id, hiveReceivable);
    await _markSyncPending(
      entityType: SyncEntityType.receivable,
      entityId: id,
      userId: receivable.userId,
      updatedAt: receivable.updatedAt ?? DateTime.now(),
      isDeleted: false,
    );
  }

  Future<void> deleteReceivable(String id) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final existing = _receivablesBox.get(id);
    await _receivablesBox.delete(id);
    if (existing != null) {
      await _markSyncPending(
        entityType: SyncEntityType.receivable,
        entityId: id,
        userId: existing.userId,
        updatedAt: existing.updatedAt ?? existing.createdAt,
        isDeleted: true,
      );
    }
  }

  // Payable methods
  List<Payable> getAllPayables(String userId) {
    if (!_initialized) return [];
    return _payablesBox.values
        .where(
          (entry) => _belongsToUser(entry['userId'] as String? ?? '', userId),
        )
        .map(Payable.fromJson)
        .map((payable) => _normalizeLocalPayable(payable, userId))
        .toList();
  }

  Future<void> addPayable(Payable payable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _payablesBox.put(payable.id, payable.toJson());
    await _markSyncPending(
      entityType: SyncEntityType.payable,
      entityId: payable.id,
      userId: payable.userId,
      updatedAt: payable.updatedAt ?? payable.createdAt,
      isDeleted: false,
    );
  }

  Future<void> updatePayable(String id, Payable payable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _payablesBox.put(id, payable.toJson());
    await _markSyncPending(
      entityType: SyncEntityType.payable,
      entityId: id,
      userId: payable.userId,
      updatedAt: payable.updatedAt ?? DateTime.now(),
      isDeleted: false,
    );
  }

  Future<void> deletePayable(String id) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final existing = _payablesBox.get(id);
    await _payablesBox.delete(id);
    if (existing != null) {
      final existingPayable = Payable.fromJson(existing);
      await _markSyncPending(
        entityType: SyncEntityType.payable,
        entityId: id,
        userId: existingPayable.userId,
        updatedAt: existingPayable.updatedAt ?? existingPayable.createdAt,
        isDeleted: true,
      );
    }
  }

  // Monthly budget methods
  double getMonthlyBudget(String userId, DateTime month) {
    if (!_initialized) return 0.0;
    return _monthlyBudgetsBox.get(_budgetKey(userId, month)) ?? 0.0;
  }

  Future<void> setMonthlyBudget(
    String userId,
    DateTime month,
    double amount,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _monthlyBudgetsBox.put(_budgetKey(userId, month), amount);
    _notifyChanged();
  }

  Future<void> resetMonthlyBudget(String userId, DateTime month) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _monthlyBudgetsBox.delete(_budgetKey(userId, month));
    _notifyChanged();
  }

  // Recurring expense templates
  List<RecurringExpenseTemplate> getRecurringTemplates(String userId) {
    if (!_initialized) return [];

    return _recurringTemplatesBox.values
        .where(
          (template) =>
              _belongsToUser(template['userId'] as String? ?? '', userId),
        )
        .map(RecurringExpenseTemplate.fromJson)
        .map((template) => _normalizeLocalTemplate(template, userId))
        .toList();
  }

  Future<void> addRecurringTemplate(RecurringExpenseTemplate template) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _recurringTemplatesBox.put(template.id, template.toJson());
    await _markSyncPending(
      entityType: SyncEntityType.recurringTemplate,
      entityId: template.id,
      userId: template.userId,
      updatedAt: template.updatedAt ?? template.createdAt,
      isDeleted: false,
    );
  }

  Future<void> updateRecurringTemplate(
    String id,
    RecurringExpenseTemplate template,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _recurringTemplatesBox.put(id, template.toJson());
    await _markSyncPending(
      entityType: SyncEntityType.recurringTemplate,
      entityId: id,
      userId: template.userId,
      updatedAt: template.updatedAt ?? DateTime.now(),
      isDeleted: false,
    );
  }

  Future<void> deleteRecurringTemplate(String id) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final existing = _recurringTemplatesBox.get(id);
    await _recurringTemplatesBox.delete(id);
    if (existing != null) {
      final template = RecurringExpenseTemplate.fromJson(
        Map<dynamic, dynamic>.from(existing),
      );
      await _markSyncPending(
        entityType: SyncEntityType.recurringTemplate,
        entityId: id,
        userId: template.userId,
        updatedAt: template.updatedAt ?? template.createdAt,
        isDeleted: true,
      );
    }
  }

  Future<void> applyExpenseFromSync(Expense expense) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _expensesBox.put(expense.id, _expenseToHive(expense));
    await saveSyncMetadata(
      SyncMetadata(
        entityId: expense.id,
        entityType: SyncEntityType.expense,
        userId: expense.userId,
        updatedAt: expense.updatedAt ?? expense.createdAt,
        syncedAt: DateTime.now(),
        isDeleted: false,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyExpenseDeletionFromSync({
    required String id,
    required String userId,
    required DateTime updatedAt,
  }) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _expensesBox.delete(id);
    await saveSyncMetadata(
      SyncMetadata(
        entityId: id,
        entityType: SyncEntityType.expense,
        userId: userId,
        updatedAt: updatedAt,
        syncedAt: DateTime.now(),
        isDeleted: true,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyReceivableFromSync(Receivable receivable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _receivablesBox.put(receivable.id, _receivableToHive(receivable));
    await saveSyncMetadata(
      SyncMetadata(
        entityId: receivable.id,
        entityType: SyncEntityType.receivable,
        userId: receivable.userId,
        updatedAt: receivable.updatedAt ?? receivable.createdAt,
        syncedAt: DateTime.now(),
        isDeleted: false,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyReceivableDeletionFromSync({
    required String id,
    required String userId,
    required DateTime updatedAt,
  }) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _receivablesBox.delete(id);
    await saveSyncMetadata(
      SyncMetadata(
        entityId: id,
        entityType: SyncEntityType.receivable,
        userId: userId,
        updatedAt: updatedAt,
        syncedAt: DateTime.now(),
        isDeleted: true,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyPayableFromSync(Payable payable) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _payablesBox.put(payable.id, payable.toJson());
    await saveSyncMetadata(
      SyncMetadata(
        entityId: payable.id,
        entityType: SyncEntityType.payable,
        userId: payable.userId,
        updatedAt: payable.updatedAt ?? payable.createdAt,
        syncedAt: DateTime.now(),
        isDeleted: false,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyPayableDeletionFromSync({
    required String id,
    required String userId,
    required DateTime updatedAt,
  }) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _payablesBox.delete(id);
    await saveSyncMetadata(
      SyncMetadata(
        entityId: id,
        entityType: SyncEntityType.payable,
        userId: userId,
        updatedAt: updatedAt,
        syncedAt: DateTime.now(),
        isDeleted: true,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyRecurringTemplateFromSync(
    RecurringExpenseTemplate template,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _recurringTemplatesBox.put(template.id, template.toJson());
    await saveSyncMetadata(
      SyncMetadata(
        entityId: template.id,
        entityType: SyncEntityType.recurringTemplate,
        userId: template.userId,
        updatedAt: template.updatedAt ?? template.createdAt,
        syncedAt: DateTime.now(),
        isDeleted: false,
        deviceId: getDeviceId(),
      ),
    );
  }

  Future<void> applyRecurringTemplateDeletionFromSync({
    required String id,
    required String userId,
    required DateTime updatedAt,
  }) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _recurringTemplatesBox.delete(id);
    await saveSyncMetadata(
      SyncMetadata(
        entityId: id,
        entityType: SyncEntityType.recurringTemplate,
        userId: userId,
        updatedAt: updatedAt,
        syncedAt: DateTime.now(),
        isDeleted: true,
        deviceId: getDeviceId(),
      ),
    );
  }

  // Settings
  Map<String, dynamic> getSettings(String userId) {
    if (!_initialized) return <String, dynamic>{};
    final data = _settingsBox.get(userId);
    if (data == null) return <String, dynamic>{};
    return Map<String, dynamic>.from(data);
  }

  Future<void> saveSettings(String userId, Map<String, dynamic> values) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final before = getSettings(userId);
    await _settingsBox.put(userId, values);
    // Per key, because callers rewrite the whole map: without this a merge
    // could not tell the key that changed from the dozen that were copied.
    await _stampSettings(userId, changedSettingKeys(before, values));
    _notifyChanged();
  }

  String _settingsClockKey(String userId) => '__settingsClock::$userId';

  Map<String, String> _settingsClock(String userId) => {
    for (final e
        in (_syncStateBox.get(_settingsClockKey(userId)) ?? {}).entries)
      '${e.key}': '${e.value}',
  };

  Future<void> _stampSettings(String userId, Iterable<String> keys) async {
    if (keys.isEmpty) return;
    final clock = _settingsClock(userId);
    final now = DateTime.now().toUtc().toIso8601String();
    for (final key in keys) {
      clock[key] = now;
    }
    await _syncStateBox.put(_settingsClockKey(userId), clock);
  }

  /// Every record change this device knows about, keyed `type:id`. Travels in
  /// the snapshot so a merge on any device can tell an edit from a stale copy,
  /// and a deletion from a record that was simply never there.
  Map<String, dynamic> _recordClockSnapshot(String userId) => {
    for (final raw in _syncMetadataBox.values)
      if (_belongsToUser('${raw['userId']}', userId))
        '${raw['entityType']}:${raw['entityId']}': {
          'at': raw['updatedAt'],
          'deleted': raw['isDeleted'] == true,
        },
  };

  /// Keep whichever clock is later for every record and settings key in
  /// [snapshot]. Never removes one: a forgotten deletion brings the record back.
  Future<void> _absorbClocks(
    Map<String, dynamic> snapshot,
    String userId,
  ) async {
    final records = snapshot['recordClock'];
    if (records is Map) {
      for (final e in records.entries) {
        final incoming = ChangeClock.parse(e.value);
        final parts = '${e.key}'.split(':');
        if (incoming == null || parts.length < 2) continue;
        final type = SyncEntityType.values
            .where((t) => t.name == parts.first)
            .firstOrNull;
        if (type == null) continue;
        final id = parts.sublist(1).join(':');
        final existing = _syncMetadataBox.get(_syncKey(userId, type, id));
        final current = existing == null
            ? null
            : DateTime.tryParse('${existing['updatedAt']}');
        if (current != null && !incoming.at.isAfter(current.toUtc())) continue;
        await saveSyncMetadata(
          SyncMetadata(
            entityId: id,
            entityType: type,
            userId: userId,
            updatedAt: incoming.at,
            syncedAt: DateTime.now(),
            isDeleted: incoming.deleted,
            deviceId: getDeviceId(),
          ),
        );
      }
    }
    final settings = snapshot['settingsClock'];
    if (settings is Map) {
      final clock = _settingsClock(userId);
      for (final e in settings.entries) {
        final incoming = DateTime.tryParse('${e.value}');
        final current = DateTime.tryParse(clock['${e.key}'] ?? '');
        if (incoming == null) continue;
        if (current == null || incoming.isAfter(current)) {
          clock['${e.key}'] = incoming.toUtc().toIso8601String();
        }
      }
      await _syncStateBox.put(_settingsClockKey(userId), clock);
    }
  }

  /// Write a merged snapshot into the local stores record by record.
  ///
  /// Deliberately not [restoreFromBackup]: that clears every box first, so an
  /// edit made during a merge would vanish, and a kill mid-restore would leave
  /// an empty store for the next sync to upload. Here only records the merge
  /// actually changed are touched, and the user's own writes keep marking the
  /// device dirty throughout.
  Future<void> applyMergedSnapshot(
    Map<String, dynamic> merged,
    String userId,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');

    Future<void> reconcile(
      String key,
      Map<String, Map<String, dynamic>> current,
      Future<void> Function(String id, Map<String, dynamic> row) put,
      Future<void> Function(String id) delete,
    ) async {
      final incoming = {
        for (final row in (merged[key] as List? ?? const []).whereType<Map>())
          '${row['id']}': Map<String, dynamic>.from(row),
      };
      for (final entry in incoming.entries) {
        final mine = current[entry.key];
        if (mine != null && jsonEncode(mine) == jsonEncode(entry.value)) {
          continue;
        }
        await put(entry.key, entry.value);
      }
      for (final id in current.keys) {
        if (!incoming.containsKey(id)) await delete(id);
      }
    }

    await reconcile(
      'expenses',
      {for (final e in getAllExpenses(userId)) e.id: _expenseToMap(e)},
      (id, row) => _expensesBox.put(id, _expenseToHive(_expenseFromMap(row))),
      _expensesBox.delete,
    );
    await reconcile(
      'receivables',
      {for (final r in getAllReceivables(userId)) r.id: _receivableToMap(r)},
      (id, row) =>
          _receivablesBox.put(id, _receivableToHive(_receivableFromMap(row))),
      _receivablesBox.delete,
    );
    await reconcile(
      'payables',
      {for (final p in getAllPayables(userId)) p.id: p.toJson()},
      (id, row) => _payablesBox.put(id, Payable.fromJson(row).toJson()),
      _payablesBox.delete,
    );
    await reconcile(
      'recurringTemplates',
      {for (final t in getRecurringTemplates(userId)) t.id: t.toJson()},
      (id, row) => _recurringTemplatesBox.put(
        id,
        RecurringExpenseTemplate.fromJson(row).toJson(),
      ),
      _recurringTemplatesBox.delete,
    );

    final settings = merged['settings'];
    if (settings is Map) {
      final next = Map<String, dynamic>.from(settings);
      if (changedSettingKeys(getSettings(userId), next).isNotEmpty) {
        await _settingsBox.put(userId, next);
      }
    }
    final budgets = merged['monthlyBudgets'];
    if (budgets is Map) {
      for (final e in budgets.entries) {
        if (e.value is num) {
          await _monthlyBudgetsBox.put('${e.key}', (e.value as num).toDouble());
        }
      }
    }
    final pending = merged['pendingTransactions'];
    if (pending is List) {
      for (final row in pending.whereType<Map>()) {
        if (!_pendingBox.containsKey(row['id'])) {
          await _pendingBox.put(row['id'], Map<String, dynamic>.from(row));
        }
      }
    }
    final seen = merged['smsSeen'];
    if (seen is Map) {
      for (final e in seen.entries) {
        if (e.value == true) await _smsSeenBox.put('${e.key}', true);
      }
    }
    await _absorbClocks(merged, userId);
  }

  // Custom expense categories (stored inside the per-user settings map).
  List<ExpenseCategory> getCustomCategories(String userId) {
    final settings = getSettings(userId);
    final raw = settings['categories'];
    if (raw is! List) return [];
    return raw.whereType<Map>().map(ExpenseCategory.fromJson).toList();
  }

  Future<void> saveCustomCategories(
    String userId,
    List<ExpenseCategory> categories,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    settings['categories'] = categories.map((c) => c.toJson()).toList();
    await saveSettings(userId, settings);
  }

  /// Payment methods the user can pick from. Empty means "never customised" —
  /// the notifier seeds the defaults. Stored beside categories in the settings
  /// map, so it rides the backup snapshot without touching the sync code.
  List<String> getPaymentMethods(String userId) {
    final raw = getSettings(userId)['paymentMethods'];
    if (raw is! List) return [];
    return raw
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();
  }

  Future<void> savePaymentMethods(String userId, List<String> methods) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    settings['paymentMethods'] = methods;
    await saveSettings(userId, settings);
  }

  /// Per-category spending limits for a cycle, category → amount. Only the
  /// categories the user actually capped are present; the rest are unlimited.
  /// Same settings map as categories and payment methods, so it rides the
  /// backup snapshot for free.
  Map<String, double> getCategoryBudgets(String userId) {
    final raw = getSettings(userId)['categoryBudgets'];
    if (raw is! Map) return {};
    final budgets = <String, double>{};
    raw.forEach((key, value) {
      final amount = (value as num?)?.toDouble() ?? 0;
      if (amount > 0) budgets[key.toString()] = amount;
    });
    return budgets;
  }

  Future<void> saveCategoryBudgets(
    String userId,
    Map<String, double> budgets,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    // Drop the zeroes rather than storing "no limit" as a number.
    settings['categoryBudgets'] = {
      for (final entry in budgets.entries)
        if (entry.value > 0) entry.key: entry.value,
    };
    await saveSettings(userId, settings);
  }

  /// Which payment methods are credit cards, and when their statement closes.
  ///
  /// A separate settings key rather than a richer [getPaymentMethods] list: an
  /// older build reads that list with .toString() and would turn a map into a
  /// payment method literally named "{name: HDFC, ...}", then write the
  /// wreckage back. An unknown key it simply carries through untouched.
  Map<String, Map<String, int?>> getCards(String userId) {
    final raw = getSettings(userId)['cards'];
    if (raw is! Map) return {};
    final cards = <String, Map<String, int?>>{};
    raw.forEach((key, value) {
      if (value is! Map) return;
      cards[key.toString()] = {
        'statementDay': (value['statementDay'] as num?)?.toInt(),
        'dueDay': (value['dueDay'] as num?)?.toInt(),
      };
    });
    return cards;
  }

  Future<void> saveCards(
    String userId,
    Map<String, Map<String, int?>> cards,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    settings['cards'] = {
      for (final entry in cards.entries)
        entry.key: {
          if (entry.value['statementDay'] != null)
            'statementDay': entry.value['statementDay'],
          if (entry.value['dueDay'] != null) 'dueDay': entry.value['dueDay'],
        },
    };
    await saveSettings(userId, settings);
  }

  /// Which expenses Insights draws spread across months, and over how many.
  ///
  /// A settings key rather than a field on the expense, for the same reasons
  /// as [getCards]: no generated adapter to regenerate, and an older build
  /// carries an unknown key through instead of dropping it.
  Map<String, int> getSpreadExpenses(String userId) {
    final raw = getSettings(userId)['spreadExpenses'];
    if (raw is! Map) return {};
    final spread = <String, int>{};
    raw.forEach((key, value) {
      final months = (value as num?)?.toInt() ?? 1;
      if (months > 1) spread[key.toString()] = months;
    });
    return spread;
  }

  Future<void> saveSpreadExpenses(
    String userId,
    Map<String, int> spread,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    settings['spreadExpenses'] = {
      for (final entry in spread.entries)
        if (entry.value > 1) entry.key: entry.value,
    };
    await saveSettings(userId, settings);
  }

  List<CycleHistorySnapshot> getCycleHistory(String userId) {
    final settings = getSettings(userId);
    final raw = settings['cycleHistory'];
    if (raw is! List) return [];
    final snapshots = raw
        .whereType<Map>()
        .map(CycleHistorySnapshot.fromJson)
        .toList();
    snapshots.sort((a, b) => b.cycleStartDate.compareTo(a.cycleStartDate));
    return snapshots;
  }

  Future<void> addCycleHistorySnapshot(
    String userId,
    CycleHistorySnapshot snapshot,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    final existing = getCycleHistory(userId);
    final next = [snapshot, ...existing].take(36).toList();
    settings['cycleHistory'] = next.map((entry) => entry.toJson()).toList();
    await saveSettings(userId, settings);
  }

  CycleHistorySnapshot createCycleHistorySnapshot({
    required String userId,
    required DateTime cycleStartDate,
    required DateTime newCycleStartDate,
    required double cycleBudget,
    required double cycleSalary,
  }) {
    final normalizedStart = _startOfDay(cycleStartDate);
    final normalizedNewStart = _startOfDay(newCycleStartDate);
    final cycleExpenses = getAllExpenses(userId)
      ..sort((a, b) => b.date.compareTo(a.date));
    // Transfers only. A card-bill payment in an archived total is a double
    // count under any reading, so it goes. Investments stay: this snapshot is
    // cash-flow shaped (salaryMinusExpenses), and dropping them now would make
    // every archived cycle incomparable with the ones already stored.
    final kinds = CategoryKinds.from(getCustomCategories(userId));
    final filteredExpenses = cycleExpenses
        .where(
          (expense) =>
              !expense.date.isBefore(normalizedStart) &&
              expense.date.isBefore(normalizedNewStart) &&
              kinds.of(expense.category) != CategoryKind.transfer,
        )
        .toList();

    final totalExpenses = filteredExpenses.fold<double>(
      0.0,
      (sum, expense) => sum + expense.amount,
    );
    final categoryBreakdown = <String, double>{};
    for (final expense in filteredExpenses) {
      categoryBreakdown[expense.category] =
          (categoryBreakdown[expense.category] ?? 0.0) + expense.amount;
    }

    final displayEndDate = normalizedNewStart.subtract(const Duration(days: 1));

    return CycleHistorySnapshot(
      id: 'cycle_${normalizedStart.millisecondsSinceEpoch}',
      userId: userId,
      cycleStartDate: normalizedStart,
      cycleEndDate: _startOfDay(displayEndDate),
      archivedAt: DateTime.now(),
      totalExpenses: totalExpenses,
      cycleBudget: cycleBudget,
      cycleSalary: cycleSalary,
      categoryBreakdown: categoryBreakdown,
      expenses: filteredExpenses
          .map(
            (expense) => CycleHistoryExpenseEntry(
              id: expense.id,
              category: expense.category,
              description: expense.description,
              amount: expense.amount,
              date: expense.date,
            ),
          )
          .toList(),
    );
  }

  String getDeviceId() {
    if (!_initialized) return 'uninitialized-device';
    final existing = _settingsBox.get(_syncDeviceIdKey);
    if (existing != null) {
      final deviceId = existing['value'] as String?;
      if (deviceId != null && deviceId.isNotEmpty) {
        return deviceId;
      }
    }
    final deviceId = 'device_${DateTime.now().microsecondsSinceEpoch}';
    _settingsBox.put(_syncDeviceIdKey, {'value': deviceId});
    return deviceId;
  }

  List<Map<String, dynamic>> getExportHistory(String userId) {
    final settings = getSettings(userId);
    final raw = settings['exportHistory'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> addExportHistoryEntry(
    String userId,
    Map<String, dynamic> entry,
  ) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final settings = getSettings(userId);
    final existing = getExportHistory(userId);
    final next = [entry, ...existing].take(12).toList();
    settings['exportHistory'] = next;
    await saveSettings(userId, settings);
  }

  List<SyncMetadata> getSyncMetadataForUser(String userId) {
    if (!_initialized) return [];
    return _syncMetadataBox.values
        .where((entry) => entry['userId'] == userId)
        .map(SyncMetadata.fromJson)
        .toList();
  }

  Future<void> saveSyncMetadata(SyncMetadata metadata) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final key = _syncKey(
      metadata.userId,
      metadata.entityType,
      metadata.entityId,
    );
    await _syncMetadataBox.put(key, metadata.toJson());
  }

  SyncState getSyncState(String userId) {
    if (!_initialized) return const SyncState();
    final raw = _syncStateBox.get(userId);
    if (raw == null) return const SyncState();
    return SyncState.fromJson(raw);
  }

  Future<void> saveSyncState(String userId, SyncState state) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _syncStateBox.put(userId, state.toJson());
  }

  // Onboarding
  bool isOnboardingCompleted() {
    if (!_initialized) return false;
    return _onboardingBox.get('completed') ?? false;
  }

  Future<void> setOnboardingCompleted(bool completed) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _onboardingBox.put('completed', completed);
  }

  // Pending SMS-detected transactions
  List<PendingTransaction> getPendingTransactions() {
    if (!_initialized) return [];
    return _pendingBox.values.map(PendingTransaction.fromJson).toList()
      ..sort((a, b) => b.dateTime.compareTo(a.dateTime));
  }

  Future<void> savePendingTransaction(PendingTransaction txn) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _pendingBox.put(txn.id, txn.toJson());
    // Deliberately does NOT mark the account dirty. Detections sync through
    // detected_transactions, not the snapshot — and marking dirty here meant
    // that merely *receiving* a detection made the device look like it had
    // unpushed edits, so every later sync pushed instead of pulling and the
    // device silently stopped accepting other devices' expenses.
    // Only real money edits (addExpense and friends) may set that flag.
  }

  /// Drop a detection entirely. Used when the model confirms that a locally
  /// read card wasn't a spend at all — the row should vanish as though it had
  /// never been detected, not linger as something to dismiss by hand. The SMS
  /// stays in the seen-set, so it is never re-detected.
  ///
  /// Like [savePendingTransaction], this must not mark the account dirty.
  Future<void> deletePendingTransaction(String id) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    await _pendingBox.delete(id);
  }

  /// Fold another device's detected-SMS state into this one before a push.
  /// Whole-snapshot last-write-wins would otherwise drop pending items this
  /// device never pulled (phone detects an SMS while you're active on web →
  /// web's next push clobbers it). Union by id; a terminal status (added /
  /// dismissed) beats pending. Returns true if anything changed locally.
  ///
  /// Deliberately does NOT go through _notifyChanged: the caller pushes the
  /// merged snapshot immediately, and merged-in remote data isn't a local
  /// edit.
  Future<bool> mergeRemotePending(Map<String, dynamic> snapshot) async {
    if (!_initialized) return false;
    var changed = false;
    final remotePending = snapshot['pendingTransactions'];
    if (remotePending is List) {
      for (final entry in remotePending.whereType<Map>()) {
        final map = Map<String, dynamic>.from(entry);
        final id = map['id'];
        if (id is! String) continue;
        final local = _pendingBox.get(id);
        if (local == null) {
          await _pendingBox.put(id, map);
          changed = true;
        } else if (local['status'] == PendingStatus.pending.name &&
            map['status'] != PendingStatus.pending.name) {
          // The other device already added or dismissed it.
          await _pendingBox.put(id, map);
          changed = true;
        }
      }
    }
    // Union the seen-hash set so neither device re-parses the other's SMS.
    final remoteSeen = snapshot['smsSeen'];
    if (remoteSeen is Map) {
      for (final key in remoteSeen.keys) {
        final hash = '$key';
        if (!(_smsSeenBox.get(hash) ?? false)) {
          await _smsSeenBox.put(hash, true);
        }
      }
    }
    return changed;
  }

  /// Have we already run this SMS (by hash) through the parse pipeline?
  bool isSmsSeen(String hash) {
    if (!_initialized) return false;
    return _smsSeenBox.get(hash) ?? false;
  }

  Future<void> markSmsSeen(String hash) async {
    if (!_initialized) return;
    await _smsSeenBox.put(hash, true);
  }

  // Backup foundation
  Map<String, dynamic> createLocalBackupSnapshot(String userId) {
    // A restore clears each box before refilling it. Snapshotting during that
    // window captures a half-empty store, and uploading THAT is how a sync
    // race erased data. Callers must wait for the restore to finish.
    if (_restoring) {
      throw StateError(
        'Cannot snapshot while a restore is in progress (data would be '
        'incomplete). Retry the sync once it finishes.',
      );
    }
    final now = DateTime.now();
    final expenses = getAllExpenses(userId).map(_expenseToMap).toList();
    final receivables = getAllReceivables(
      userId,
    ).map(_receivableToMap).toList();
    final payables = getAllPayables(userId).map(_payableToMap).toList();
    final recurring = getRecurringTemplates(
      userId,
    ).map((template) => template.toJson()).toList();
    final settings = getSettings(userId);
    final monthBudget =
        (settings['currentCycleBudget'] as num?)?.toDouble() ??
        getMonthlyBudget(userId, now);
    // Everything else in local storage, so a restore is a true clone.
    final pending = _pendingBox.values
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final smsSeen = <String, bool>{
      for (final key in _smsSeenBox.keys) '$key': _smsSeenBox.get(key) ?? true,
    };
    final monthlyBudgets = <String, double>{
      for (final key in _budgetKeysOf(userId))
        key: _monthlyBudgetsBox.get(key) ?? 0.0,
    };

    return {
      'backupId': 'backup_${now.millisecondsSinceEpoch}',
      'createdAt': now.toIso8601String(),
      'userId': userId,
      'monthlyBudget': monthBudget,
      'monthlyBudgets': monthlyBudgets,
      // NOTE: `settings` already carries cycle history, categories, cycle
      // budget/salary and export history, so previous cycles are included here.
      'settings': settings,
      'expenses': expenses,
      'receivables': receivables,
      'payables': payables,
      'recurringTemplates': recurring,
      'pendingTransactions': pending,
      'smsSeen': smsSeen,
      'onboardingCompleted': isOnboardingCompleted(),
      'recordClock': _recordClockSnapshot(userId),
      'settingsClock': _settingsClock(userId),
    };
  }

  Future<void> saveLocalBackup(Map<String, dynamic> snapshot) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final backupId = snapshot['backupId'] as String;
    await _backupsBox.put(backupId, snapshot);
  }

  List<Map<String, dynamic>> getLocalBackups() {
    if (!_initialized) return [];
    return _backupsBox.values
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList()
      ..sort(
        (a, b) =>
            (b['createdAt'] as String).compareTo(a['createdAt'] as String),
      );
  }

  Map<String, dynamic>? getLocalBackupById(String backupId) {
    if (!_initialized) return null;
    final raw = _backupsBox.get(backupId);
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw);
  }

  Future<void> restoreFromBackup(Map<String, dynamic> snapshot) async {
    if (!_initialized) throw Exception('HiveService not initialized');
    final userId = snapshot['userId'] as String?;
    if (userId == null || userId.isEmpty) {
      throw Exception('Invalid backup payload');
    }

    final currentSafetySnapshot = createLocalBackupSnapshot(userId);
    _restoring = true;
    try {
      await _restoreFromBackupUnsafe(snapshot, userId: userId);
      // Without these a device that pulled a deletion would not remember it,
      // and its next upload would let a third device bring the record back.
      await _absorbClocks(snapshot, userId);
    } catch (e) {
      // Best-effort rollback to reduce corruption risk.
      try {
        await _restoreFromBackupUnsafe(currentSafetySnapshot, userId: userId);
      } catch (_) {}
      rethrow;
    } finally {
      _restoring = false;
    }
  }

  Future<void> _restoreFromBackupUnsafe(
    Map<String, dynamic> snapshot, {
    required String userId,
  }) async {
    final expensesRaw = snapshot['expenses'];
    final receivablesRaw = snapshot['receivables'];
    final recurringRaw = snapshot['recurringTemplates'];
    final payablesRaw = snapshot['payables'];
    if (expensesRaw is! List ||
        receivablesRaw is! List ||
        recurringRaw is! List) {
      throw Exception('Invalid backup payload: missing lists');
    }

    final expenses = expensesRaw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .map(_expenseFromMap)
        .toList();
    final receivables = receivablesRaw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .map(_receivableFromMap)
        .toList();
    final recurringTemplates = recurringRaw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .map((m) => RecurringExpenseTemplate.fromJson(m))
        .toList();
    final payablesList = payablesRaw is List ? payablesRaw : <dynamic>[];
    final payables = payablesList
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .map((m) => Payable.fromJson(m))
        .toList();

    final settingsRaw = snapshot['settings'];
    final settings = settingsRaw is Map
        ? Map<String, dynamic>.from(settingsRaw)
        : <String, dynamic>{};

    final monthlyBudget = snapshot['monthlyBudget'];
    final monthlyBudgetValue = monthlyBudget is num
        ? monthlyBudget.toDouble()
        : 0.0;

    await _clearRecordsOf(userId);
    await _settingsBox.delete(userId);

    for (final expense in expenses) {
      await _expensesBox.put(expense.id, _expenseToHive(expense));
    }
    for (final receivable in receivables) {
      await _receivablesBox.put(receivable.id, _receivableToHive(receivable));
    }
    for (final template in recurringTemplates) {
      await _recurringTemplatesBox.put(template.id, template.toJson());
    }
    for (final payable in payables) {
      await _payablesBox.put(payable.id, payable.toJson());
    }
    if (settings.isNotEmpty) {
      await _settingsBox.put(userId, settings);
    }

    // Full monthly-budget history (new backups); fall back to the single
    // current-month value from older backups.
    final monthlyBudgetsRaw = snapshot['monthlyBudgets'];
    if (monthlyBudgetsRaw is Map) {
      for (final entry in monthlyBudgetsRaw.entries) {
        final value = entry.value;
        if (value is num) {
          await _monthlyBudgetsBox.put(entry.key.toString(), value.toDouble());
        }
      }
    } else if (monthlyBudgetValue > 0) {
      await setMonthlyBudget(userId, DateTime.now(), monthlyBudgetValue);
    }

    // Detected-SMS pending list + the seen-hashes dedup set. Rows are never
    // deleted (only status-changed), so a local row the snapshot has never
    // heard of is a fresh detection this device hasn't pushed yet — keep it
    // rather than losing it to the restore.
    final localOnlyPending = <String, Map<String, dynamic>>{};
    final pendingRaw = snapshot['pendingTransactions'];
    final snapshotIds = pendingRaw is List
        ? pendingRaw.whereType<Map>().map((e) => '${e['id']}').toSet()
        : const <String>{};
    for (final entry in _pendingBox.values) {
      final map = Map<String, dynamic>.from(entry);
      final id = map['id'];
      if (id is String && !snapshotIds.contains(id)) {
        localOnlyPending[id] = map;
      }
    }
    await _pendingBox.clear();
    if (pendingRaw is List) {
      for (final entry in pendingRaw.whereType<Map>()) {
        final map = Map<String, dynamic>.from(entry);
        await _pendingBox.put(map['id'], map);
      }
    }
    for (final entry in localOnlyPending.entries) {
      await _pendingBox.put(entry.key, entry.value);
    }
    // Seen hashes: union instead of replace, for the same reason.
    final smsSeenRaw = snapshot['smsSeen'];
    if (smsSeenRaw is Map) {
      for (final entry in smsSeenRaw.entries) {
        if (entry.value == true) {
          await _smsSeenBox.put(entry.key.toString(), true);
        }
      }
    }

    final onboarding = snapshot['onboardingCompleted'];
    if (onboarding is bool) {
      await setOnboardingCompleted(onboarding);
    }
  }

  DateTime _startOfDay(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }

  Expense _expenseFromMap(Map<String, dynamic> map) {
    return Expense(
      id: map['id'] as String,
      userId: map['userId'] as String? ?? '',
      amount: (map['amount'] as num).toDouble(),
      category: map['category'] as String? ?? 'Other',
      description: map['description'] as String?,
      date: DateTime.parse(map['date'] as String),
      paymentMethod: map['paymentMethod'] as String?,
      recurringTemplateId: map['recurringTemplateId'] as String?,
      recurringDueDate: map['recurringDueDate'] == null
          ? null
          : DateTime.tryParse(map['recurringDueDate'] as String),
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] == null
          ? null
          : DateTime.tryParse(map['updatedAt'] as String),
    );
  }

  Receivable _receivableFromMap(Map<String, dynamic> map) {
    return Receivable(
      id: map['id'] as String,
      userId: map['userId'] as String? ?? '',
      fromPerson: map['fromPerson'] as String? ?? 'Unknown',
      amount: (map['amount'] as num).toDouble(),
      description: map['description'] as String?,
      dueDate: DateTime.parse(map['dueDate'] as String),
      isPaid: map['isPaid'] as bool? ?? false,
      sourceExpenseId: map['sourceExpenseId'] as String?,
      remainingAmount: (map['remainingAmount'] as num?)?.toDouble(),
      settlements:
          (map['settlements'] as List?)
              ?.whereType<Map>()
              .map(ReceivableSettlement.fromJson)
              .toList() ??
          const [],
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: map['updatedAt'] == null
          ? null
          : DateTime.tryParse(map['updatedAt'] as String),
    );
  }

  // Conversion methods
  Expense _hiveToExpense(ExpenseHive hive) {
    return Expense(
      id: hive.id,
      userId: hive.userId,
      amount: hive.amount,
      category: hive.category,
      description: hive.description,
      date: hive.date,
      paymentMethod: hive.paymentMethod,
      recurringTemplateId: hive.recurringTemplateId,
      recurringDueDate: hive.recurringDueDate,
      createdAt: hive.createdAt,
      updatedAt: hive.updatedAt,
    );
  }

  ExpenseHive _expenseToHive(Expense expense) {
    return ExpenseHive(
      id: expense.id,
      userId: expense.userId,
      amount: expense.amount,
      category: expense.category,
      description: expense.description,
      date: expense.date,
      paymentMethod: expense.paymentMethod,
      recurringTemplateId: expense.recurringTemplateId,
      recurringDueDate: expense.recurringDueDate,
      createdAt: expense.createdAt,
      updatedAt: expense.updatedAt,
    );
  }

  Map<String, dynamic> _payableToMap(Payable payable) {
    return payable.toJson();
  }

  String _syncKey(String userId, SyncEntityType entityType, String entityId) {
    return '$userId::${entityType.name}::$entityId';
  }

  Future<void> _markSyncPending({
    required SyncEntityType entityType,
    required String entityId,
    required String userId,
    required DateTime updatedAt,
    required bool isDeleted,
  }) async {
    if (!_initialized) return;
    final metadata = SyncMetadata(
      entityId: entityId,
      entityType: entityType,
      userId: userId,
      // The moment of the change on this device, not the record's own
      // updatedAt: an add leaves that null, and a delete has nothing newer to
      // offer. This is the clock a merge compares, so it must move on every
      // write. [updatedAt] is kept for the call sites' readability only.
      updatedAt: DateTime.now().toUtc(),
      syncedAt: null,
      isDeleted: isDeleted,
      deviceId: getDeviceId(),
    );
    await saveSyncMetadata(metadata);
    _notifyChanged();
  }

  Receivable _hiveToReceivable(ReceivableHive hive) {
    return Receivable(
      id: hive.id,
      userId: hive.userId,
      fromPerson: hive.fromPerson,
      amount: hive.amount,
      description: hive.description,
      dueDate: hive.dueDate,
      isPaid: hive.isPaid,
      sourceExpenseId: hive.sourceExpenseId,
      remainingAmount: hive.remainingAmount,
      settlements: _decodeReceivableSettlements(hive.settlementsJson),
      createdAt: hive.createdAt,
      updatedAt: hive.updatedAt,
    );
  }

  ReceivableHive _receivableToHive(Receivable receivable) {
    return ReceivableHive(
      id: receivable.id,
      userId: receivable.userId,
      fromPerson: receivable.fromPerson,
      amount: receivable.amount,
      description: receivable.description,
      dueDate: receivable.dueDate,
      isPaid: receivable.isPaid,
      sourceExpenseId: receivable.sourceExpenseId,
      remainingAmount: receivable.remainingAmount,
      settlementsJson: _encodeReceivableSettlements(receivable.settlements),
      createdAt: receivable.createdAt,
      updatedAt: receivable.updatedAt,
    );
  }

  Map<String, dynamic> _expenseToMap(Expense expense) {
    return {
      'id': expense.id,
      'userId': expense.userId,
      'amount': expense.amount,
      'category': expense.category,
      'description': expense.description,
      'date': expense.date.toIso8601String(),
      'paymentMethod': expense.paymentMethod,
      'recurringTemplateId': expense.recurringTemplateId,
      'recurringDueDate': expense.recurringDueDate?.toIso8601String(),
      'createdAt': expense.createdAt.toIso8601String(),
      'updatedAt': expense.updatedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> _receivableToMap(Receivable receivable) {
    return {
      'id': receivable.id,
      'userId': receivable.userId,
      'fromPerson': receivable.fromPerson,
      'amount': receivable.amount,
      'description': receivable.description,
      'dueDate': receivable.dueDate.toIso8601String(),
      'isPaid': receivable.isPaid,
      'sourceExpenseId': receivable.sourceExpenseId,
      'remainingAmount': receivable.remainingAmount,
      'settlements': receivable.settlements
          .map((sett) => sett.toJson())
          .toList(),
      'createdAt': receivable.createdAt.toIso8601String(),
      'updatedAt': receivable.updatedAt?.toIso8601String(),
    };
  }

  String? _encodeReceivableSettlements(List<ReceivableSettlement> settlements) {
    if (settlements.isEmpty) return null;
    return jsonEncode(settlements.map((sett) => sett.toJson()).toList());
  }

  List<ReceivableSettlement> _decodeReceivableSettlements(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map(ReceivableSettlement.fromJson).toList();
  }

  /// Move everything kept under account id [from] to account id [to]: records,
  /// the clocks that say when each last changed, settings and budgets.
  ///
  /// The clocks travel as they are. Re-stamping them as "changed just now" made
  /// a stale copy on a second device beat the newer one already in the cloud.
  ///
  /// Settings merge key by key, newer change wins and [from] wins a tie. They
  /// used to be skipped whenever [to] had any settings at all — and seeding the
  /// default categories is enough to create some, so signing back in replaced
  /// the real budget, salary and history with those defaults.
  ///
  /// Nothing here marks the device dirty: whether the result still has to be
  /// uploaded is the caller's to say. A no-op once [from] holds nothing.
  Future<void> adoptUserData(String from, String to) async {
    if (!_initialized || from == to || from.isEmpty || to.isEmpty) return;
    for (final e in getAllExpenses(from)) {
      await _expensesBox.put(e.id, _expenseToHive(e.copyWith(userId: to)));
    }
    for (final r in getAllReceivables(from)) {
      await _receivablesBox.put(
        r.id,
        _receivableToHive(r.copyWith(userId: to)),
      );
    }
    for (final p in getAllPayables(from)) {
      await _payablesBox.put(p.id, p.copyWith(userId: to).toJson());
    }
    for (final t in getRecurringTemplates(from)) {
      await _recurringTemplatesBox.put(t.id, t.copyWith(userId: to).toJson());
    }

    for (final key in _syncMetadataBox.keys.toList()) {
      final raw = _syncMetadataBox.get(key);
      if (raw == null || !_belongsToUser('${raw['userId']}', from)) continue;
      final moved = SyncMetadata.fromJson(raw).copyWith(userId: to);
      final existing = _syncMetadataBox.get(
        _syncKey(to, moved.entityType, moved.entityId),
      );
      final known = DateTime.tryParse('${existing?['updatedAt']}');
      if (known == null || moved.updatedAt.isAfter(known)) {
        await saveSyncMetadata(moved);
      }
      await _syncMetadataBox.delete(key);
    }

    // Monthly budgets are keyed `<userId>-<year>-<month>` — rekey the prefix.
    for (final key in _budgetKeysOf(from)) {
      final target = key.replaceFirst('$from-', '$to-');
      final amount = _monthlyBudgetsBox.get(key);
      if (amount != null && !_monthlyBudgetsBox.containsKey(target)) {
        await _monthlyBudgetsBox.put(target, amount);
      }
      await _monthlyBudgetsBox.delete(key);
    }

    final source = getSettings(from);
    if (source.isEmpty) return;
    final merged = getSettings(to);
    final sourceClock = _settingsClock(from);
    final clock = _settingsClock(to);
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    for (final key in source.keys) {
      final theirs = DateTime.tryParse(sourceClock[key] ?? '') ?? epoch;
      final ours = DateTime.tryParse(clock[key] ?? '') ?? epoch;
      if (merged.containsKey(key) && ours.isAfter(theirs)) continue;
      merged[key] = source[key];
      if (sourceClock[key] case final at?) clock[key] = at;
    }
    final history = merged['cycleHistory'];
    if (history is List) {
      merged['cycleHistory'] = [
        for (final entry in history.whereType<Map>())
          Map<String, dynamic>.from(entry)..['userId'] = to,
      ];
    }
    await _settingsBox.put(to, merged);
    await _syncStateBox.put(_settingsClockKey(to), clock);
    await _settingsBox.delete(from);
    await _syncStateBox.delete(_settingsClockKey(from));
  }

  Iterable<String> _budgetKeysOf(String userId) => _monthlyBudgetsBox.keys
      .whereType<String>()
      .where((key) => key.startsWith('$userId-'))
      .toList();

  /// Account ids other than [userId] that still have money records on this
  /// device — somebody who used it before, or the same person under an account
  /// that no longer exists, as when the app moved to a new backend.
  Set<String> otherAccountsWithData(String userId) {
    if (!_initialized) return {};
    return {
          ..._expensesBox.values.map((e) => e.userId),
          ..._receivablesBox.values.map((r) => r.userId),
          ..._payablesBox.values.map((p) => '${p['userId'] ?? ''}'),
          ..._recurringTemplatesBox.values.map((t) => '${t['userId'] ?? ''}'),
        }
        .where((id) => id.isNotEmpty && id != userId && id != _localUserId)
        .toSet();
  }

  /// How much [userId] has here, for asking them about it.
  ({int expenses, int debts}) recordCounts(String userId) => (
    expenses: getAllExpenses(userId).length,
    debts: getAllReceivables(userId).length + getAllPayables(userId).length,
  );

  String _syncedToKey(String userId) => 'syncedTo:$userId';

  /// Remember that [userId]'s data reached the cloud at [backend], so leaving
  /// this device is not the end of it.
  Future<void> markSyncedTo(String userId, String backend) async {
    if (!_initialized) return;
    final meta = Map<String, dynamic>.from(_settingsBox.get('_meta') ?? {});
    if (meta[_syncedToKey(userId)] == backend) return;
    meta[_syncedToKey(userId)] = backend;
    await _settingsBox.put('_meta', meta);
  }

  /// Whether [userId]'s data can be fetched again from [backend]. False for
  /// anything last synced to a different one: that copy may be all there is.
  bool isSafeIn(String userId, String backend) =>
      _initialized &&
      backend.isNotEmpty &&
      lastLocalMutationAt == null &&
      _settingsBox.get('_meta')?[_syncedToKey(userId)] == backend;

  /// Save a starting value without claiming anyone chose it: no clock and no
  /// dirty mark, so it loses to a real choice arriving from anywhere else.
  Future<void> seedSetting(String userId, String key, dynamic value) async {
    if (!_initialized) return;
    final map = getSettings(userId);
    if (map.containsKey(key)) return;
    map[key] = value;
    await _settingsBox.put(userId, map);
  }

  /// Merge one settings key without clobbering the rest (safe to call while
  /// the settings provider is still loading).
  Future<void> updateSetting(String userId, String key, dynamic value) async {
    if (!_initialized) return;
    final map = Map<String, dynamic>.from(_settingsBox.get(userId) ?? {});
    map[key] = value;
    await _settingsBox.put(userId, map);
    await _stampSettings(userId, [key]);
    // It used to reach the cloud only because every sync uploaded blindly.
    _notifyChanged();
  }

  static const _localDataOwnerKey = 'local_data_owner';

  /// The account id the current locally-keyed data belongs to, or '' when it
  /// was created purely offline and never tied to any account. Used at sign-in
  /// to avoid folding one account's data into a different account.
  String getLocalDataOwner() {
    if (!_initialized) return '';
    return (_settingsBox.get('_meta')?[_localDataOwnerKey] as String?) ?? '';
  }

  Future<void> setLocalDataOwner(String userId) async {
    if (!_initialized) return;
    final meta = Map<String, dynamic>.from(_settingsBox.get('_meta') ?? {});
    meta[_localDataOwnerKey] = userId;
    await _settingsBox.put('_meta', meta);
  }

  /// Does this user have any money data locally? (expenses/receivables/
  /// payables/recurring). Used to detect first-sign-in / account-switch cases.
  bool hasDataFor(String userId) {
    if (!_initialized) return false;
    return getAllExpenses(userId).isNotEmpty ||
        getAllReceivables(userId).isNotEmpty ||
        getAllPayables(userId).isNotEmpty ||
        getRecurringTemplates(userId).isNotEmpty;
  }

  /// Remove [userId]'s records, budgets and settings from this device, and
  /// nobody else's. Only for data known to be safe elsewhere; see [isSafeIn].
  Future<void> clearDataFor(String userId) async {
    if (!_initialized) return;
    await _clearRecordsOf(userId);
    await _settingsBox.delete(userId);
    await _syncStateBox.delete(_settingsClockKey(userId));
  }

  /// Scoped to one account on purpose. Emptying the boxes outright also took
  /// whatever another account had left on this device, which after a move to a
  /// new backend could be the only copy in existence.
  Future<void> _clearRecordsOf(String userId) async {
    await _expensesBox.deleteAll(getAllExpenses(userId).map((e) => e.id));
    await _receivablesBox.deleteAll(getAllReceivables(userId).map((r) => r.id));
    await _payablesBox.deleteAll(getAllPayables(userId).map((p) => p.id));
    await _recurringTemplatesBox.deleteAll(
      getRecurringTemplates(userId).map((t) => t.id),
    );
    await _monthlyBudgetsBox.deleteAll(_budgetKeysOf(userId));
  }

  bool _belongsToUser(String recordUserId, String userId) {
    return recordUserId == userId ||
        (userId == _localUserId && recordUserId.isEmpty);
  }

  Expense _normalizeLocalExpense(Expense expense, String userId) {
    if (userId == _localUserId && expense.userId.isEmpty) {
      return expense.copyWith(userId: userId);
    }
    return expense;
  }

  Receivable _normalizeLocalReceivable(Receivable receivable, String userId) {
    if (userId == _localUserId && receivable.userId.isEmpty) {
      return receivable.copyWith(userId: userId);
    }
    return receivable;
  }

  Payable _normalizeLocalPayable(Payable payable, String userId) {
    if (userId == _localUserId && payable.userId.isEmpty) {
      return payable.copyWith(userId: userId);
    }
    return payable;
  }

  RecurringExpenseTemplate _normalizeLocalTemplate(
    RecurringExpenseTemplate template,
    String userId,
  ) {
    if (userId == _localUserId && template.userId.isEmpty) {
      return template.copyWith(userId: userId);
    }
    return template;
  }
}
