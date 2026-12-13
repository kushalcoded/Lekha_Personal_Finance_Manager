import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../services/auth/auth_service.dart';
import '../../services/storage/hive_service.dart';
import '../../services/sync/supabase_sync_service.dart';
import '../../utils/url_cleanup/url_cleanup_stub.dart'
    if (dart.library.js_interop) '../../utils/url_cleanup/url_cleanup_web.dart';

const localUserId = 'local_android_user';
const localUserEmail = 'Local Android User';

/// State class for authentication
class AuthState {
  final bool isLoading;
  final bool isAuthenticated;
  final String? userId;
  final String? userEmail;
  final String? errorMessage;

  /// True right after an explicit sign-in (not a restored session), signalling
  /// the app to run the local-vs-cloud reconciliation once.
  final bool needsReconcile;

  /// True once the startup session-restore check has answered (either way).
  /// Until then the app shows a loader instead of flashing the login screen.
  final bool resolved;

  const AuthState({
    this.isLoading = false,
    this.isAuthenticated = false,
    this.userId,
    this.userEmail,
    this.errorMessage,
    this.needsReconcile = false,
    this.resolved = false,
  });

  AuthState copyWith({
    bool? isLoading,
    bool? isAuthenticated,
    String? userId,
    String? userEmail,
    String? errorMessage,
    bool? needsReconcile,
    bool? resolved,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      userId: userId ?? this.userId,
      userEmail: userEmail ?? this.userEmail,
      errorMessage: errorMessage,
      needsReconcile: needsReconcile ?? this.needsReconcile,
      resolved: resolved ?? this.resolved,
    );
  }
}

/// Riverpod provider for authentication state
final authStateProvider = StateNotifierProvider<AuthNotifier, AuthState>(
  (ref) => AuthNotifier(),
);

class AuthNotifier extends StateNotifier<AuthState> {
  final AuthService _authService = AuthService();
  StreamSubscription<sb.AuthState>? _sub;
  Timer? _resolveFallback;

  AuthNotifier() : super(const AuthState()) {
    // Supabase's stream is the source of truth: it emits the restored session
    // on startup and every subsequent sign-in/out (incl. Google OAuth, whose
    // session only arrives after the redirect deep-link).
    try {
      _sub = _authService.onAuthChange.listen(
        _onAuthChange,
        onError: _onAuthError,
      );
      // Belt & braces: if no initial event lands (shouldn't happen), don't
      // leave the app stuck on the boot loader. A Timer rather than
      // Future.delayed because this one has to be cancellable — an
      // uncancelled Future outlives the widget tree in tests and fails them.
      _resolveFallback = Timer(const Duration(seconds: 4), () {
        if (mounted && !state.resolved) {
          state = state.copyWith(resolved: true);
        }
      });
    } catch (_) {
      // Supabase unavailable (offline/unconfigured) — resolve as signed out
      // so the login screen renders instead of an infinite loader.
      state = const AuthState(resolved: true);
    }
  }

  void _onAuthChange(sb.AuthState data) {
    final session = data.session;
    if (data.event == sb.AuthChangeEvent.signedOut || session == null) {
      state = const AuthState(resolved: true);
      return;
    }
    // Web: the OAuth ?code= in the URL is consumed now — scrub it so a later
    // reload doesn't re-try the dead code and lose the session.
    stripAuthParamsFromUrl();
    // Only an explicit sign-in needs the one-time local-vs-cloud reconcile; a
    // restored session (app relaunch) just runs normal last-write-wins sync.
    final fresh = data.event == sb.AuthChangeEvent.signedIn;
    state = AuthState(
      isAuthenticated: true,
      userId: session.user.id,
      userEmail: session.user.email,
      needsReconcile: fresh,
      resolved: true,
    );
  }

  /// A Google sign-in that comes back to the app but fails to become a session
  /// reports here, not on [_onAuthChange] — the redirect handler exchanges the
  /// code off-screen and puts any failure on the stream's error channel. With
  /// no handler it was swallowed, so a broken sign-in looked identical to one
  /// the user never finished: back on the login screen, nothing said.
  void _onAuthError(Object error) {
    if (!mounted) return;
    state = state.copyWith(
      isLoading: false,
      resolved: true,
      errorMessage: error is sb.AuthException
          ? 'Sign-in failed: ${error.message}'
          : 'Sign-in failed: $error',
    );
  }

