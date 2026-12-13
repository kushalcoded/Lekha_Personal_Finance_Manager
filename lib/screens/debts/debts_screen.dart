import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/floating_glass_nav.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/share/share_providers.dart';
import '../../providers/storage/storage_providers.dart'
    show totalPayablesProvider, totalReceivablesProvider;
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/glass.dart';
import '../../providers/payment/card_providers.dart';
import 'person_ledger_screen.dart';
import '../settings/widgets/manage_payment_methods_screen.dart';
import 'card_ledger_screen.dart';
import 'providers/people_balance_providers.dart';
import 'widgets/add_debt_sheet.dart';
import 'widgets/group_sheet.dart';

/// Debts — one netted balance per person. Tap someone to see the full ledger
/// of what you owe each other (inline pane on desktop, pushed on mobile).
class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen({super.key});

  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> {
  /// Desktop master-detail: the person whose ledger fills the right pane.
  String? _selectedPerson;

  @override
  void initState() {
    super.initState();
    // Opening this tab is the moment someone wants to know whether a guest
    // added anything — worth not making them wait out the 60s poll.
    Future.microtask(() => ref.read(sharedInboxProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final people = ref.watch(peopleBalancesProvider);
    final groups = ref.watch(sharedInboxProvider).groups;
    final cards = ref.watch(cardsProvider);
    final owed = ref.watch(totalReceivablesProvider(userId));
    final owe = ref.watch(totalPayablesProvider(userId));
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;

    final list = ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        isWide ? 24 : 16 + kNavBottomInset,
      ),
      children: [
        SizedBox(
          height: 44,
          child: Text('Debts', style: theme.textTheme.headlineMedium),
        ),
        const SizedBox(height: 4),
        _Net(owed: owed, owe: owe),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => showAddDebtSheet(context),
          child: const Text('Add a debt'),
        ),
        const SizedBox(height: 16),
        if (people.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Nobody owes anybody. Split an expense or add a debt, and it '
              'shows up here.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          )
        else ...[
          const SectionTitle('People'),
          for (final person in people)
            _PersonRow(
              balance: person,
              selected: isWide && _selectedPerson == person.name,
              onTap: () => _openPerson(person.name),
            ),
        ],
        const SizedBox(height: 16),
        SectionTitle(
          'Groups',
          action: 'New group',
          onAction: () => showNewGroupSheet(context),
        ),
        if (groups.isEmpty)
          const _Hint('For a trip or a flat: everyone opens the same link.')
        else
          for (final group in groups)
            _GroupRow(
              group: group,
              waiting: ref.watch(sharedInboxProvider).forSpace(group.id).length,
              onTap: () => showGroupSheet(context, group),
            ),
        // Cards sit with the rest of what you owe rather than in Expenses: a
        // bill has a balance and a due date, which is what this tab is about.
        // The section shows even when empty, or nobody would find it.
        const SizedBox(height: 16),
        SectionTitle(
          'Credit cards',
          action: 'Add a card',
          onAction: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ManagePaymentMethodsScreen(),
            ),
          ),
        ),
        if (cards.isEmpty)
          const _Hint('See what is due on a card, and when.')
        else
          for (final card in cards)
            _CardRow(
              card: card,
              outstanding: ref.watch(cardOutstandingProvider(card.method)),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CardLedgerScreen(card: card),
                ),
              ),
            ),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: list),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 16, 24),
                      child: _selectedPerson == null
                          ? GlassCard(
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: Text(
                                  'Choose someone to see what is between you',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          : PersonLedgerScreen(person: _selectedPerson!),
                    ),
                  ),
                ],
              )
            : list,
      ),
    );
  }

  void _openPerson(String name) {
    if (MediaQuery.sizeOf(context).width >= kWideBreakpoint) {
      setState(() => _selectedPerson = name);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PersonLedgerScreen(person: name)),
    );
  }
}

/// Both sides in one number: what would change hands if everyone settled up.
class _Net extends StatelessWidget {
  final double owed;
  final double owe;

  const _Net({required this.owed, required this.owe});

