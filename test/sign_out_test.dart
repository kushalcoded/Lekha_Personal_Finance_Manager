import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

import 'package:personal_expanse_tracker/main.dart';
import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/screens/auth/login_screen.dart';
import 'package:personal_expanse_tracker/screens/settings/settings_screen.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';
import 'package:personal_expanse_tracker/services/supabase/supabase_service.dart';

/// Signs in and out without a server.
class _FakeAuth extends AuthNotifier {
  _FakeAuth({this.fails = false});

  final bool fails;

  /// Called once the app is up: at startup the real client reports that nobody
  /// is signed in, which would undo it.
  void signIn() => state = const AuthState(
    isAuthenticated: true,
    userId: 'u',
    userEmail: 'test@example.com',
    resolved: true,
  );

  @override
  Future<bool> logout() async {
    state = state.copyWith(isLoading: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    state = fails
        ? state.copyWith(isLoading: false, errorMessage: 'no')
        : const AuthState(resolved: true);
    return !fails;
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = await Directory.systemTemp.createTemp('lekha_sign_out');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    // The parts of the app only a phone has.
    for (final name in [
      'home_widget',
      'home_widget/updates',
      'lekha/reminders',
      'lekha/sms',
      'lekha/update',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(
      fileInput:
          'SUPABASE_URL=http://localhost:54321\nSUPABASE_ANON_KEY=test-key',
    );
    await SupabaseService.initialize();
    await HiveService.initialize();
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openSettings(WidgetTester t, _FakeAuth auth) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [authStateProvider.overrideWith((ref) => auth)],
        child: const MyApp(),
      ),
    );
    await settle(t);
    auth.signIn();
    await settle(t);
    // First sign-in asks for a name and a budget; not what this is about.
    navigatorKey.currentState!.popUntil((route) => route.isFirst);
    await settle(t);
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
    );
    await settle(t);
    expect(find.text('test@example.com'), findsOneWidget);
  }

  testWidgets('signing out in Settings lands on the sign-in page', (t) async {
    await openSettings(t, _FakeAuth());

    await t.tap(find.text('Sign out'));
    await t.pump();
    expect(find.text('Signing out…'), findsOneWidget);

    // Twice: the page also has to finish sliding away.
    await settle(t);
    await settle(t);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('a sign-out that fails says so and stays put', (t) async {
    await openSettings(t, _FakeAuth(fails: true));

    await t.tap(find.text('Sign out'));
    await settle(t);
    expect(find.text("Couldn't sign you out. Try again."), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await t.pump(const Duration(seconds: 8));
  });
}