  void clearReconcileFlag() {
    if (state.needsReconcile) {
      state = state.copyWith(needsReconcile: false);
    }
  }

  /// Emails a sign-in code. False when it could not be sent, with the reason in
  /// [AuthState.errorMessage].
  Future<bool> sendCode(String email) async {
    state = state.copyWith(isLoading: true);
    try {
      await _authService.sendCode(email);
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: signInProblem(e));
      return false;
    }
  }

  /// Signs in with an emailed code. On success it stays loading until
  /// [_onAuthChange] brings the session, so the form never flashes back.
  Future<bool> verifyCode(String email, String code) async {
    state = state.copyWith(isLoading: true);
    try {
      await _authService.verifyCode(email, code);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: signInProblem(e));
      return false;
    }
  }

  void clearError() {
    if (state.errorMessage != null) state = state.copyWith();
  }

  /// Google sign-in via Supabase OAuth. The session lands through
  /// [_onAuthChange] once the browser redirect returns to the app.
  Future<bool> loginWithGoogle() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _authService.signInWithGoogle();
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  /// Logout current user and keep everything usable offline. First push the
  /// latest snapshot up (so this account's data is safe in its own cloud before
  /// any account switch), then re-key the data back to the local id so it stays
  /// visible in local mode, tagging which account it belongs to.
  ///
  /// False when the account is still signed in afterwards.
  Future<bool> logout() async {
    final userId = state.userId;
    state = state.copyWith(isLoading: true);
    try {
      if (userId != null && userId.isNotEmpty) {
        try {
          await SupabaseSyncService().syncUser(userId, pushOnly: true);
        } catch (_) {
          // Offline logout: local data is still preserved below.
        }
        final hive = HiveService();
        await hive.adoptUserData(userId, localUserId);
        await hive.setLocalDataOwner(userId);
      }
      await _authService.logout();
      state = const AuthState(resolved: true);
      return true;
    } catch (e) {
      // Signing out happens on this device first and only then tells the
      // server, so a failure with nobody signed in is one nobody needs to see.
      if (!state.isAuthenticated) {
        state = const AuthState(resolved: true);
        return true;
      }
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
      return false;
    }
  }

  @override
  void dispose() {
    _resolveFallback?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}

/// What to tell somebody whose emailed code did not go through.
String signInProblem(Object error) {
  if (error is! sb.AuthException) return 'Something went wrong. Try again.';
  // No status at all means the server was never reached.
  if (error is sb.AuthRetryableFetchException && error.statusCode == null) {
    return "Can't reach Lekha. Check your internet and try again.";
  }
  return switch (error.code) {
    'otp_expired' =>
      'That code is wrong or too old. Check it, or ask for a new one.',
    'over_email_send_rate_limit' || 'over_request_rate_limit' =>
      'Too many tries just now. Wait a minute and try again.',
    'email_address_invalid' ||
    'validation_failed' => "That email address doesn't work. Check it.",
    'email_address_not_authorized' ||
    'email_provider_disabled' ||
    'otp_disabled' ||
    'signup_disabled' => "Email sign-in isn't working yet. Use Google for now.",
    _ => 'Something went wrong. Try again in a few minutes.',
  };
}

/// Derived provider to check if user is authenticated
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).isAuthenticated;
});

/// Derived provider to get current user ID
final currentUserIdProvider = Provider<String?>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState.isAuthenticated &&
      authState.userId != null &&
      authState.userId!.isNotEmpty) {
    return authState.userId;
  }
  return localUserId;
});

/// Derived provider to get current user email
final currentUserEmailProvider = Provider<String?>((ref) {
  final authState = ref.watch(authStateProvider);
  if (authState.isAuthenticated &&
      authState.userEmail != null &&
      authState.userEmail!.isNotEmpty) {
    return authState.userEmail;
  }
  return localUserEmail;
});
