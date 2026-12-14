import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../navigation/floating_glass_nav.dart' show kWideBreakpoint;
import '../../providers/auth/auth_provider.dart';
import '../../services/storage/hive_service.dart' show kLocalPrefsBox;
import '../../widgets/common/blocks.dart';
import '../../widgets/common/form_bits.dart';
import 'welcome_sections.dart';

/// Digits in an emailed code. Has to match "Email OTP length" in Supabase.
const signInCodeLength = 6;

/// How long a code works. Has to match "Email OTP expiration" in Supabase.
const signInCodeLife = Duration(minutes: 15);

/// Supabase sends one person at most one code a minute.
const _resendAfter = Duration(seconds: 60);

/// Signing in, and the first thing a visitor to lekhamoney.app sees, so it says
/// what Lekha is for before it asks for anything. Shown until a session exists;
/// the auth listener swaps in the app.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  /// Codes need a real email sender: Supabase's own only reaches the project's
  /// team. Offered once one is set up (see docs/setup-auth.md).
  static bool get _emailWorks => dotenv.env['EMAIL_SIGN_IN'] == 'true';

  /// The code being waited for, on this device only. A phone often drops the
  /// app while its owner is off reading the email, and starting over there
  /// would mean asking for a second code.
  static const _waitingKey = 'signInCode';

  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _codeFocus = FocusNode();
  final _scroll = ScrollController();

  /// When the code was sent. Null until there is one to type in.
  DateTime? _sentAt;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    if (_emailWorks) _resume();
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _codeFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Box? get _prefs =>
      Hive.isBoxOpen(kLocalPrefsBox) ? Hive.box(kLocalPrefsBox) : null;

  void _resume() {
    final saved = _prefs?.get(_waitingKey);
    if (saved is! Map) return;
    final sentAt = DateTime.tryParse('${saved['sentAt']}');
    if (sentAt == null ||
        DateTime.now().difference(sentAt).abs() > signInCodeLife) {
      _prefs?.delete(_waitingKey);
      return;
    }
    _emailCtrl.text = '${saved['email']}';
    _waitFor(sentAt);
  }

  void _waitFor(DateTime sentAt) {
    _sentAt = sentAt;
    _countdown?.cancel();
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendIn == 0) timer.cancel();
      if (mounted) setState(() {});
    });
  }

  /// Seconds until another code can be asked for.
  int get _resendIn {
    final sentAt = _sentAt;
    if (sentAt == null) return 0;
    final left = _resendAfter - DateTime.now().difference(sentAt);
    return left.isNegative ? 0 : left.inSeconds + 1;
  }

  String get _email => _emailCtrl.text.trim();

  bool get _looksLikeEmail =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_email);

  Future<void> _sendCode() async {
    if (!_looksLikeEmail || ref.read(authStateProvider).isLoading) return;
    final sent = await ref.read(authStateProvider.notifier).sendCode(_email);
    if (!sent || !mounted) return;
    final now = DateTime.now();
    _prefs?.put(_waitingKey, {
      'email': _email,
      'sentAt': now.toIso8601String(),
    });
    _codeCtrl.clear();
    setState(() => _waitFor(now));
  }

  Future<void> _checkCode() async {
    if (_codeCtrl.text.length != signInCodeLength ||
        ref.read(authStateProvider).isLoading) {
      return;
    }
    final ok = await ref
        .read(authStateProvider.notifier)
        .verifyCode(_email, _codeCtrl.text);
    if (ok) {
      _prefs?.delete(_waitingKey);
      return;
    }
    if (!mounted) return;
    // Selected, so typing again replaces it.
    _codeCtrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _codeCtrl.text.length,
    );
    _codeFocus.requestFocus();
  }

  void _startOver() {
    _prefs?.delete(_waitingKey);
    _countdown?.cancel();
    ref.read(authStateProvider.notifier).clearError();
    setState(() {
      _sentAt = null;
      _codeCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, box) =>
            _sentAt == null ? _frontPage(box) : _codePage(),
      ),
    ),
  );

  /// Signing in fills the first screen, with just enough of what is below
  /// showing to say that there is more.
  Widget _frontPage(BoxConstraints box) {
    final isWide = box.maxWidth >= kWideBreakpoint;
    final firstScreen = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: (box.maxHeight - 96).clamp(0, 900),
      ),
      child: Center(
        child: isWide
            ? Row(
                children: [
                  Expanded(child: _welcome()),
                  const SizedBox(width: 80),
                  const Expanded(child: WelcomeDemo()),
                ],
              )
            : _welcome(),
      ),
    );
    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(
        isWide ? 48 : 20,
        24,
        isWide ? 48 : 20,
        isWide ? 88 : 56,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWide ? 1080 : 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              firstScreen,
              const SizedBox(height: 24),
              if (!isWide) ...const [WelcomeDemo(), SizedBox(height: 48)],
              WelcomeSections(isWide: isWide, onStart: _backToTop),
            ],
          ),
        ),
      ),
    );
  }

  void _backToTop() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
      return;
    }
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOutCubic,
    );
  }

  Widget _codePage() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: _enterCode(),
      ),
    ),
  );

  Widget _welcome() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final auth = ref.watch(authStateProvider);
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
          style: theme.textTheme.bodyLarge?.copyWith(
            color: cs.onSurfaceVariant,
          ),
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
        if (_emailWorks) ..._emailForm(theme, auth),
        _problem(theme, auth),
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
    const SizedBox(height: 24),
    const FieldLabel('Or use your email'),
    const SizedBox(height: 8),
    TextField(
      controller: _emailCtrl,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.go,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _sendCode(),
      decoration: const InputDecoration(hintText: 'you@example.com'),
    ),
    const SizedBox(height: 10),
    SizedBox(
      height: 54,
      child: OutlinedButton(
        onPressed: _looksLikeEmail && !auth.isLoading ? _sendCode : null,
        child: const Text('Email me a code'),
      ),
    ),
  ];

  Widget _enterCode() {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final auth = ref.watch(authStateProvider);
    final muted = theme.textTheme.bodyLarge?.copyWith(
      color: cs.onSurfaceVariant,
    );
    final wait = _resendIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LekhaTitle(size: 52),
        const SizedBox(height: 32),
        Text(
          'Check your email.',
          style: theme.textTheme.displaySmall?.copyWith(height: 1.08),
        ),
        const SizedBox(height: 14),
        Text.rich(
          TextSpan(
            text: 'We sent a $signInCodeLength-digit code to ',
            children: [
              TextSpan(
                text: _email,
                style: TextStyle(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const TextSpan(text: '. If it is not there, look in spam.'),
            ],
          ),
          style: muted,
        ),
        const SizedBox(height: 28),
        Semantics(
          label: 'Code',
          child: TextField(
            controller: _codeCtrl,
            focusNode: _codeFocus,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(signInCodeLength),
            ],
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(letterSpacing: 10),
            onChanged: (_) {
              setState(() {});
              _checkCode();
            },
            onSubmitted: (_) => _checkCode(),
            decoration: InputDecoration(
              hintText: '0' * signInCodeLength,
              hintStyle: theme.textTheme.headlineMedium?.copyWith(
                letterSpacing: 10,
                color: cs.onSurfaceVariant.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        GradientButton(
          label: auth.isLoading ? 'One moment…' : 'Sign in',
          enabled: !auth.isLoading && _codeCtrl.text.length == signInCodeLength,
          onPressed: _checkCode,
        ),
        _problem(theme, auth),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: wait > 0 || auth.isLoading ? null : _sendCode,
              child: Text(wait > 0 ? 'New code in $wait s' : 'Send a new code'),
            ),
            TextButton(
              onPressed: auth.isLoading ? null : _startOver,
              child: const Text('Use another email'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _problem(ThemeData theme, AuthState auth) {
    final message = auth.errorMessage;
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}
