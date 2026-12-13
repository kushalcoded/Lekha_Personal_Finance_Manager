import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:home_widget/home_widget.dart';

import 'navigation/navigation.dart';
import 'screens/expenses/widgets/add_expense_modal.dart';
import 'widgets/common/ambient_background.dart';
import 'providers/onboarding/onboarding_provider.dart';
import 'providers/auth/auth_provider.dart';
import 'providers/share/share_providers.dart';
import 'providers/sms/sms_providers.dart';
import 'providers/storage/storage_providers.dart';
import 'providers/sync/sync_providers.dart';
import 'screens/settings/providers/settings_providers.dart';
import 'screens/auth/login_screen.dart';
import 'screens/onboarding/first_run_sheet.dart';
import 'screens/onboarding/restoring_screen.dart';
import 'screens/settings/widgets/onboarding_screen.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';
import 'screens/settings/providers/reminder_providers.dart';
import 'services/errors/error_reporter.dart';
import 'services/notifications/reminder_notifications.dart';
import 'services/storage/hive_service.dart';
import 'services/supabase/supabase_service.dart';
import 'utils/formatters/formatters.dart';
import 'utils/url_cleanup/url_cleanup_stub.dart'
    if (dart.library.js_interop) 'utils/url_cleanup/url_cleanup_web.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load environment variables
  await dotenv.load();

  // Initialize Hive for offline-first storage
  await HiveService.initialize();

  // Initialize Supabase (safe if config missing - app still works offline)
  try {
    await SupabaseService.initialize();
  } catch (e) {
    debugPrint('⚠️ Supabase initialization failed: $e');
    debugPrint('App will run in offline-only mode');
  }
  // Web: drop consumed OAuth params from the URL so a reload doesn't re-try a
  // dead ?code= and wreck session restore ("logged out on refresh").
  stripAuthParamsFromUrl();

  // After Supabase, since a report needs its client. Settings flips this off
  // again once they load, if that's what the user chose.
  await ErrorReporter.install();

  runApp(const ProviderScope(child: MyApp()));
}

/// Lets the home-screen widget open the add-expense sheet over the app.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Refetch every money store for [userId] (real account id, or [localUserId]
/// after a logout) so the UI reflects the currently-scoped data.
void _reloadStores(WidgetRef ref, String userId) {
  ref.read(expensesProvider.notifier).fetchExpenses(userId);
  ref.read(receivablesProvider.notifier).fetchReceivables(userId);
  ref.read(payablesProvider.notifier).fetchPayables(userId);
  ref.read(recurringTemplatesProvider.notifier).fetchTemplates(userId);
}

/// Runs once after an explicit sign-in to bring this device and the account's
/// cloud copy together.
Future<void> reconcileSignIn(WidgetRef ref, String userId) async {
  final hive = HiveService();
  final sync = ref.read(syncProvider.notifier);
  // Asked first, and throws if it cannot tell: every choice below that uploads
  // depends on knowing whether there is something up there to lose.
  final remote = await sync.hasRemote();

  await claimDeviceData(ref, userId);

  if (hive.hasDataFor(localUserId)) {
    // Entered while signed out and never tied to an account.
    if (remote) {
      final keepDevice = await _askKeepWhich();
      if (keepDevice == null) {
        await ref.read(authStateProvider.notifier).logout(); // cancelled
        return;
      }
      if (!keepDevice) {
        await sync.runExclusive(() => hive.clearDataFor(localUserId));
      }
    }
    await sync.runExclusive(() async {
      await hive.adoptUserData(localUserId, userId);
      if (hive.hasDataFor(userId)) hive.markLocalMutation();
    });
  }

  Future<void> syncOrThrow() async {
    final result = await sync.syncNow();
    if (result.error != null) throw Exception(result.error);
  }

  if (remote && !hive.hasDataFor(userId)) {
    // Fresh device → pull the account down. The long one, and the one people
    // hit right after installing, so it gets the blocking screen.
    await _showingRestore(syncOrThrow);
  } else {
    // Sync works out the rest: upload if the cloud has nothing, merge record
    // by record if both sides changed, take the cloud's copy if only it did.
    await syncOrThrow();
  }
  await sync.refreshLocalStores(userId);
  await hive.setLocalDataOwner(userId);
}

