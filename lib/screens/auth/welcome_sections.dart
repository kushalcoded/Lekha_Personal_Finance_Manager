import 'package:flutter/material.dart';

import '../../core/constants/app_icons.dart';
import '../../core/constants/category_styles.dart';
import '../../navigation/floating_glass_nav.dart' show kWideBreakpoint;
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/form_bits.dart';
import '../dashboard/widgets/category_breakdown.dart';
import '../settings/providers/settings_providers.dart' show currencyNames;

/// Lekha in one go, with made-up numbers: a payment arrives, you say what it
/// was for, and what is left to spend changes. It works, so a visitor can try
/// the app's main idea before giving it anything.
class WelcomeDemo extends StatefulWidget {
  const WelcomeDemo({super.key});

  @override
  State<WelcomeDemo> createState() => _WelcomeDemoState();
}

class _WelcomeDemoState extends State<WelcomeDemo> {
  static const _payment = 240.0;
  static const _left = 8640.0;
  static const _daysLeft = 12;
  static const _spent = {
    'Food': 4210.0,
    'Shopping': 2350.0,
    'Transport': 1180.0,
  };

  String _picked = 'Food';
  bool _added = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = _added ? _left - _payment : _left;
    final spent = [
      for (final MapEntry(:key, :value) in _spent.entries)
        MapEntry(key, _added && key == _picked ? value + _payment : value),
    ]..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Both sizes at once, so the page does not jump under the finger that
        // just pressed Add.
        _Panel(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: IndexedStack(
            index: _added ? 1 : 0,
            alignment: Alignment.center,
            children: [_waiting(theme), _done(theme)],
          ),
        ),
        const SizedBox(height: 12),
        TweenAnimationBuilder<double>(
          tween: Tween(end: left),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (context, shown, _) => HeroBlock(
            label: 'Left to spend',
            value: AppFormatters.formatCurrency(shown.roundToDouble()),
            caption:
                '$_daysLeft days left · '
                '${AppFormatters.formatCurrency(left / _daysLeft)} a day',
          ),
        ),
        const SizedBox(height: 12),
        CategoryBreakdown(categories: spent),
        const SizedBox(height: 8),
        Text(
          'An example, not real data',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _waiting(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Try it: what was this payment for?',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        const SizedBox(height: 4),
        Text(
          AppFormatters.formatCurrency(_payment),
          style: theme.textTheme.headlineLarge?.copyWith(height: 1.15),
        ),
        Text('Corner Cafe', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in _spent.keys)
              ChoicePill(
                label: category,
                icon: CategoryStyles.of(category).icon,
                selectedColor: CategoryStyles.of(category).color,
                selected: category == _picked,
                onTap: () => setState(() => _picked = category),
              ),
          ],
        ),
        const SizedBox(height: 14),
        // Not the filled violet one: on this page that is for signing in.
        OutlinedButton(
          onPressed: () => setState(() => _added = true),
          style: OutlinedButton.styleFrom(minimumSize: const Size(64, 46)),
          child: Text('Add to $_picked'),
        ),
      ],
    );
  }

  Widget _done(ThemeData theme) => Semantics(
    liveRegion: true,
    child: Row(
      children: [
        CategoryBadge(_picked),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${AppFormatters.formatCurrency(_payment)} added to $_picked',
            style: theme.textTheme.titleMedium,
          ),
        ),
        TextButton(
          onPressed: () => setState(() => _added = false),
          child: const Text('Undo'),
        ),
      ],
    ),
  );
}

/// Everything under the fold: what Lekha does, a few facts, and the way back up
/// to sign in.
class WelcomeSections extends StatelessWidget {
  final bool isWide;
  final VoidCallback onStart;

  const WelcomeSections({
    super.key,
    required this.isWide,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    const gap = 16.0;
    const owed = _Feature(
      title: 'Know who owes you.',
      text:
          'Split a bill, and Lekha keeps one balance for each person. Send '
          'them a link and they can see it too, without an account.',
      picture: _People(),
    );
    const ask = _Feature(
      title: 'Ask about your money.',
      text:
          "Type a question the way you'd say it. The answer comes from your "
          'own numbers.',
      picture: _Question(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Feature(
          title: 'Payments find their own way in.',
          text:
              'Connect your Gmail once. When your bank emails you about a '
              'payment, Lekha picks out the amount and asks you where it goes. '
              'It reads alerts from banks in any country.',
          picture: const _BankEmail(),
          sideBySide: isWide,
        ),
        const SizedBox(height: gap),
        if (isWide)
          const IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: owed),
                SizedBox(width: gap),
                Expanded(child: ask),
              ],
            ),
          )
        else ...const [owed, SizedBox(height: gap), ask],
        SizedBox(height: isWide ? 72 : 48),
        _Facts(columns: isWide ? 4 : 1),
        SizedBox(height: isWide ? 88 : 56),
        _Closing(isWide: isWide, onStart: onStart),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;

