import 'package:flutter/material.dart';

import '../../../models/debt/person_balance.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/metric_tile.dart';
import '../models/debt_models.dart';

class DebtOverviewPanel extends StatelessWidget {
  final DebtSummary summary;
  final DebtOverdueStats overdueStats;
  final List<PersonBalance> topDebtors;
  final List<PersonBalance> topCreditors;

  final bool isWide;

  const DebtOverviewPanel({
    super.key,
    required this.summary,
    required this.overdueStats,
    required this.topDebtors,
    required this.topCreditors,
    this.isWide = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final lists = [
      if (topDebtors.isNotEmpty)
        _BalanceList(
          title: 'Owe you most',
          entries: topDebtors,
          amountSelector: (entry) => entry.receivableTotal,
        ),
      if (topCreditors.isNotEmpty)
        _BalanceList(
          title: 'You owe most',
          entries: topCreditors,
          amountSelector: (entry) => entry.payableTotal,
        ),
    ];
    final tiles = [
      MetricTile(
        label: 'Owed to you',
        value: AppFormatters.formatCurrency(summary.totalReceivables),
      ),
      MetricTile(
        label: 'You owe',
        value: AppFormatters.formatCurrency(summary.totalPayables),
        valueColor: colorScheme.error,
      ),
      MetricTile(
        label: 'Difference',
        value: AppFormatters.formatCurrency(summary.netBalance),
        valueColor: summary.netBalance >= 0
            ? colorScheme.tertiary
            : colorScheme.error,
      ),
      MetricTile(
        label: 'Paid back',
        value: AppFormatters.formatCurrency(summary.settledAmount),
      ),
      MetricTile(
        label: 'Late to you',
        value: overdueStats.overdueReceivablesCount == 0
            ? 'None'
            : AppFormatters.formatCurrency(
                overdueStats.overdueReceivablesTotal,
              ),
        valueColor: overdueStats.overdueReceivablesCount > 0
            ? colorScheme.error
            : null,
      ),
      MetricTile(
        label: 'Late from you',
        value: overdueStats.overduePayablesCount == 0
            ? 'None'
            : AppFormatters.formatCurrency(overdueStats.overduePayablesTotal),
        valueColor: overdueStats.overduePayablesCount > 0
            ? colorScheme.error
            : null,
      ),
      MetricTile(
        label: 'People who owe you',
        value: summary.activeDebtors.toString(),
      ),
      MetricTile(
        label: 'People you owe',
        value: summary.activeCreditors.toString(),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Grid(columns: isWide ? 4 : 2, children: tiles),
        if (lists.isNotEmpty) ...[
          const SizedBox(height: 20),
          _Grid(columns: isWide ? 2 : 1, children: lists),
        ],
      ],
    );
  }
}

/// Equal columns, whatever is in them.
class _Grid extends StatelessWidget {
  final int columns;
  final List<Widget> children;

  const _Grid({required this.columns, required this.children});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var row = 0; row < children.length; row += columns) ...[
        if (row > 0) const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = row; i < row + columns; i++) ...[
              if (i > row) const SizedBox(width: AppTheme.columnGap),
              Expanded(
                child: i < children.length
                    ? children[i]
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      ],
    ],
  );
}

class _BalanceList extends StatelessWidget {
  final String title;
  final List<PersonBalance> entries;
  final double Function(PersonBalance) amountSelector;

  const _BalanceList({
    required this.title,
    required this.entries,
    required this.amountSelector,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ...entries.take(3).map((entry) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.person,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  AppFormatters.formatCurrency(amountSelector(entry)),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
