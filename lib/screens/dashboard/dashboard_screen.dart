import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_icons.dart';
import '../../core/navigation/navigation_models.dart';
import '../../core/navigation/navigation_provider.dart';
import '../../models/category/category_kinds.dart';
import '../../models/category/expense_category.dart';
import '../../models/expense/expense_model.dart';
import '../../navigation/floating_glass_nav.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/budget/budget_providers.dart';
import '../../providers/categories/category_providers.dart';
import '../../providers/clock_provider.dart';
import '../../providers/cycle/cycle_providers.dart';
import '../../providers/debt/debt_providers.dart'
    show overduePayablesCountProvider;
import '../../providers/sms/sms_providers.dart';
import '../../providers/storage/storage_providers.dart'
    show totalPayablesProvider;
import '../../providers/sync/sync_providers.dart';
import '../../providers/update_providers.dart';
import '../../services/storage/hive_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/form_bits.dart';
import '../../widgets/common/glass.dart';
import '../../widgets/common/sync_feedback.dart';
import '../../widgets/common/update_flow.dart';
import '../ai_chat_screen.dart';
import '../cycle_recap_dialog.dart';
import '../debts/person_ledger_screen.dart';
import '../debts/providers/people_balance_providers.dart';
import '../expenses/widgets/edit_expense_modal.dart';
import '../expenses/widgets/expense_row.dart';
import '../receivables/providers/receivables_providers.dart';
import '../review/review_card.dart';
import '../review/review_screen.dart';
import '../settings/providers/settings_providers.dart';
import '../settings/settings_screen.dart';
import 'providers/dashboard_providers.dart';
import 'widgets/bills_due_card.dart';
import 'widgets/budget_settings_modal.dart';
import 'widgets/category_breakdown.dart';
import 'widgets/setup_checklist_card.dart';

/// Home: what is left to spend, and what needs you today. Everything that
/// explains the numbers lives in Insights.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;

    const prompts = [_UpdatePrompt(), _CycleRollPrompt(), SetupChecklistCard()];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ref.watch(dashboardProvider).isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => ref.read(syncProvider.notifier).syncNow(),
              child: SafeArea(
                bottom: false,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    16,
                    isWide ? 0 : 8,
                    16,
                    isWide ? 32 : 16 + kNavBottomInset,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Header(isWide: isWide),
                      const _SyncStatusLine(),
                      SizedBox(height: isWide ? 4 : 12),
                      // Across both columns, which then start level.
                      if (isWide) ...[
                        ...prompts,
                        const _LeftToSpend(),
                        const SizedBox(height: 16),
                        const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [BillsDueCard(), _Latest()],
                              ),
                            ),
                            SizedBox(width: AppTheme.columnGap),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _ReviewColumn(),
                                  _WhereItWent(),
                                  _PeopleColumn(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        ...prompts,
                        const _LeftToSpend(),
                        const SizedBox(height: 12),
                        const ReviewLink(),
                        const BillsDueCard(),
                        const _Latest(),
                        const SizedBox(height: 12),
                        const _DebtsRow(),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// The app's name in Hindi, and the two places with no tab of their own.
class _Header extends StatelessWidget {
  final bool isWide;

  const _Header({required this.isWide});

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));

    return SizedBox(
      height: isWide ? kToolbarHeight : 52,
      child: Row(
        children: [
          Expanded(
            // The desktop menu already carries the name.
            child: isWide
                ? Text(
                    'Home',
                    style: Theme.of(context).appBarTheme.titleTextStyle,
                  )
                : const LekhaTitle(),
          ),
          IconButton(
            tooltip: 'Ask about your money',
            icon: const Icon(AppIcons.messageCircleMore),
            // The last one lines up with the cards below it.
            alignment: isWide ? Alignment.centerRight : Alignment.center,
            padding: isWide
                ? const EdgeInsets.symmetric(vertical: 8)
                : const EdgeInsets.all(8),
            onPressed: () => open(const AiChatScreen()),
          ),
          if (!isWide)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(AppIcons.settings),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(vertical: 8),
              onPressed: () => open(const SettingsScreen()),
            ),
        ],
      ),
    );
  }
}