  const _Panel({
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.color = AppTheme.surface,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(AppTheme.blockRadius),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

/// One thing Lekha does: said plainly, then shown with the app's own pieces.
class _Feature extends StatelessWidget {
  final String title;
  final String text;
  final Widget picture;
  final bool sideBySide;

  const _Feature({
    required this.title,
    required this.text,
    required this.picture,
    this.sideBySide = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineMedium?.copyWith(height: 1.15),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          text,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    // A picture of the app, not something to press or read out.
    final shown = ExcludeSemantics(child: IgnorePointer(child: picture));
    return _Panel(
      padding: EdgeInsets.all(
        MediaQuery.sizeOf(context).width >= kWideBreakpoint ? 32 : 24,
      ),
      child: sideBySide
          ? Row(
              children: [
                Expanded(child: words),
                const SizedBox(width: 56),
                Expanded(child: shown),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [words, const SizedBox(height: 22), shown],
            ),
    );
  }
}

/// A bank's alert, with the parts Lekha reads picked out, and what they become.
class _BankEmail extends StatelessWidget {
  const _BankEmail();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    const found = TextStyle(
      color: AppTheme.accentText,
      fontWeight: FontWeight.w700,
    );
    final amount = AppFormatters.formatCurrency(240);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          color: AppTheme.surface2,
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Email from your bank',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  text: 'Dear customer, ',
                  children: [
                    TextSpan(text: amount, style: found),
                    const TextSpan(text: ' was paid to '),
                    const TextSpan(text: 'CORNER CAFE', style: found),
                    const TextSpan(text: ' from your account.'),
                  ],
                ),
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Icon(AppIcons.arrowDown, color: muted, size: 22),
        ),
        Row(
          children: [
            const CategoryBadge('Food'),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Corner Cafe', style: theme.textTheme.titleMedium),
                  Text(
                    'Food',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            Text(
              amount,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _People extends StatelessWidget {
  const _People();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final calm = CalmColors.of(context);
    Widget person(String name, String detail, double amount, bool owesYou) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              InitialBadge(name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: theme.textTheme.titleMedium),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppFormatters.formatCurrency(amount),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: owesYou ? calm.positive : theme.colorScheme.error,
                    ),
                  ),
                  Text(
                    owesYou ? 'owes you' : 'you owe',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
    return Column(
      children: [
        person('Asha', '3 items', 1250, true),
        person('Rohan', '1 item', 400, false),
        person('Meera', '2 items', 680, true),
      ],
    );
  }
}

class _Question extends StatelessWidget {
  const _Question();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    Widget bubble(String text, {required bool mine}) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(
          top: 6,
          bottom: 6,
          left: mine ? 36 : 0,
          right: mine ? 0 : 36,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: mine
              ? AppTheme.accent.withValues(alpha: 0.24)
              : AppTheme.surface2,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(text, style: style),
      ),
    );
    final money = AppFormatters.formatCurrency;
    return Column(
      children: [
        bubble('How much went on food this month?', mine: true),
        bubble(
          "${money(4210)} so far. It's your biggest category.",
          mine: false,
        ),
        bubble('Can I spend ${money(1500)} on shoes?', mine: true),
        bubble(
          "Yes. You'd have ${money(7140)} left, or ${money(595)} a day.",
          mine: false,
        ),
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  final int columns;

  const _Facts({required this.columns});

  static final _facts = [
    (
      'Works offline',
      "Add things anywhere. They sync when you're back online.",
    ),
    (
      '${currencyNames.length} currencies',
      'Pick yours, and every amount follows.',
    ),
    (
      'Yours to take away',
      'Save everything as a spreadsheet, a PDF or a backup file.',
    ),
    ('Free, no ads', 'Nothing to pay and nothing to sit through.'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cells = [
      for (final (title, text) in _facts)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
    ];
    if (columns == 1) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, cell) in cells.indexed) ...[
              if (i > 0) const SizedBox(height: 24),
              cell,
            ],
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, cell) in cells.indexed) ...[
          if (i > 0) const SizedBox(width: 32),
          Expanded(child: cell),
        ],
      ],
    );
  }
}

class _Closing extends StatelessWidget {
  final bool isWide;
  final VoidCallback onStart;

  const _Closing({required this.isWide, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final text = Text(
      'Start with this month.',
      style: Theme.of(context).textTheme.displaySmall?.copyWith(height: 1.08),
    );
    final button = SizedBox(
      height: 54,
      child: FilledButton(onPressed: onStart, child: const Text('Sign in')),
    );
    if (isWide) {
      return Row(
        children: [
          Expanded(child: text),
          const SizedBox(width: 24),
          SizedBox(width: 220, child: button),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [text, const SizedBox(height: 20), button],
    );
  }
}
