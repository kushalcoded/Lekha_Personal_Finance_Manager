import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_icons.dart';
import '../../core/navigation/navigation_models.dart';
import '../../core/navigation/navigation_provider.dart';
import '../../navigation/floating_glass_nav.dart';
import '../../providers/ai_providers.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/budget/budget_providers.dart';
import '../../providers/spread/spread_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/ai_text.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/form_bits.dart';
import '../../widgets/common/glass.dart';
import '../../widgets/common/segmented_scope.dart';
import '../dashboard/widgets/category_breakdown.dart';
import '../history_screen.dart';
import 'models/analytics_models.dart';
import 'providers/analytics_providers.dart';
import 'providers/debt_analytics_providers.dart';
import 'widgets/ai_summary_card.dart';
import 'widgets/analytics_charts.dart';
import 'widgets/debt_overview_panel.dart';
import 'widgets/net_balance_trend_chart.dart';

/// Insights: what the spending adds up to, said plainly first and charted
/// after.
class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(analyticsScopeProvider);
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;

    const side = [_OtherMoney(), _MonthByMonth(), _HowPaid()];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Insights'),
        actions: [
          TextButton.icon(
            icon: const Icon(AppIcons.history, size: 20),
            label: const Text('Past cycles'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      // Swipe through the scopes, then out to the neighbouring tab once there
      // is nowhere left to go. Horizontal-only, so it never competes with the
      // vertical scroll; the velocity threshold keeps a lazy diagonal drag
      // from doing anything at all.
      body: GestureDetector(
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity ?? 0;
          if (velocity.abs() < 240) return;
          final forward = velocity < 0;
          final next = adjacentScope(scope, forward: forward);
          if (next != scope) {
            ref.read(analyticsScopeProvider.notifier).setScope(next);
            return;
          }
          // Already at the first or last scope — the swipe belongs to the tabs.
          const tabs = NavigationTab.values;
          final index =
              tabs.indexOf(NavigationTab.insights) + (forward ? 1 : -1);
          if (index < 0 || index >= tabs.length) return;
          ref.read(navigationProvider.notifier).navigateTo(tabs[index]);
        },
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            isWide ? 32 : 16 + kNavBottomInset,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Above everything it governs.
              SegmentedScope<AnalyticsScope>(
                values: AnalyticsScope.values,
                selected: scope,
                onChanged: ref.read(analyticsScopeProvider.notifier).setScope,
                label: (value) => value.label,
                shortLabel: (value) => value.shortLabel,
              ),
              const SizedBox(height: 14),
              const _Headline(),
              const SizedBox(height: 20),
              _AiSummary(scope: scope),
              // Both columns open with a heading, so they start level.
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(child: _Categories()),
                    const SizedBox(width: AppTheme.columnGap),
                    Expanded(child: _column(side)),
                  ],
                )
              else ...[
                const _Categories(),
                ...side,
              ],
              const _MoreCharts(),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );
}

/// The period in one number and two sentences.
class _Headline extends ConsumerWidget {
  const _Headline();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final scope = ref.watch(analyticsScopeProvider);
    final summary = ref.watch(analyticsSummaryProvider(userId));
    final days = ref.watch(analyticsScopeDaysProvider);
    final money = AppFormatters.formatCurrency;
    // A spread payment counts here a month at a time, and whole on Home. Say
    // so, or the two figures for one month read as a bug.
    final spread = ref
        .watch(analyticsScopedAllProvider(userId))
        .any(isSpreadSlice);

    return HeroBlock(
      label: switch (scope) {
        AnalyticsScope.cycle => 'Spent this cycle',
        AnalyticsScope.days30 => 'Spent in the last 30 days',
        AnalyticsScope.months12 => 'Spent in the last 12 months',
      },
      value: money(summary.totalSpent),
      caption: summary.totalSpent <= 0
          ? 'Nothing spent here yet.'
          : [
              'That is ${money(summary.averageDaily.roundToDouble())} a day, '
                  'not counting bills.',
              if (summary.topCategory case final top?)
                'Most went on ${top.category}.',
              if (scope == AnalyticsScope.cycle) ?_pace(ref, userId, days),
              if (spread) 'Payments you spread are counted by month.',
            ].join(' '),
    );
  }

  /// Where the budget ends up if nothing changes. Only while it can still be
  /// true: it assumes a month, and a cycle left open longer has passed that.
  String? _pace(WidgetRef ref, String userId, int days) {
    final metrics = ref.watch(budgetMetricsProvider(userId));
    if (!metrics.hasBudget || days < 3 || days > 31) return null;
    final ends = ref
        .watch(budgetIntelligenceProvider(userId))
        .projectedMonthEndSpend;
    final money = AppFormatters.formatCurrency;
    return 'At this pace you will end near ${money(ends.roundToDouble())} of '
        'your ${money(metrics.budget)} budget.';
  }
}

/// Two or three points for this cycle, or a paragraph for longer periods.
class _AiSummary extends ConsumerWidget {
  final AnalyticsScope scope;

  const _AiSummary({required this.scope});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    if (scope == AnalyticsScope.cycle) {
      return AiSummaryCard(
        aiSummary: ref.watch(dashboardAiSummaryProvider(userId)),
        bottomGap: 20,
      );
    }
    final text = ref
        .watch(analyticsAiSummaryProvider(userId))
        .valueOrNull
        ?.trim();
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlassCard(child: AiText(text)),
    );
  }
}

