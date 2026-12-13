import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../providers/email/email_providers.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/form_bits.dart';
import '../../../widgets/common/glass.dart';
import '../../../widgets/common/top_notice.dart';

/// Set up, check and switch off detection from bank emails.
///
/// The setup happens in Google Apps Script, which needs a computer, so on a
/// phone this says that first instead of letting someone find out at step 2.
class ConnectEmailScreen extends ConsumerStatefulWidget {
  const ConnectEmailScreen({super.key});

  @override
  ConsumerState<ConnectEmailScreen> createState() => _ConnectEmailScreenState();
}

class _ConnectEmailScreenState extends ConsumerState<ConnectEmailScreen> {
  @override
  void initState() {
    super.initState();
    // Opening this page is asking for a code.
    Future.microtask(
      () => ref.read(emailConnectionProvider.notifier).connect(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(emailConnectionProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Bank emails')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: switch (connection) {
            AsyncValue(:final value?) => ConnectEmailView(connection: value),
            AsyncError() => _LoadFailed(
              onRetry: () =>
                  ref.read(emailConnectionProvider.notifier).connect(),
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ),
    );
  }
}

/// Public, and fed plain values, so it can be rendered in a test: the real
/// page needs a signed-in account.
class ConnectEmailView extends ConsumerWidget {
  final EmailConnection connection;

  const ConnectEmailView({super.key, required this.connection});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final health = emailHealth(connection, DateTime.now());
    final onPhone =
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android;
    final notifier = ref.read(emailConnectionProvider.notifier);
    final files = ref.watch(gmailScriptProvider).valueOrNull;

    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _StatusCard(connection: connection, health: health),
          const SizedBox(height: 14),
          Text(
            'Your bank emails you after each payment. A small script in your '
            'own Gmail passes those emails to Lekha, and each payment shows up '
            'for you to add or dismiss. It works with any bank, in any '
            'country.',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
          ),
          const SizedBox(height: 20),
          const FieldLabel('Set it up · 5 minutes, once'),
          const SizedBox(height: 10),
          if (onPhone) ...[
            GlassCard(
              padding: const EdgeInsets.all(14),
              child: Text(
                'You need a computer for this. Sign in to lekhamoney.app there '
                'and open Settings, then Bank emails.',
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
            ),
            const SizedBox(height: 14),
          ],
          _Step(
            number: 1,
            title: 'Make a new script',
            body:
                'Open Google Apps Script in the Gmail account your bank writes '
                'to, then click New project.',
            action: 'Open Apps Script',
            onTap: () => launchUrl(
              Uri.parse('https://script.google.com/home'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          _Step(
            number: 2,
            title: 'Paste your script',
            body:
                'Delete what is in the editor and paste this instead. Your '
                'private code is already in it, so do not share it.',
            action: 'Copy my script',
            onTap: files == null
                ? null
                : () => _copy(
                    fillGmailScript(
                      files.script,
                      code: connection.code,
                      backend: emailBackend,
                    ),
                    'Script copied. Paste it into Code.gs',
                  ),
          ),
          _Step(
            number: 3,
            title: 'Make it read-only',
            body:
                'Click the gear (Project Settings) and tick “Show '
                'appsscript.json”. Back in the editor, open that file, replace '
                'everything in it with this, and save.',
            action: 'Copy the settings',
            onTap: files == null
                ? null
                : () => _copy(
                    files.settings,
                    'Settings copied. Paste them into appsscript.json',
                  ),
          ),
          const _Step(
            number: 4,
            title: 'Start it',
            body:
                'Choose “setup” at the top and press Run. Google will say it '
                'has not verified this app, because it is your own private '
                'script: click Advanced, then Go to project, and allow it.\n\n'
                'From then on it checks every 5 minutes by itself, even with '
                'your computer off.',
          ),
          const SizedBox(height: 8),
          const FieldLabel('Good to know'),
          const SizedBox(height: 10),
          const _Tip(
            'No alerts arriving? Some banks only email if you ask. Turn on '
            'email alerts for payments with your bank.',
          ),
          const _Tip(
            'More than one inbox? Do the same steps in each Gmail account.',
          ),
          const _Tip(
            'Bank not picked up? Add a word from its name or address to the '
            'SENDERS list in the script.',
          ),
          const _Tip(
            'The script can read that mailbox, but not change or send '
            'anything. Lekha keeps the amount, date, shop and bank, never the '
            'email.',
          ),
          const _Tip(
            'To stop, choose “stop” in the script and press Run, or pause it '
            'here.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SmsActionPill(
                label: connection.paused ? 'Resume' : 'Pause',
                primary: connection.paused,
                onTap: () => notifier.setPaused(!connection.paused),
              ),
              SmsActionPill(
                label: 'Replace my code',
                onTap: () => _confirmReplace(context, notifier),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _copy(String text, String notice) async {
    await Clipboard.setData(ClipboardData(text: text));
    showNotice(notice);
  }

  Future<void> _confirmReplace(
    BuildContext context,
    EmailConnectionNotifier notifier,
  ) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace your code?'),
        content: const Text(
          'Do this if someone else may have seen it. Emails stop arriving '
          'until you paste the new script into Gmail.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await notifier.replaceCode();
    showNotice('New code ready. Copy your script again');
  }
}

/// One line for Settings and for the top of the page.
String emailStatusText(EmailConnection connection, EmailHealth health) {
  final last = connection.lastReceivedAt;
  return switch (health) {
    EmailHealth.paused => 'Paused. Emails are being ignored',
    EmailHealth.never => 'Waiting for your first bank email',
    EmailHealth.working =>
      'Working · last email '
          '${AppFormatters.getRelativeTime(last!).toLowerCase()}',
    EmailHealth.quiet =>
      'No bank emails for ${DateTime.now().difference(last!).inDays} days',
  };
}

class _StatusCard extends StatelessWidget {
  final EmailConnection connection;
  final EmailHealth health;

  const _StatusCard({required this.connection, required this.health});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final calm = CalmColors.of(context);
    final (icon, color) = switch (health) {
      EmailHealth.working => (Icons.check_circle_rounded, calm.positive),
      EmailHealth.quiet => (Icons.error_outline_rounded, calm.warning),
      EmailHealth.paused => (Icons.pause_circle_rounded, muted),
      EmailHealth.never => (Icons.mark_email_unread_rounded, muted),
    };
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  emailStatusText(connection, health),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (health == EmailHealth.quiet) ...[
                  const SizedBox(height: 4),
                  Text(
                    'If you have paid for something since, open the script '
                    'and run “setup” again.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int number;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onTap;

  const _Step({
    required this.number,
    required this.title,
    required this.body,
    this.action,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '$number',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: 10),
                  FilledButton(onPressed: onTap, child: Text(action!)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final String text;

  const _Tip(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadFailed({required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "Couldn't reach your account. Check your connection.",
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
