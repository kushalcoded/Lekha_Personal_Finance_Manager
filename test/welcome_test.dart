import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:personal_expanse_tracker/providers/auth/auth_provider.dart';
import 'package:personal_expanse_tracker/screens/auth/login_screen.dart';
import 'package:personal_expanse_tracker/services/storage/hive_service.dart';
import 'package:personal_expanse_tracker/theme/app_theme.dart';

/// Sends and checks codes without a server. The right one is 123456.
class _FakeAuth extends AuthNotifier {
  final sentTo = <String>[];
  final tried = <String>[];

  @override
  Future<bool> sendCode(String email) async {
    sentTo.add(email);
    state = state.copyWith(isLoading: false);
    return true;
  }

  @override
  Future<bool> verifyCode(String email, String code) async {
    tried.add('$email $code');
    if (code == '123456') return true;
    state = state.copyWith(
      errorMessage: signInProblem(
        sb.AuthApiException(
          'Token has expired or is invalid',
          statusCode: '403',
          code: 'otp_expired',
        ),
      ),
    );
    return false;
  }
}

void main() {
  Box prefs() => Hive.box(kLocalPrefsBox);

  setUpAll(() async {
    // In memory: a write to disk never finishes on a widget test's clock.
    await Hive.openBox(kLocalPrefsBox, bytes: Uint8List(0));
  });

  Future<_FakeAuth> open(WidgetTester t, {bool email = true}) async {
    dotenv.testLoad(fileInput: 'EMAIL_SIGN_IN=$email');
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final auth = _FakeAuth();
    await t.pumpWidget(
      ProviderScope(
        overrides: [authStateProvider.overrideWith((ref) => auth)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const LoginScreen(),
        ),
      ),
    );
    await t.pump();
    return auth;
  }

  /// Ends the resend countdown, so no timer outlives the test.
  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await prefs().delete('signInCode');
  }

  testWidgets('email in, code in', (t) async {
    final auth = await open(t);

    // Nothing to press until it could be an address.
    await t.enterText(find.byType(TextField), 'asha@example');
    await t.pump();
    await t.tap(find.text('Email me a code'));
    await t.pump();
    expect(auth.sentTo, isEmpty);

    await t.enterText(find.byType(TextField), ' asha@example.com ');
    await t.pump();
    await t.tap(find.text('Email me a code'));
    await t.pump();
    expect(auth.sentTo, ['asha@example.com']);
    expect(find.text('Check your email.'), findsOneWidget);

    // Pasted with a space in it; sent the moment all six digits are there.
    await t.enterText(find.byType(TextField), '123 456');
    await t.pump();
    expect(auth.tried, ['asha@example.com 123456']);
    await close(t);
  });

  testWidgets('a wrong code says so and can be typed again', (t) async {
    final auth = await open(t);
    await t.enterText(find.byType(TextField), 'asha@example.com');
    await t.pump();
    await t.tap(find.text('Email me a code'));
    await t.pump();

    await t.enterText(find.byType(TextField), '000000');
    await t.pump();
    await t.pump();
    expect(find.textContaining('wrong or too old'), findsOneWidget);
    final field = t.widget<TextField>(find.byType(TextField)).controller!;
    expect(
      field.selection,
      const TextSelection(baseOffset: 0, extentOffset: 6),
    );

    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    expect(auth.tried.last, endsWith('123456'));

    // Going back drops the message with it.
    await t.tap(find.text('Use another email'));
    await t.pump();
    expect(find.textContaining('wrong or too old'), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    await close(t);
  });

  testWidgets('a new code can be asked for after a minute', (t) async {
    await prefs().put('signInCode', {
      'email': 'asha@example.com',
      'sentAt': DateTime.now()
          .subtract(const Duration(seconds: 50))
          .toIso8601String(),
    });
    final auth = await open(t);
    // Came back to the app mid-way: still on the code, still the same address.
    expect(find.text('Check your email.'), findsOneWidget);
    await t.tap(find.textContaining('New code in'));
    await t.pump();
    expect(auth.sentTo, isEmpty);
    await close(t);

    await prefs().put('signInCode', {
      'email': 'asha@example.com',
      'sentAt': DateTime.now()
          .subtract(const Duration(seconds: 61))
          .toIso8601String(),
    });
    final later = await open(t);
    await t.tap(find.text('Send a new code'));
    await t.pump();
    expect(later.sentTo, ['asha@example.com']);
    expect(find.textContaining('New code in'), findsOneWidget);
    await close(t);
  });

  testWidgets('a code from an hour ago is forgotten', (t) async {
    await prefs().put('signInCode', {
      'email': 'asha@example.com',
      'sentAt': DateTime.now()
          .subtract(const Duration(hours: 1))
          .toIso8601String(),
    });
    await open(t);
    expect(find.text('Continue with Google'), findsOneWidget);
    await close(t);
  });

  testWidgets('no email form until codes can be sent', (t) async {
    await open(t, email: false);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await close(t);
  });

  testWidgets('the example adds up', (t) async {
    await open(t);
    await t.ensureVisible(find.text('Transport').first);
    await t.pump();
    await t.tap(find.text('Transport').first);
    await t.pump();
    final before = t.getTopLeft(find.text('Left to spend'));
    await t.tap(find.text('Add to Transport'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('₹8,400'), findsOneWidget);
    expect(t.getTopLeft(find.text('Left to spend')), before);
    expect(find.text('12 days left · ₹700 a day'), findsOneWidget);
    expect(find.text('₹1,420'), findsOneWidget);

    await t.ensureVisible(find.text('Undo'));
    await t.pump();
    await t.tap(find.text('Undo'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('₹8,640'), findsOneWidget);
    expect(find.text('₹1,180'), findsOneWidget);
    await close(t);
  });

  test('every problem is said in plain words', () {
    String say(String code, [String status = '400']) => signInProblem(
      sb.AuthApiException('raw server text', statusCode: status, code: code),
    );
    expect(say('otp_expired', '403'), contains('wrong or too old'));
    expect(say('over_email_send_rate_limit', '429'), contains('Wait a minute'));
    expect(say('email_address_invalid'), contains("address doesn't work"));
    expect(say('email_address_not_authorized'), contains('Use Google'));
    expect(
      signInProblem(sb.AuthRetryableFetchException(message: 'Failed to fetch')),
      contains('internet'),
    );
    // The server was reached and is in trouble: not the person's internet.
    expect(
      signInProblem(
        sb.AuthRetryableFetchException(message: 'x', statusCode: '500'),
      ),
      isNot(contains('internet')),
    );
    for (final code in ['otp_expired', 'unexpected_failure', 'something_new']) {
      expect(say(code), isNot(contains('raw server text')));
    }
  });
}