/// Accounts whose leftover data this device's user said was not theirs.
const _declinedAccountsKey = 'declinedAccounts';

/// Find data on this device that [userId] cannot see because it is filed under
/// another account id, and offer to bring it in.
///
/// Mostly this is one person: the app moved to a new backend, everyone signed
/// up again, and everything they had is filed under an id that no longer
/// exists. It can also be somebody else's, so it asks, and it never deletes a
/// copy that might be the only one.
Future<void> claimDeviceData(WidgetRef ref, String userId) async {
  final hive = HiveService();
  final sync = ref.read(syncProvider.notifier);

  // Signing out parks an account's data under the local id. Hand it back to
  // its owner before deciding anything about it.
  final owner = hive.getLocalDataOwner();
  if (owner.isNotEmpty) {
    await sync.runExclusive(() => hive.adoptUserData(localUserId, owner));
  }

  final prefs = Hive.isBoxOpen(kLocalPrefsBox)
      ? Hive.box(kLocalPrefsBox)
      : null;
  final declined = {...?(prefs?.get(_declinedAccountsKey) as List?)};
  for (final other in hive.otherAccountsWithData(userId)) {
    if (hive.isSafeIn(other, SupabaseService.backend)) {
      // Somebody switching accounts. Theirs is in their own cloud, so there is
      // no reason to leave it lying around on this device.
      await sync.runExclusive(() => hive.clearDataFor(other));
      continue;
    }
    if (declined.contains(other)) continue;
    final mine = await _askIfMine(hive.recordCounts(other));
    if (mine == null) continue; // no screen to ask on yet — next launch
    if (!mine) {
      declined.add(other);
      await prefs?.put(_declinedAccountsKey, declined.toList());
      continue;
    }
    await sync.runExclusive(() async {
      await hive.adoptUserData(other, userId);
      hive.markLocalMutation();
    });
    await sync.refreshLocalStores(userId);
  }
}

/// Whether the data found on this device belongs to whoever just signed in.
/// Null when there was nowhere to ask.
Future<bool?> _askIfMine(({int expenses, int debts}) found) async {
  final context = navigatorKey.currentContext;
  if (context == null) return null;
  final what = [
    if (found.expenses > 0)
      '${found.expenses} ${found.expenses == 1 ? 'expense' : 'expenses'}',
    if (found.debts > 0)
      '${found.debts} ${found.debts == 1 ? 'debt' : 'debts'}',
  ].join(' and ');
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Is this your data?'),
      content: Text(
        'This device already has ${what.isEmpty ? 'some data' : what} from '
        'another sign-in. If you used Lekha here before, it is yours: Lekha '
        'has moved to a new server, so everyone signs up again.\n\n'
        'Bring it into this account? If not, it stays on this device and '
        'nothing is deleted.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Not mine'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Bring it in'),
        ),
      ],
    ),
  );
}

/// Run [work] behind the blocking restore screen.
///
/// The dialog's own context is captured rather than popping the navigator
/// blind: this runs from a microtask at sign-in, when the display-name prompt
/// and the first-run sheet are queued right behind it, and popping "whatever
/// is on top" would eventually close one of those instead.
///
/// If there is no UI yet the work still runs — the restore matters more than
/// the screen describing it.
Future<void> _showingRestore(Future<void> Function() work) async {
  final context = navigatorKey.currentContext;
  if (context == null) return work();

  BuildContext? dialogContext;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogContext = ctx;
        return const RestoringDialog();
      },
    ),
  );
  try {
    await work();
  } finally {
    // In a finally: a restore that throws must not leave a modal with no
    // buttons sitting over the app forever.
    final ctx = dialogContext;
    if (ctx != null && ctx.mounted) Navigator.of(ctx).pop();
  }
}

/// Conflict prompt: true = keep this device, false = keep cloud, null = cancel.
Future<bool?> _askKeepWhich() async {
  final context = navigatorKey.currentContext;
  if (context == null) return true; // no UI available → safest is keep device
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Merge your data'),
      content: const Text(
        'This device has data added while signed out, and your account already '
        'has data in the cloud. They can\'t be merged automatically — which do '
        'you want to keep?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep cloud'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Keep this device'),
        ),
      ],
    ),
  );
}