/// The number the app is opened for: how much of the everyday budget is left,
/// and what that comes to per day. Tap it to change the budget.
class _LeftToSpend extends ConsumerWidget {
  const _LeftToSpend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final metrics = ref.watch(budgetMetricsProvider(userId));
    final daysLeft = ref
        .watch(cycleEndProvider)
        .difference(ref.watch(nowProvider)())
        .inDays;
    final money = AppFormatters.formatCurrency;

    if (!metrics.hasBudget) {
      // Without a budget there is no "left".
      return HeroBlock(
        label: 'Spent this cycle',
        value: money(metrics.spent),
        caption: 'Set a budget to see what you have left',
        onTap: () => showBudgetSettingsModal(context),
      );
    }

    final over = metrics.everydayLeft < 0;
    // The app never rolls a cycle on its own, so an old one has run out of
    // days. Counting them would print "-60 days left".
    final days = daysLeft >= 0 && daysLeft <= 45 ? daysLeft : null;
    final daysText = switch (days) {
      null => null,
      0 => 'Last day',
      _ => '$days ${AppFormatters.plural(days, 'day', 'days')} left',
    };
    final perDay = days == null || days == 0 || over
        ? null
        : '${money((metrics.everydayLeft / days).floorToDouble())} a day';

    return HeroBlock(
      label: over ? 'Over your budget' : 'Left to spend',
      value: money(metrics.everydayLeft.abs()),
      alert: over,
      caption: [
        ?daysText,
        ?perDay,
        if (perDay == null) 'of ${money(metrics.budget)}',
      ].join(' · '),
      onTap: () => showBudgetSettingsModal(context),
      child: _BudgetBar(metrics: metrics),
    );
  }
}

/// How much of the budget is gone. One bar, one meaning: bills are not in it,
/// because the budget is not about them.
class _BudgetBar extends StatelessWidget {
  final BudgetMetrics metrics;

  const _BudgetBar({required this.metrics});

  @override
  Widget build(BuildContext context) {
    final used = (metrics.everydaySpent / metrics.budget).clamp(0.0, 1.0);
    final still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Semantics(
      label:
          '${AppFormatters.formatCurrency(metrics.everydaySpent)} spent of '
          '${AppFormatters.formatCurrency(metrics.budget)}',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: used),
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => LinearProgressIndicator(
          value: value,
          minHeight: 8,
          borderRadius: BorderRadius.circular(999),
          backgroundColor: AppTheme.onBlock.withValues(alpha: 0.12),
          color: metrics.isOverAllowance
              ? HeroBlock.alertColor
              : AppTheme.onBlock,
        ),
      ),
    );
  }
}

/// Desktop: the newest of them, decided right here.
class _ReviewColumn extends ConsumerWidget {
  const _ReviewColumn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingTransactionsProvider);
    if (pending.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'To review',
            action: pending.length > 1 ? 'See all ${pending.length}' : null,
            onAction: () => openReview(context),
          ),
          const SizedBox(height: 4),
          ReviewCard(key: ValueKey(pending.first.id), txn: pending.first),
        ],
      ),
    );
  }
}

/// Today's spending or, on a quiet day, the last few things before it.
class _Latest extends ConsumerWidget {
  const _Latest();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final recent = ref.watch(recentExpensesProvider(userId));
    final today = recent.where(
      (e) => DateUtils.isSameDay(e.date, DateTime.now()),
    );
    final rows = (today.isEmpty ? recent.take(5) : today.take(6)).toList();
    final spentToday = today
        .ofKind(ref.watch(categoryKindsProvider), CategoryKind.everyday)
        .total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          today.isEmpty ? 'Latest' : 'Today',
          trailing: spentToday > 0
              ? AppFormatters.formatCurrency(spentToday)
              : null,
          action: recent.isEmpty ? null : 'See all',
          onAction: () => ref
              .read(navigationProvider.notifier)
              .navigateTo(NavigationTab.expenses),
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Nothing this cycle yet. Tap + to add your first expense.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final Expense expense in rows)
            ExpenseRow(
              expense: expense,
              showDate: today.isEmpty,
              onTap: () => showEditExpenseModal(context, expense: expense),
            ),
      ],
    );
  }
}

