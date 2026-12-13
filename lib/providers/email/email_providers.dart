import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/supabase/supabase_service.dart';
import '../auth/auth_provider.dart';

/// This account's link to its bank emails: the private code the Gmail script
/// sends them with, and when the last one came.
@immutable
class EmailConnection {
  final String code;
  final bool paused;
  final DateTime? lastReceivedAt;

  const EmailConnection({
    required this.code,
    this.paused = false,
    this.lastReceivedAt,
  });

  factory EmailConnection.fromRow(Map<String, dynamic> row) => EmailConnection(
    code: row['code'] as String,
    paused: row['paused'] as bool? ?? false,
    lastReceivedAt: DateTime.tryParse(
      row['last_received_at']?.toString() ?? '',
    )?.toLocal(),
  );
}

/// How the connection is doing, and so how worried to sound about it.
enum EmailHealth { never, working, quiet, paused }

/// Banks go quiet when people do, so this only speaks up after a week. A script
/// Google switched off looks exactly like a week without spending.
EmailHealth emailHealth(EmailConnection connection, DateTime now) {
  if (connection.paused) return EmailHealth.paused;
  final last = connection.lastReceivedAt;
  if (last == null) return EmailHealth.never;
  return now.difference(last) > const Duration(days: 7)
      ? EmailHealth.quiet
      : EmailHealth.working;
}

/// The connection if this account has one. Never creates it: Settings reads
/// this, and looking at Settings is not asking for a code.
final emailConnectionProvider =
    AsyncNotifierProvider<EmailConnectionNotifier, EmailConnection?>(
      EmailConnectionNotifier.new,
    );

class EmailConnectionNotifier extends AsyncNotifier<EmailConnection?> {
  static const _table = 'email_codes';

  String? get _userId => ref.read(isAuthenticatedProvider)
      ? ref.read(currentUserIdProvider)
      : null;

  @override
  Future<EmailConnection?> build() {
    ref.watch(currentUserIdProvider);
    return _read();
  }

  Future<EmailConnection?> _read() async {
    final userId = _userId;
    if (userId == null) return null;
    final row = await SupabaseService.client
        .from(_table)
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    return row == null ? null : EmailConnection.fromRow(row);
  }

  /// The connection, made on first use. The server picks the code.
  Future<void> connect() => _run(() async {
    final existing = await _read();
    if (existing != null) return existing;
    await SupabaseService.client.from(_table).insert({'user_id': _userId});
    return _read();
  });

  Future<void> setPaused(bool paused) => _run(() async {
    await SupabaseService.client
        .from(_table)
        .update({'paused': paused})
        .eq('user_id', _userId!);
    return _read();
  });

  /// A new code, for one that got out. Every script using the old one stops.
  Future<void> replaceCode() => _run(() async {
    final client = SupabaseService.client;
    await client.from(_table).delete().eq('user_id', _userId!);
    await client.from(_table).insert({'user_id': _userId});
    return _read();
  });

  Future<void> refresh() => _run(_read);

  /// Keeps showing what it had while working, so the page does not blink.
  Future<void> _run(Future<EmailConnection?> Function() work) async {
    state = const AsyncLoading<EmailConnection?>().copyWithPrevious(state);
    state = await AsyncValue.guard(work);
  }
}

const _scriptFolder = 'tools/gmail-script';

/// The two files people paste into Gmail, loaded before they ask: Safari only
/// lets a page copy in direct answer to a click, not after waiting for a file.
final gmailScriptProvider = FutureProvider<({String script, String settings})>(
  (ref) async => (
    script: await rootBundle.loadString('$_scriptFolder/Code.gs'),
    settings: await rootBundle.loadString('$_scriptFolder/appsscript.json'),
  ),
);

String get emailBackend => dotenv.env['SUPABASE_URL'] ?? '';

/// The script ready to paste: this account's code and this backend's address
/// are already in it, so there is nothing to edit and get wrong. Throws if the script changed shape, rather than hand out one that can never
/// connect.
String fillGmailScript(
  String script, {
  required String code,
  required String backend,
}) {
  const slot = 'PASTE_YOUR_CODE_HERE';
  final address = RegExp(r"'https://[^']+/functions/v1/ingest-email'");
  if (!script.contains(slot) || !address.hasMatch(script)) {
    throw StateError('The Gmail script has no place for the code or address.');
  }
  final url = backend.replaceFirst(RegExp(r'/+$'), '');
  return script
      .replaceFirst(slot, code)
      .replaceFirst(address, "'$url/functions/v1/ingest-email'");
}