/// Tell the user their sign-in merge did not go through.
///
/// Deliberately loud and non-dismissible-by-accident: everything else in this
/// app fails quiet and retries, but this one decides which copy of their data
/// wins, and getting it wrong is unrecoverable.
void _showReconcileFailed(Object error) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Could not finish setting up'),
      content: Text(
        'Your data is safe on this device, but it has not been merged with '
        'the cloud yet. Check your connection and sign in again.\n\n$error',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// First sign-in on this account: ask for the handful of things that decide
/// what the dashboard can even show. Anything skipped resurfaces on the
/// dashboard checklist rather than hiding in Settings.
Future<void> _maybeRunFirstRun(String userId) async {
  if (firstRunDone(userId)) return;
  // Already answered, on another device or under an older account. Asking again
  // offers to overwrite the answers.
  final budget = HiveService().getSettings(userId)['currentCycleBudget'];
  if (budget is num && budget > 0) return markFirstRunDone(userId);
  final context = navigatorKey.currentContext;
  if (context == null) return;
  await showFirstRunSheet(context, userId);
}

/// Everything on screen formats amounts itself and none of it watches the
/// currency, so a change has to reach all of it, including tabs kept alive off
/// screen. After the frame, since the account can change during a build.
void _redrawAmounts() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    navigatorKey.currentContext?.visitChildElements(redraw);
  });
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboardingState = ref.watch(onboardingProvider);
    final authState = ref.watch(authStateProvider);

    final currency = settingsProvider.select((s) => s.currency);
    AppFormatters.home = ref.watch(currency);
    ref.listen(currency, (_, _) => _redrawAmounts());

    // Reload the right data whenever auth flips. A *fresh* sign-in runs the
    // local-vs-cloud reconciler (handles conflicts + account switches); a
    // restored session just runs normal last-write-wins sync. Sign-out reloads
    // local data so nothing is lost while signed out.
    ref.listen(authStateProvider, (previous, next) {
      final was = previous?.isAuthenticated ?? false;
      if (next.isAuthenticated && !was) {
        final userId = next.userId;
        if (userId == null || userId.isEmpty) return;
        if (next.needsReconcile) {
          Future.microtask(() async {
            // Guarded, and the flag is only cleared on success. This is the one
            // place a silent failure loses data: the user picks "Keep this
            // device", forcePush throws, and without this they are told nothing
            // while believing their offline data reached the cloud. Leaving
            // needsReconcile set means the next sign-in asks again instead of
            // quietly moving on.
            try {
              await reconcileSignIn(ref, userId);
              ref.read(authStateProvider.notifier).clearReconcileFlag();
            } catch (e) {
              _showReconcileFailed(e);
              return;
            }
            await _maybeAskDisplayName(ref, userId);
            await _maybeRunFirstRun(userId);
          });
        } else {
          Future.microtask(() async {
            _reloadStores(ref, userId);
            // Usually finds nothing. It matters when the sign-in that should
            // have done this failed halfway, or the app was closed on it.
            await claimDeviceData(ref, userId);
            ref.read(syncProvider.notifier).autoSyncOnStartup();
            await _maybeAskDisplayName(ref, userId);
            await _maybeRunFirstRun(userId);
          });
        }
      } else if (!next.isAuthenticated && was) {
        Future.microtask(() => _reloadStores(ref, localUserId));
      }
    });

    return MaterialApp(
      title: 'Lekha',
      navigatorKey: navigatorKey,
      theme: AppTheme.darkTheme,
      themeMode: ThemeMode.dark,
      builder: (context, child) =>
          AmbientBackground(child: child ?? const SizedBox.shrink()),
      home: _SplashGate(child: _buildHome(ref, onboardingState, authState)),
      debugShowCheckedModeBanner: false,
    );
  }

  Widget _buildHome(
    WidgetRef ref,
    OnboardingState onboardingState,
    AuthState authState,
  ) {
    // Show loading while checking onboarding status
    if (onboardingState.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // If onboarding not completed, show onboarding
    if (!onboardingState.isCompleted) {
      return const OnboardingScreen();
    }

    // Sign-in is required. Hold on a loader until the restored-session check
    // finishes so the login screen doesn't flash on every launch.
    if (!authState.isAuthenticated) {
      if (!authState.resolved) {
        return const Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(child: CircularProgressIndicator()),
        );
      }
      return const LoginScreen();
    }

    return const _LocalDataBootstrap(child: AppShell());
  }
}

