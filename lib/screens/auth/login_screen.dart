import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/floating_glass_nav.dart' show kWideBreakpoint;
import '../../providers/auth/auth_provider.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/form_bits.dart';
import '../../widgets/common/top_notice.dart';
import '../dashboard/widgets/category_breakdown.dart';

/// Signing in, and the first thing a visitor to lekhamoney.app sees, so it says
/// what Lekha is for before it asks for anything. Shown until a session exists;
/// the auth listener swaps in the app.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  /// Email accounts need a confirmation email, and Supabase's own sender only
  /// reaches the project's team. Offered once a real sender is set up (see
  /// SETUP_AUTH.md): until then it was a form that led nowhere.
  static bool get _emailWorks => dotenv.env['EMAIL_SIGN_IN'] == 'true';

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _useEmail = false;
  bool _createMode = false;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _emailCtrl.text.trim().isNotEmpty && _passwordCtrl.text.length >= 6;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    final notifier = ref.read(authStateProvider.notifier);
    final ok = _createMode
        ? await notifier.signup(email, pass)
        : await notifier.login(email, pass);
    if (!mounted) return;
    if (ok && _createMode && !ref.read(isAuthenticatedProvider)) {
      // Sign-up succeeded but email confirmation is on — nothing to pop yet.
      showNotice('Check your email to confirm, then log in.');
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      showNotice('Enter your email first.');
      return;
    }
    final ok = await ref.read(authStateProvider.notifier).resetPassword(email);
    if (!mounted) return;
    showNotice(
      ok ? 'Password reset email sent.' : 'Could not send reset email.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // If shown as a pushed route, close once a session is live (as the home
    // gate there's nothing to pop; the auth listener swaps the screen).
    ref.listen(isAuthenticatedProvider, (prev, next) {
      if (next && mounted) Navigator.of(context).maybePop(true);
    });
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isWide ? 48 : 20,
              vertical: 24,
            ),
            child: isWide
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: Row(
                      children: [
                        Expanded(child: _welcome()),
                        const SizedBox(width: 80),
                        const Expanded(child: _Example()),
                      ],
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _welcome(),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _welcome() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final auth = ref.watch(authStateProvider);
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: cs.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LekhaTitle(size: 52),
        const SizedBox(height: 32),
        Text(
          "Know what's left to spend.",
          style: theme.textTheme.displaySmall?.copyWith(height: 1.08),
        ),
        const SizedBox(height: 14),
        Text(
          'Track your spending, split bills, and remember who owes you.',
          style: muted,
        ),
        const SizedBox(height: 32),
        SizedBox(
          height: 54,
          child: FilledButton(
            onPressed: auth.isLoading
                ? null
                : ref.read(authStateProvider.notifier).loginWithGoogle,
            child: const Text('Continue with Google'),
          ),
        ),
        if (auth.errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            auth.errorMessage!,
            style: theme.textTheme.bodyMedium?.copyWith(color: cs.error),
          ),
        ],
        const SizedBox(height: 8),
        if (_useEmail)
          ..._emailForm(theme, auth)
        else if (_emailWorks)
          TextButton(
            onPressed: () => setState(() => _useEmail = true),
            child: const Text('Use email instead'),
          ),
        const SizedBox(height: 28),
        // Said once, on the way in, rather than left in Settings for someone
        // to discover later.
        Text(
          'If something breaks, Lekha sends a crash report: the error and the '
          'app version, never your expenses. You can turn it off in Settings.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  List<Widget> _emailForm(ThemeData theme, AuthState auth) => [
    const SizedBox(height: 12),
    const FieldLabel('Email'),
    const SizedBox(height: 6),
    TextField(
      controller: _emailCtrl,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(hintText: 'you@example.com'),
    ),
    const SizedBox(height: 14),
    const FieldLabel('Password'),
    const SizedBox(height: 6),
    TextField(
      controller: _passwordCtrl,
      obscureText: true,
      autofillHints: [
        _createMode ? AutofillHints.newPassword : AutofillHints.password,
      ],
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _canSubmit ? _submit() : null,
      decoration: const InputDecoration(hintText: 'At least 6 characters'),
    ),
    const SizedBox(height: 16),
    if (auth.isLoading)
      const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: CircularProgressIndicator(),
        ),
      )
    else
      GradientButton(
        label: _createMode ? 'Create account' : 'Sign in',
        enabled: _canSubmit,
        onPressed: _submit,
      ),
    const SizedBox(height: 4),
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        TextButton(
          onPressed: () => setState(() => _createMode = !_createMode),
          child: Text(_createMode ? 'I have an account' : 'Create an account'),
        ),
        if (!_createMode)
          TextButton(
            onPressed: auth.isLoading ? null : _forgotPassword,
            child: const Text('Forgot password?'),
          ),
      ],
    ),
  ];
}

/// Beside the sign-in on a wide screen: the app's own blocks, with made-up
/// numbers and labelled as such.
class _Example extends StatelessWidget {
  const _Example();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = AppFormatters.formatCurrency;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HeroBlock(
              label: 'Left to spend',
              value: money(8640),
              caption: '12 days left · ${money(720)} a day',
            ),
            const SizedBox(height: 20),
            const CategoryBreakdown(
              categories: [
                MapEntry('Food', 4210),
                MapEntry('Shopping', 2350),
                MapEntry('Transport', 1180),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'An example, not real data',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
