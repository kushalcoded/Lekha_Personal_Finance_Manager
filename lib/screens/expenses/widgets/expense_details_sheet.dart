import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_icons.dart';
import '../../../models/expense/expense_model.dart';
import '../../../providers/spread/spread_providers.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/blocks.dart';
import '../utils/expense_helpers.dart';
import 'refund_sheet.dart';

Future<void> showExpenseDetailsSheet({
  required BuildContext context,
  required Expense expense,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
}) {
  final isDesktop = MediaQuery.of(context).size.width >= 900;

  if (isDesktop) {
    return showDialog<void>(
      context: context,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          backgroundColor: colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ExpenseDetailsContent(
              expense: expense,
              onEdit: onEdit,
              onDelete: onDelete,
            ),
          ),
        );
      },
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) {
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SafeArea(
          top: false,
          child: ExpenseDetailsContent(
            expense: expense,
            onEdit: onEdit,
            onDelete: onDelete,
          ),
        ),
      );
    },
  );
}

class ExpenseDetailsContent extends ConsumerWidget {
  final Expense expense;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// True when embedded in the desktop master-detail pane: no close button,
  /// and actions don't pop (there is no sheet/dialog to dismiss).
  final bool inline;

  const ExpenseDetailsContent({
    super.key,
    required this.expense,
    required this.onEdit,
    required this.onDelete,
    this.inline = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final spreadMonths = ref.watch(spreadExpensesProvider)[expense.id] ?? 1;
    final note = expense.description?.trim() ?? '';
    final method = expensePaymentMethod(expense);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CategoryBadge(expense.category),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  expense.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (!inline)
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(AppIcons.x),
                  tooltip: 'Close',
                ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              AppFormatters.formatCurrency(expense.amount.abs()),
              style: theme.textTheme.displaySmall?.copyWith(height: 1.2),
            ),
          ),
          const SizedBox(height: 14),
          if (expense.amount < 0)
            const _DetailRow(label: 'Kind', value: 'Refund'),
          if (note.isNotEmpty) _DetailRow(label: 'Note', value: note),
          _DetailRow(
            label: 'Date',
            value: AppFormatters.formatDay(expense.date),
          ),
          if (method != null) _DetailRow(label: 'Paid with', value: method),
          // Only when it applies: it explains why Insights and Home can show
          // different amounts for the month this was paid.
          if (spreadMonths > 1)
            _DetailRow(
              label: 'Spread over',
              value: '$spreadMonths months (in Insights)',
            ),
          _DetailRow(
            label: 'Added',
            value: AppFormatters.formatDay(expense.createdAt),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: () {
                  if (!inline) Navigator.of(context).pop();
                  onDelete();
                },
                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                child: const Text('Delete'),
              ),
              // Only on money that went out — refunding a refund is not a
              // thing, and income comes back through its own entry.
              if (expense.amount > 0) ...[
                const SizedBox(width: 4),
                TextButton(
                  onPressed: () {
                    if (!inline) Navigator.of(context).pop();
                    showRefundSheet(context, expense);
                  },
                  child: const Text('Refund'),
                ),
              ],
              const Spacer(),
              FilledButton(
                onPressed: () {
                  if (!inline) Navigator.of(context).pop();
                  onEdit();
                },
                child: const Text('Edit'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
