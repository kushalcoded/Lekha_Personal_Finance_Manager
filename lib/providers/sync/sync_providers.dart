import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/sync/sync_models.dart';
import '../../screens/settings/providers/settings_providers.dart';
import '../../services/connectivity/connectivity_service.dart';
import '../../services/storage/hive_service.dart';
import '../../services/sync/supabase_sync_service.dart';
import '../auth/auth_provider.dart';
import '../spread/spread_providers.dart';
import '../budget/category_budget_providers.dart';
import '../categories/category_providers.dart';
import '../sms/sms_providers.dart';
import '../payment/payment_method_providers.dart';
import '../people/people_providers.dart';
import '../storage/storage_providers.dart';

class SyncNotifier extends StateNotifier<SyncState> {
  final Ref _ref;
  final HiveService _hiveService;
  final SupabaseSyncService _syncService;
  final ConnectivityService _connectivityService;

  SyncNotifier(this._ref, this._hiveService)
    : _syncService = SupabaseSyncService(hiveService: _hiveService),
      _connectivityService = ConnectivityService(),
      super(const SyncState());

  /// Get current authenticated user ID
  String? _getUserId() {
    return _ref.read(currentUserIdProvider);
  }

  /// The sync currently running, if any — repeated taps coalesce onto it
  /// rather than starting another.
  Future<SyncResult>? _inFlight;

