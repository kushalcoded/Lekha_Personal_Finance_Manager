import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../supabase/supabase_service.dart';

/// Authentication service for handling user authentication
/// Wraps Supabase Authentication
class AuthService {
  static final AuthService _instance = AuthService._internal();

  factory AuthService() {
    return _instance;
  }

  AuthService._internal();

  late final SupabaseClient _supabase = SupabaseService.client;

  /// Emits on every Supabase auth change (initial restore, sign in, sign out,
  /// token refresh) — the single source of truth the notifier mirrors.
  Stream<AuthState> get onAuthChange => _supabase.auth.onAuthStateChange;

  /// OAuth deep-link this app is registered for (see AndroidManifest). It also
  /// has to be on Supabase's list of redirect URLs, or Google sign-in goes to
  /// the website instead of back to the app.
  static const _oauthRedirect = 'app.lekhamoney://login-callback';

  /// Google sign-in via Supabase's OAuth browser flow. Returns once the
  /// browser is launched; the session arrives through [onAuthChange] when the
  /// redirect returns to the app. On web the redirect target is the page
  /// itself (same-tab), on Android the deep link above.
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      // Redirect back to this page (origin + path, no query/fragment).
      await _supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: Uri.base.origin + Uri.base.path,
      );
      return;
    }
    await _supabase.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: _oauthRedirect,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

  /// Emails a one-time code to [email]. A new address gets an account with it.
  ///
  /// A code and not a link: from an iPhone's home screen, a link in an email
  /// opens Safari, which is signed in separately.
  Future<void> sendCode(String email) =>
      _supabase.auth.signInWithOtp(email: email);

  /// Signs in with the code from that email. The session arrives through
  /// [onAuthChange].
  Future<void> verifyCode(String email, String code) =>
      _supabase.auth.verifyOTP(email: email, token: code, type: OtpType.email);

  /// Logout current user
  Future<void> logout() async {
    try {
      await _supabase.auth.signOut();
    } catch (e) {
      rethrow;
    }
  }

  /// Get current user ID
  String? getCurrentUserId() {
    return _supabase.auth.currentUser?.id;
  }

  /// Get current user email
  String? getCurrentUserEmail() {
    return _supabase.auth.currentUser?.email;
  }

  /// Check if user is authenticated
  bool isAuthenticated() {
    return _supabase.auth.currentUser != null;
  }

  /// Restore session from stored token
  Future<bool> restoreSession() async {
    try {
      // Supabase automatically restores session from storage
      // If there's a valid session, it will be available
      return isAuthenticated();
    } catch (e) {
      return false;
    }
  }
}