  @override
  Widget build(BuildContext context) {
    final net = owed - owe;
    final money = AppFormatters.formatCurrency;
    return HeroBlock(
      label: net.abs() < 0.01
          ? 'All square'
          : net > 0
          ? 'People owe you'
          : 'You owe',
      value: money(net.abs()),
      alert: net < -0.01,
      caption: owed > 0 && owe > 0
          ? '${money(owed)} coming to you, ${money(owe)} to pay'
          : null,
    );
  }
}

class _Hint extends StatelessWidget {
  final String text;

  const _Hint(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// The shape every row on this screen shares.
class _DebtRow extends StatelessWidget {
  final Widget badge;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget trailing;
  final bool selected;
  final VoidCallback onTap;

  const _DebtRow({
    required this.badge,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    required this.trailing,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? AppTheme.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              badge,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color:
                              subtitleColor ??
                              theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// An amount with a word under it for which way it goes.
class _Amount extends StatelessWidget {
  final double amount;
  final String word;
  final Color? color;

  const _Amount(this.amount, this.word, {this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          AppFormatters.formatCurrency(amount),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        Text(
          word,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  final PersonBalance balance;
  final bool selected;
  final VoidCallback onTap;

  const _PersonRow({
    required this.balance,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final calm = CalmColors.of(context);
    final net = balance.net;
    final settled = net.abs() < 0.01;
    final late = balance.late;
    return _DebtRow(
      badge: InitialBadge(balance.name),
      title: balance.name,
      subtitle: late == null
          ? '${balance.openCount} '
                '${AppFormatters.plural(balance.openCount, 'item', 'items')}'
          : '$late ${AppFormatters.plural(late, 'day', 'days')} late',
      subtitleColor: late == null ? null : calm.warning,
      selected: selected,
      trailing: _Amount(
        net.abs(),
        settled
            ? 'even'
            : net > 0
            ? 'owes you'
            : 'you owe',
        color: settled
            ? cs.onSurfaceVariant
            : net > 0
            ? calm.positive
            : cs.error,
      ),
      onTap: onTap,
    );
  }
}

class _CardRow extends StatelessWidget {
  final CardConfig card;
  final double outstanding;
  final VoidCallback onTap;

  const _CardRow({
    required this.card,
    required this.outstanding,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final settled = outstanding.abs() < 0.01;
    final inCredit = outstanding < -0.005;
    return _DebtRow(
      badge: RoundBadge(
        icon: Icons.credit_card_rounded,
        color: cs.onSurfaceVariant,
      ),
      title: card.method,
      subtitle: _due(context),
      trailing: _Amount(
        outstanding.abs(),
        settled
            ? 'nothing owed'
            : inCredit
            ? 'in credit'
            : 'to pay',
        color: settled
            ? cs.onSurfaceVariant
            : inCredit
            ? CalmColors.of(context).positive
            : null,
      ),
      onTap: onTap,
    );
  }

  String _due(BuildContext context) {
    if (!card.hasCycle) return 'No statement day set';
    final period = cardStatementPeriod(
      statementDay: card.statementDay!,
      dueDay: card.dueDay!,
      now: DateTime.now(),
    );
    final days = period.dueDate.difference(DateTime.now()).inDays;
    if (days < 0) return 'Was due ${AppFormatters.formatDate(period.dueDate)}';
    if (days == 0) return 'Due today';
    return 'Due in $days ${days == 1 ? 'day' : 'days'}';
  }
}

/// A group's balances live on its shared page, so this only says how many
/// people are in it and whether anything is waiting.
class _GroupRow extends StatelessWidget {
  final SharedGroup group;
  final int waiting;
  final VoidCallback onTap;

  const _GroupRow({
    required this.group,
    required this.waiting,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final people = group.members.length;
    return _DebtRow(
      badge: RoundBadge(icon: Icons.group_rounded, color: cs.onSurfaceVariant),
      title: group.title,
      subtitle: waiting > 0
          ? '$waiting waiting for you'
          : '$people ${AppFormatters.plural(people, 'person', 'people')}',
      subtitleColor: waiting > 0 ? CalmColors.of(context).warning : null,
      trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      onTap: onTap,
    );
  }
}