/// Phones: both sides of what people owe, leading to Debts.
class _DebtsRow extends ConsumerWidget {
  const _DebtsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final owed = ref.watch(receivablesTotalProvider(userId));
    final owe = ref.watch(totalPayablesProvider(userId));
    if (owed <= 0 && owe <= 0) return const SizedBox.shrink();
    final owedLate = ref.watch(receivablesStatsProvider(userId)).overdueCount;
    final oweLate = ref.watch(overduePayablesCountProvider(userId));
    final calm = CalmColors.of(context);

    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.blockRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => ref
            .read(navigationProvider.notifier)
            .navigateTo(NavigationTab.debts),
        child: Padding(
          padding: AppTheme.blockPadding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _side(
                  context,
                  'Owed to you',
                  owed,
                  owedLate,
                  calm.positive,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _side(
                  context,
                  'You owe',
                  owe,
                  oweLate,
                  Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _side(
    BuildContext context,
    String label,
    double amount,
    int late,
    Color color,
  ) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            AppFormatters.formatCurrency(amount),
            style: theme.textTheme.headlineSmall?.copyWith(
              color: amount > 0 ? color : muted,
            ),
          ),
        ),
        if (late > 0)
          Text(
            '$late late',
            style: theme.textTheme.bodySmall?.copyWith(
              color: CalmColors.of(context).warning,
            ),
          ),
      ],
    );
  }
}

/// Desktop: the five biggest everyday categories. Rent would top this list
/// every month and say nothing about the spending you choose.
class _WhereItWent extends ConsumerWidget {
  const _WhereItWent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final totals = <String, double>{};
    for (final e
        in ref
            .watch(cycleExpensesProvider)
            .where((e) => e.userId == userId)
            .ofKind(ref.watch(categoryKindsProvider), CategoryKind.everyday)) {
      totals[e.category] = (totals[e.category] ?? 0) + e.amount;
    }
    // A fully refunded category is not a bar; the cycle total still counts it.
    final top = totals.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (top.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Where it went',
            action: 'Insights',
            onAction: () => ref
                .read(navigationProvider.notifier)
                .navigateTo(NavigationTab.insights),
          ),
          const SizedBox(height: 4),
          CategoryBreakdown(categories: top.take(5).toList()),
        ],
      ),
    );
  }
}

