import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/category/expense_category.dart';
import '../../../models/expense/expense_model.dart';
import '../../../providers/categories/category_providers.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/blocks.dart';
import '../utils/expense_helpers.dart';

/// One expense in a list: Home, Expenses, and a person's history all use it.
class ExpenseRow extends ConsumerStatefulWidget {
  final Expense expense;
  final VoidCallback? onTap;

  /// Where there is no day heading above the row to say it.
  final bool showDate;

  /// Desktop: the row whose details are open beside the list. Hovering reveals
  /// edit and delete, which a phone does by swiping.
  final bool selected;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ExpenseRow({
    super.key,
    required this.expense,
    this.onTap,
    this.showDate = false,
    this.selected = false,
    this.onEdit,
    this.onDelete,
  });

  @override
  ConsumerState<ExpenseRow> createState() => _ExpenseRowState();
}

class _ExpenseRowState extends ConsumerState<ExpenseRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final positive = CalmColors.of(context).positive;
    final expense = widget.expense;
    final kind = ref.watch(categoryKindsProvider).of(expense.category);

    // A refund is a negative expense, which reads as a mistake without the
    // word. The other tags say why a row is not in the spending total; bills
    // carry none, being spending like anything else.
    final isRefund = expense.amount < 0;
    final isIncome = kind == CategoryKind.income;
    final tag = isRefund
        ? 'Refund'
        : kind == CategoryKind.committed
        ? null
        : kind.tag?.toLowerCase();
    final title = expense.description?.trim() ?? '';
    final details = [
      if (title.isNotEmpty) expense.category,
      ?expensePaymentMethod(expense),
      ?tag,
      if (widget.showDate) AppFormatters.formatDay(expense.date),
    ].join(' · ');
    final money = AppFormatters.formatCurrency(expense.amount.abs());

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: widget.selected ? AppTheme.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.onEdit == null ? 0 : 8,
              vertical: 8,
            ),
            child: Row(
              children: [
                CategoryBadge(expense.category),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title.isEmpty ? expense.category : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_hover && widget.onEdit != null) ...[
                  IconButton(
                    onPressed: widget.onEdit,
                    tooltip: 'Edit',
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                  IconButton(
                    onPressed: widget.onDelete,
                    tooltip: 'Delete',
                    color: cs.error,
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  ),
                ],
                const SizedBox(width: 10),
                Text(
                  isRefund || isIncome ? '+$money' : money,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: isRefund || isIncome ? positive : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