/// One-time after sign-in: if no display name is stored yet, ask for one —
/// prefilled from the Google profile (or the email prefix).
Future<void> _maybeAskDisplayName(WidgetRef ref, String userId) async {
  final hive = HiveService();
  final existing = (hive.getSettings(userId)['displayName'] as String?) ?? '';
  if (existing.trim().isNotEmpty) return;

  String suggestion = '';
  try {
    final user = SupabaseService.client.auth.currentUser;
    suggestion =
        (user?.userMetadata?['full_name'] ??
                user?.userMetadata?['name'] ??
                user?.email?.split('@').first ??
                '')
            .toString();
  } catch (_) {}

  final context = navigatorKey.currentContext;
  if (context == null) return;
  final ctrl = TextEditingController(text: suggestion);
  final name = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('What should we call you?'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'Your name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (name != null && name.isNotEmpty) {
    // Merge-write directly so a still-loading settings provider can't clobber
    // other settings, then refresh the provider.
    await hive.updateSetting(userId, 'displayName', name);
    await ref.read(settingsProvider.notifier).loadSettings();
  }
}

/// Plays the opening animation once per cold start, then cross-fades to [child].
class _SplashGate extends StatefulWidget {
  final Widget child;

  const _SplashGate({required this.child});

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

/// When the app was last in the foreground. Android — Samsung especially —
/// kills a backgrounded app to reclaim memory, and the next tap on the icon is
/// a cold start that runs the opening animation again. That animation is for
/// genuinely opening the app, not for coming straight back to it.
const _foregroundStampKey = 'lastForegroundAt';

void _stampForeground() {
  try {
    Hive.box(
      kLocalPrefsBox,
    ).put(_foregroundStampKey, DateTime.now().toIso8601String());
  } catch (_) {
    // A preference only — worst case the animation plays one extra time.
  }
}

bool _returnedRecently() {
  try {
    final raw = Hive.box(kLocalPrefsBox).get(_foregroundStampKey)?.toString();
    final at = raw == null ? null : DateTime.tryParse(raw);
    return at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5);
  } catch (_) {
    return false;
  }
}

class _SplashGateState extends State<_SplashGate> {
  late bool _done = _returnedRecently();

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _done
          ? widget.child
          : SplashScreen(
              key: const ValueKey('splash'),
              onDone: () {
                if (mounted) setState(() => _done = true);
              },
            ),
    );
  }
}

class _LocalDataBootstrap extends ConsumerStatefulWidget {
  final Widget child;

  const _LocalDataBootstrap({required this.child});

  @override
  ConsumerState<_LocalDataBootstrap> createState() =>
      _LocalDataBootstrapState();
}