/// Desktop: who owes you, most first.
class _PeopleColumn extends ConsumerWidget {
  const _PeopleColumn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final people = ref
        .watch(peopleBalancesProvider)
        .where((p) => p.net > 0)
        .take(4)
        .toList();
    if (people.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'People owe you',
          action: 'Debts',
          onAction: () => ref
              .read(navigationProvider.notifier)
              .navigateTo(NavigationTab.debts),
        ),
        const SizedBox(height: 4),
        Material(
          color: Colors.transparent,
          child: Column(
            children: [
              for (final p in people)
                InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PersonLedgerScreen(person: p.name),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          AppFormatters.formatCurrency(p.net),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tells the user a newer build exists, once per version.
///
/// Sideloaded apps have nothing to nag them, so an update used to be found only
/// by wandering into Settings. Dismissing records the version, so this stays
/// quiet until there's a genuinely newer one — and the Settings row remains the
/// way back to it.
class _UpdatePrompt extends ConsumerStatefulWidget {
  const _UpdatePrompt();

  @override
  ConsumerState<_UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends ConsumerState<_UpdatePrompt> {
  static const _key = 'updatePromptDismissedFor';

  String? _dismissedFor() {
    try {
      return Hive.box(kLocalPrefsBox).get(_key)?.toString();
    } catch (_) {
      return null;
    }
  }

  void _dismiss(String version) {
    try {
      Hive.box(kLocalPrefsBox).put(_key, version);
    } catch (_) {
      // Preference only — worst case it asks once more.
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final release = ref.watch(updateAvailableProvider).valueOrNull;
    if (!shouldPromptForUpdate(release, _dismissedFor())) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(AppTheme.blockInset, 12, 12, 12),
        child: Row(
          children: [
            Icon(AppIcons.circleArrowUp, size: 18, color: cs.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Lekha v${release!.version} is available',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _dismiss(release.version),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => runAppUpdate(context, release),
              child: const Text('Update'),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _CycleRollPrompt extends ConsumerWidget {
  const _CycleRollPrompt();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    if (!settings.cycleRollDue()) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final started = settings.currentCycleStartDate;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Start a new cycle?',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'This one began ${DateFormat('d MMM').format(started)}'
              '${_cycleAge(started)}. '
              'Starting a new one archives it to History.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SmsActionPill(
                  label: 'Choose date',
                  primary: true,
                  onTap: () => _start(context, ref),
                ),
                const SizedBox(width: 8),
                SmsActionPill(
                  label: 'Not yet',
                  onTap: () =>
                      ref.read(settingsProvider.notifier).dismissCyclePrompt(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final settings = ref.read(settingsProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final suggested = settings.expectedCycleRollDate;
    final picked = await showDatePicker(
      context: context,
      // Defaults to the salary day, but the real credit date wins.
      initialDate: (suggested == null || suggested.isAfter(today))
          ? today
          : suggested,
      firstDate: settings.currentCycleStartDate,
      lastDate: today,
      helpText: 'Salary credited on',
    );
    if (picked == null || !context.mounted) return;
    await ref
        .read(settingsProvider.notifier)
        .resetSalaryCycle(startDate: picked);
    if (!context.mounted) return;
    await showCycleResetRecap(context, ref);
  }
}

/// " — 3 days ago", or nothing at all on the day it started.
///
/// The old line said "1 days ago", and "0 days ago" for a cycle begun this
/// morning, which reads like a bug even though the number was right.
String _cycleAge(DateTime started) {
  final days = DateTime.now().difference(started).inDays;
  if (days <= 0) return ', today';
  return ' — $days ${AppFormatters.plural(days, 'day', 'days')} ago';
}

/// A line under the header, shown only when there is something to say: the
/// stage while a sync runs, and the reason plus a way back when one failed.
/// Silence the rest of the time — a permanent "everything is fine" banner is
/// just something to learn to ignore.
class _SyncStatusLine extends ConsumerWidget {
  const _SyncStatusLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    return SyncStatusLine(
      isSyncing: sync.isSyncing,
      status: sync.status,
      error: sync.error,
      onRetry: () => syncWithFeedback(ref),
    );
  }
}

/// A line under the header, shown only when there is something to say: the
/// stage while a sync runs, and the reason plus a way back when one failed.
/// Silence the rest of the time — a permanent "everything is fine" banner is
/// just something to learn to ignore.
///
/// Takes plain values rather than reading the provider so it can be rendered
/// in a test; the state it shows only exists mid-sync on a signed-in account,
/// which is not reachable from a harness.
class SyncStatusLine extends StatelessWidget {
  final bool isSyncing;
  final String status;
  final String? error;
  final VoidCallback onRetry;

  const SyncStatusLine({
    super.key,
    required this.isSyncing,
    required this.status,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final failed = !isSyncing && error != null;
    if (!isSyncing && !failed) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Row(
        children: [
          if (isSyncing)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: cs.onSurfaceVariant,
              ),
            )
          else
            Icon(AppIcons.circleAlert, size: 14, color: cs.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isSyncing
                  ? (status.isEmpty ? 'Syncing…' : status)
                  : 'Sync failed — your data is safe on this device',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: failed ? cs.error : cs.onSurfaceVariant,
              ),
            ),
          ),
          if (failed)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
              ),
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