  /// Serialises EVERY sync operation, force-push and force-pull included.
  /// Two at once is how data got lost: one clears the boxes to restore a pull
  /// while the other snapshots them mid-clear and uploads that empty result.
  /// The reconciler's force actions run at sign-in — exactly when the startup
  /// sync or a debounced push is most likely already in flight — so guarding
  /// syncNow alone left the hole open.
  Future<void> _lock = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() body) {
    final result = _lock.then((_) => body());
    // Keep the chain alive even when one operation fails.
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Perform full sync now. [pushOnly] forces an upload (used when the local
  /// side is the fresh editor, e.g. app going to background) so a concurrent
  /// cloud change doesn't overwrite what the user just did.
  Future<SyncResult> syncNow({bool pushOnly = false}) {
    final running = _inFlight;
    if (running != null) {
      // A push-only sync never pulls, so a full one asked for meanwhile (the
      // app coming back to the front) must still run after it — joining would
      // quietly skip the pull that brings another device's changes in.
      if (_inFlightPushOnly && !pushOnly) {
        return running.then((_) => syncNow());
      }
      return running;
    }
    _inFlightPushOnly = pushOnly;
    final future = _serialize(() => _syncNow(pushOnly: pushOnly));
    _inFlight = future;
    return future.whenComplete(() => _inFlight = null);
  }

  bool _inFlightPushOnly = false;

  Future<SyncResult> _syncNow({bool pushOnly = false}) async {
    // The flag every spinner in the app watches. It used to be written only to
    // Hive by the service and re-read here *after* the sync finished, so it was
    // false for the entire duration and all four spinners were unreachable —
    // tapping Sync changed nothing on screen until it completed.
    state = state.copyWith(isSyncing: true, status: 'Syncing…', error: null);
    try {
      return await _runSync(pushOnly: pushOnly);
    } finally {
      // In a finally so no exit path — success, failure, timeout, or a throw
      // from somewhere unforeseen — can leave the app looking stuck.
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<SyncResult> _runSync({bool pushOnly = false}) async {
    final userId = _getUserId();
    if (userId == null || userId.isEmpty) {
      state = state.copyWith(
        isSyncing: false,
        status: 'Not authenticated',
        error: 'Please log in to sync data',
      );
      return SyncResult(
        uploadCount: 0,
        downloadCount: 0,
        completedAt: DateTime.now(),
        status: 'Not authenticated',
        error: 'User not authenticated',
      );
    }

    final authState = _ref.read(authStateProvider);
    if (!authState.isAuthenticated) {
      state = _hiveService
          .getSyncState(userId)
          .copyWith(isSyncing: false, status: 'Local only', error: null);
      return SyncResult(
        uploadCount: 0,
        downloadCount: 0,
        completedAt: DateTime.now(),
        status: 'Local only',
      );
    }

    // Check connectivity
    state = state.copyWith(status: 'Checking connection…');
    final isOnline = await _connectivityService.isOnline();
    if (!isOnline) {
      state = state.copyWith(
        isSyncing: false,
        status: 'Offline',
        error: 'No internet connection',
      );
      return SyncResult(
        uploadCount: 0,
        downloadCount: 0,
        completedAt: DateTime.now(),
        status: 'Offline',
        error: 'No internet connection',
      );
    }

    try {
      state = state.copyWith(status: pushOnly ? 'Uploading…' : 'Syncing…');
      final result = await _syncService.syncUser(userId, pushOnly: pushOnly);
      // Hive's copy has isSyncing false already; the finally in _syncNow is
      // what guarantees it either way.
      state = _hiveService.getSyncState(userId);
      if (result.downloadCount > 0) await refreshLocalStores(userId);
      return result;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        status: 'Sync failed',
        error: e.toString(),
      );
      return SyncResult(
        uploadCount: 0,
        downloadCount: 0,
        completedAt: DateTime.now(),
        status: 'Sync failed',
        error: e.toString(),
      );
    }
  }

  /// Does the signed-in account already have a cloud snapshot? Used by the
  /// sign-in reconciler to detect the local-vs-cloud conflict.
  ///
  /// Throws when it cannot tell. Answering "no" for a dropped connection sent
  /// the reconciler down the "nothing there yet, upload mine" path, on top of
  /// whatever the cloud actually held.
  Future<bool> hasRemote() async {
    final userId = _getUserId();
    if (userId == null || userId.isEmpty) return false;
    if (!await _connectivityService.isOnline()) {
      throw Exception('No internet connection');
    }
    return _syncService.remoteExists(userId);
  }

  /// Run [body] with no sync in progress and none able to start until it is
  /// done. For moving records between accounts: a pull landing halfway through
  /// would clear what had just been moved.
  Future<T> runExclusive<T>(Future<T> Function() body) => _serialize(body);

  /// Reconciler action: overwrite the cloud with this device's data.
  Future<void> forcePush() => _serialize(() async {
    final userId = _getUserId();
    if (userId == null || userId.isEmpty) return;
    state = state.copyWith(isSyncing: true, status: 'Uploading…', error: null);
    try {
      await _syncService.pushSnapshot(userId);
      state = _hiveService.getSyncState(userId);
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  });

  /// Reconciler action: overwrite this device with the cloud snapshot.
  Future<void> forcePull() => _serialize(() async {
    final userId = _getUserId();
    if (userId == null || userId.isEmpty) return;
    state = state.copyWith(isSyncing: true, status: 'Restoring…', error: null);
    try {
      await _syncService.pullSnapshot(userId);
      state = _hiveService.getSyncState(userId);
      await refreshLocalStores(userId);
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  });

  /// Refresh current sync status
  Future<void> refreshStatus() async {
    final userId = _getUserId();
    if (userId != null && userId.isNotEmpty) {
      // Never trust a persisted `true`: a process killed mid-sync leaves one
      // behind, and Settings then shows a spinner *instead of* the Sync pill
      // forever, with no way left to retry.
      state = _hiveService.getSyncState(userId).copyWith(isSyncing: false);
    }
  }

  /// Auto-sync on app startup
  Future<void> autoSyncOnStartup() async {
    final userId = _getUserId();
    if (userId == null || userId.isEmpty) {
      return;
    }
    if (!_ref.read(authStateProvider).isAuthenticated) {
      await refreshStatus();
      return;
    }

    // Don't block the UI; run in background
    Future.microtask(() => syncNow());
  }

  /// Re-read everything after stored data was replaced underneath the app: a
  /// sync download, a restored backup, or records moved between accounts.
  /// Skipping it is not just a stale screen — the next settings change writes
  /// the old values still in memory back over the new ones.
  Future<void> refreshLocalStores(String userId) async {
    await Future.wait([
      _ref.read(expensesProvider.notifier).fetchExpenses(userId),
      _ref.read(receivablesProvider.notifier).fetchReceivables(userId),
      _ref.read(payablesProvider.notifier).fetchPayables(userId),
      _ref.read(recurringTemplatesProvider.notifier).fetchTemplates(userId),
      _ref.read(settingsProvider.notifier).loadSettings(),
    ]);
    _ref.read(pendingTransactionsProvider.notifier).refresh();
    // A restore replaces the settings map wholesale, and these read straight
    // out of it. Without this the screen keeps showing the pre-pull payment
    // methods and default for the rest of the session — the change only
    // surfaced on the next launch, which is what made it look like a save bug.
    _ref.invalidate(categoriesProvider);
    _ref.invalidate(paymentMethodsProvider);
    _ref.invalidate(defaultPaymentMethodProvider);
    _ref.invalidate(peoplePrefsProvider);
    _ref.invalidate(categoryBudgetsProvider);
    // Spread payments ride the same settings map.
    _ref.invalidate(spreadExpensesProvider);
  }
}

final syncProvider = StateNotifierProvider<SyncNotifier, SyncState>((ref) {
  final hiveService = ref.watch(hiveServiceProvider);
  return SyncNotifier(ref, hiveService);
});