class _LocalDataBootstrapState extends ConsumerState<_LocalDataBootstrap>
    with WidgetsBindingObserver {
  bool _loaded = false;
  bool _smsPermissionAsked = false;
  bool _syncing = false;
  Timer? _smsPoll;
  Timer? _sharePoll;
  Timer? _pushDebounce;
  StreamSubscription<Uri?>? _widgetSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Home-screen widget is Android-only; its channel throws on web.
    if (!kIsWeb) {
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_openFromWidget);
      _widgetSub = HomeWidget.widgetClicked.listen(_openFromWidget);
    }
    // Near-real-time cloud copy: any data mutation schedules a debounced push
    // (~10s after the last edit), so other devices see changes without
    // waiting for this one to be backgrounded.
    HiveService.onDataChanged = _schedulePush;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncSms(force: true);
      _syncShare();
      _startPolling();
      _rescheduleReminder();
    });
  }

  void _schedulePush() {
    _pushDebounce?.cancel();
    _pushDebounce = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      if (ref.read(isAuthenticatedProvider)) {
        ref.read(syncProvider.notifier).syncNow(pushOnly: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Coming back is exactly when the cloud queue is worth a look, so skip
      // the throttle here; the periodic poll keeps to it.
      _syncSms(force: true);
      _syncShare();
      _startPolling();
      _rescheduleReminder();
      // Pick up what another device changed while this one was away. Without
      // it a phone kept showing yesterday's data until something else synced.
      if (ref.read(isAuthenticatedProvider)) {
        ref.read(syncProvider.notifier).syncNow();
      }
    } else {
      // Remember we were here, so a kill-and-relaunch minutes later skips the
      // opening animation and lands on the tab the user left.
      _stampForeground();
      // Last chance to leave an accurate nudge behind: the notification text
      // is a snapshot, and this is the moment the data is freshest.
      _rescheduleReminder();
      _stopPolling();
      // Leaving the foreground: upload this session's edits, if there are any,
      // so another device gets them. A device with no edits uploads nothing —
      // uploading anyway is how a stale phone overwrote the web app's data.
      if (ref.read(isAuthenticatedProvider)) {
        ref.read(syncProvider.notifier).syncNow(pushOnly: true);
      }
    }
  }

  /// Rebuild the daily reminder from what the app knows right now. Cheap, and
  /// the only thing keeping the notification's wording honest — nothing runs in
  /// the background to refresh it.
  Future<void> _rescheduleReminder() async {
    if (!ReminderNotifications.supported) return;
    if (!ref.read(settingsProvider).remindersEnabled) {
      await ReminderNotifications.cancel();
      return;
    }
    final digest = reminderDigest(ref.read(upcomingRemindersProvider));
    if (digest == null) {
      await ReminderNotifications.cancel();
      return;
    }
    await ReminderNotifications.scheduleDaily(
      title: digest.title,
      body: digest.body,
    );
  }

  /// While the app is in the foreground there's no lifecycle event when an SMS
  /// arrives, so poll the queue on a short timer for near-real-time detection.
  /// Idle polls are cheap — Gemini only runs when there's a new unseen debit.
  void _startPolling() {
    _smsPoll?.cancel();
    _smsPoll = Timer.periodic(const Duration(seconds: 5), (_) => _syncSms());
    // A sibling timer rather than a second job on the 5s tick: SmsCaptureService
    // already re-throttles its own network half to 60s internally, so hanging
    // this off that tick would mean writing a second throttle inside a timer
    // that exists to be throttled. A friend's entry arriving within a minute is
    // fine; the ledger screen also refreshes the moment it is opened.
    _sharePoll?.cancel();
    _sharePoll = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _syncShare(),
    );
  }

  void _stopPolling() {
    _smsPoll?.cancel();
    _smsPoll = null;
    _sharePoll?.cancel();
    _sharePoll = null;
  }

  /// Pull anything guests did on their shared pages. Silent on failure, like
  /// every other network path here.
  Future<void> _syncShare() {
    return ref.read(sharedInboxProvider.notifier).refresh();
  }

  /// Payments found while we were away: in this phone's SMS, if that is how
  /// this account detects them, and in the cloud either way.
  Future<void> _syncSms({bool force = false}) async {
    if (_syncing) return;
    final readSms = !kIsWeb && ref.read(settingsProvider).smsAutoDetectEnabled;
    _syncing = true;
    try {
      final sms = ref.read(smsCaptureServiceProvider);
      if (readSms && !_smsPermissionAsked) {
        _smsPermissionAsked = true;
        if (!await sms.hasPermission()) {
          await sms.requestPermission();
        }
        // Hive holds the toggle but the SMS receiver can only read
        // SharedPreferences, so re-assert it — a reinstall or a restored
        // backup leaves the native side at its default.
        await sms.setNotify(ref.read(settingsProvider).smsNotifyEnabled);
      }
      final count = await sms.sync(force: force, readSms: readSms);
      if (count > 0 && mounted) {
        ref.read(pendingTransactionsProvider.notifier).refresh();
      }
    } finally {
      _syncing = false;
    }
  }

  void _openFromWidget(Uri? uri) {
    if (uri == null) return;
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    showAddExpenseModal(ctx, autoStartVoice: uri.host == 'voice');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopPolling();
    _pushDebounce?.cancel();
    HiveService.onDataChanged = null;
    _widgetSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    Future.microtask(() async {
      final userId = ref.read(currentUserIdProvider);
      if (userId == null || userId.isEmpty) return;
      await Future.wait([
        ref.read(expensesProvider.notifier).fetchExpenses(userId),
        ref.read(receivablesProvider.notifier).fetchReceivables(userId),
        ref.read(payablesProvider.notifier).fetchPayables(userId),
        ref.read(recurringTemplatesProvider.notifier).fetchTemplates(userId),
      ]);
      await ref.read(syncProvider.notifier).refreshStatus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