class _Categories extends ConsumerStatefulWidget {
  const _Categories();

  @override
  ConsumerState<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends ConsumerState<_Categories> {
  static const _few = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final stats = [
      for (final s in ref.watch(analyticsCategoryStatsProvider(userId)))
        MapEntry(s.category, s.amount),
    ];
    if (stats.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Where it went'),
          CategoryBreakdown(
            categories: _all ? stats : stats.take(_few).toList(),
          ),
          if (stats.length > _few)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: flushTextButton,
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Show fewer' : 'Show all ${stats.length}'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Money the headline leaves out on purpose: bills are not a choice, and
/// investments, transfers and income are not spending.
class _OtherMoney extends ConsumerWidget {
  const _OtherMoney();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final split = ref.watch(analyticsKindStatsProvider(userId));
    final due = ref.watch(analyticsScopeProvider) == AnalyticsScope.cycle
        ? ref.watch(budgetMetricsProvider(userId)).committedPlanned
        : 0.0;
    final money = AppFormatters.formatCurrency;
    final positive = CalmColors.of(context).positive;

    final rows = [
      if (split.committed > 0 || due > 0)
        _MoneyRow(
          'Bills',
          money(split.committed),
          note: due > 0 ? '${money(due)} still to pay' : null,
        ),
      if (split.invested > 0)
        _MoneyRow('Invested', money(split.invested), color: positive),
      if (split.moved > 0)
        _MoneyRow(
          'Moved',
          money(split.moved),
          note: 'Between your own accounts',
        ),
      if (split.income > 0)
        _MoneyRow('Came in', money(split.income), color: positive),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Bills and the rest'),
          GlassCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.blockInset,
              vertical: 8,
            ),
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }
}

class _MoneyRow extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final Color? color;

  const _MoneyRow(this.label, this.value, {this.note, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.titleMedium),
                if (note != null)
                  Text(
                    note!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthByMonth extends ConsumerWidget {
  const _MonthByMonth();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final totals = ref.watch(analyticsMonthlyTotalsProvider(userId));
    // One bar compares with nothing.
    if (totals.where((m) => m.total > 0).length < 2) {
      return const SizedBox.shrink();
    }
    return _Chart(
      title: 'Month by month',
      child: MonthlySpendingBarChart(data: totals),
    );
  }
}

class _HowPaid extends ConsumerWidget {
  const _HowPaid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final stats = ref.watch(analyticsPaymentMethodStatsProvider(userId));
    if (stats.isEmpty) return const SizedBox.shrink();
    return _Chart(
      title: 'How you paid',
      child: PaymentMethodBreakdown(stats: stats),
    );
  }
}

class _Chart extends StatelessWidget {
  final String title;
  final Widget child;

  const _Chart({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        GlassCard(
          padding: const EdgeInsets.all(AppTheme.blockInset),
          child: child,
        ),
      ],
    ),
  );
}

/// The slower questions, closed until asked for.
class _MoreCharts extends ConsumerStatefulWidget {
  const _MoreCharts();

  @override
  ConsumerState<_MoreCharts> createState() => _MoreChartsState();
}

class _MoreChartsState extends ConsumerState<_MoreCharts> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          style: flushTextButton,
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? AppIcons.chevronUp : AppIcons.chevronDown),
          label: Text(_open ? 'Fewer charts' : 'More charts'),
        ),
        if (_open) ...[const SizedBox(height: 8), _charts()],
      ],
    );
  }

  Widget _charts() {
    final userId = ref.watch(currentUserIdProvider) ?? '';
    final scope = ref.watch(analyticsScopeProvider);
    bool moving(List<TrendPoint> points) => points.any((p) => p.total != 0);
    final debtTrend = ref.watch(debtTrendProvider(userId));
    final settled = ref.watch(monthlySettlementTotalsProvider(userId));

    final charts = [
      _Chart(
        title: scope == AnalyticsScope.months12
            ? 'Over the year'
            : 'Day by day',
        child: SpendingTrendLineChart(
          points: ref.watch(analyticsTrendProvider(userId)),
          period: scope == AnalyticsScope.months12 ? 'year' : 'month',
        ),
      ),
      if (moving(debtTrend))
        _Chart(
          title: 'Debts over time',
          child: NetBalanceTrendChart(points: debtTrend),
        ),
      if (settled.any((m) => m.total > 0))
        _Chart(
          title: 'Debts paid back',
          child: MonthlySpendingBarChart(data: settled),
        ),
    ];

    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;
    final numbers = _Chart(
      title: 'Debts in numbers',
      child: DebtOverviewPanel(
        isWide: isWide,
        summary: ref.watch(debtSummaryProvider(userId)),
        overdueStats: ref.watch(debtOverdueStatsProvider(userId)),
        topDebtors: ref.watch(topDebtorsBalanceProvider(userId)),
        topCreditors: ref.watch(topCreditorsBalanceProvider(userId)),
      ),
    );
    if (!isWide) return Column(children: [...charts, numbers]);
    // In pairs, all charts being equally tall; an odd one out gets the row.
    return Column(
      children: [
        for (var i = 0; i < charts.length; i += 2)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: charts[i]),
              if (i + 1 < charts.length) ...[
                const SizedBox(width: AppTheme.columnGap),
                Expanded(child: charts[i + 1]),
              ],
            ],
          ),
        numbers,
      ],
    );
  }
}
