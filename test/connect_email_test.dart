import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_expanse_tracker/providers/email/email_providers.dart';
import 'package:personal_expanse_tracker/screens/settings/widgets/connect_email_screen.dart';
import 'package:personal_expanse_tracker/theme/app_theme.dart';

final _now = DateTime(2026, 12, 13, 18);

EmailConnection _connection({DateTime? last, bool paused = false}) =>
    EmailConnection(code: 'abc123', paused: paused, lastReceivedAt: last);

void main() {
  test('only a long silence is worth mentioning', () {
    expect(emailHealth(_connection(), _now), EmailHealth.never);
    expect(
      emailHealth(
        _connection(last: _now.subtract(const Duration(days: 6))),
        _now,
      ),
      EmailHealth.working,
    );
    expect(
      emailHealth(
        _connection(last: _now.subtract(const Duration(days: 8))),
        _now,
      ),
      EmailHealth.quiet,
    );
    expect(
      emailHealth(_connection(last: _now, paused: true), _now),
      EmailHealth.paused,
    );
  });

  test('the script people copy has their code and this backend in it', () {
    // The real file, so editing the script without this breaks here and not in
    // someone's Gmail.
    final script = File('tools/gmail-script/Code.gs').readAsStringSync();
    final filled = fillGmailScript(
      script,
      code: 'abc123',
      backend: 'https://example.test/',
    );
    expect(filled, contains("'abc123'"));
    expect(
      filled,
      contains("'https://example.test/functions/v1/ingest-email'"),
    );
    expect(filled, isNot(contains('PASTE_YOUR_CODE_HERE')));
    expect(filled, isNot(contains('supabase.co')));
    expect(
      () => fillGmailScript('nothing', code: 'a', backend: 'b'),
      throwsStateError,
    );
  });

  for (final size in const [Size(360, 780), Size(1280, 800)]) {
    testWidgets('the page fits at ${size.width.toInt()} wide', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: ConnectEmailView(connection: _connection(paused: true)),
            ),
          ),
        ),
      );
      expect(find.text('Paused. Emails are being ignored'), findsOneWidget);
      // The code itself is never on screen, only in what gets copied.
      expect(find.textContaining('abc123'), findsNothing);
      await tester.scrollUntilVisible(find.text('Replace my code'), 300);
      expect(find.text('Resume'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
