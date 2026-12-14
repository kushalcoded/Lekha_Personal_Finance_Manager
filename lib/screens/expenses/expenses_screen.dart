import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_icons.dart';
import '../../models/expense/expense_model.dart';
import '../../navigation/floating_glass_nav.dart';
import '../../providers/storage/storage_providers.dart';
import '../../providers/sync/sync_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/glass.dart';
import '../review/review_screen.dart' show ReviewLink;
import 'providers/expenses_providers.dart';
import 'recurring_screen.dart';
import 'utils/screenshot_picker.dart';
import 'widgets/add_expense_modal.dart';
import 'widgets/edit_expense_modal.dart';
import 'widgets/expense_details_sheet.dart';
import 'widgets/expense_filters_sheet.dart';
import 'widgets/expense_row.dart';
import 'widgets/expenses_widgets.dart';
import '../../widgets/common/top_notice.dart';

/// Expenses — the transaction ledger.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  /// Desktop master-detail: the expense shown in the right pane.
  String? _selectedExpenseId;

  @override
  Widget build(BuildContext context) {
    final filterState = ref.watch(expensesListProvider);
    final expensesState = ref.watch(expensesProvider);
    final groupedExpenses = ref.watch(groupedExpensesProvider);
    final categories = ref.watch(expenseCategoriesProvider);
    final stats = ref.watch(expenseStatsProvider);
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Expenses')),
      body: expensesState.isLoading
          ? const Center(child: CircularProgressIndicator())
          : _wideWrap(
              isWide,
              expensesState.expenses,
              RefreshIndicator(
                onRefresh: () => ref.read(syncProvider.notifier).syncNow(),
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          isWide ? AppTheme.columnGap / 2 : 16,
                          4,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppFormatters.formatCurrency(stats.total),
                              style: Theme.of(context).textTheme.headlineLarge,
                            ),
                            Text(
                              [
                                'spent this cycle',
                                if (stats.moved.abs() >= 0.01)
                                  '${AppFormatters.formatCurrency(stats.moved)}'
                                      ' moved or invested',
                              ].join(' · '),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 14),
                            const ReviewLink(),
                            ExpenseSearchBar(
                              onSearch: (query) => ref
                                  .read(expensesListProvider.notifier)
                                  .search(query),
                              onFilterTapped: () => showExpenseFiltersSheet(
                                context,
                                categories: categories,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ActionChip(
                                  avatar: const Icon(AppIcons.repeat),
                                  label: const Text('Recurring'),
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const RecurringScreen(),
                                    ),
                                  ),
                                ),
                                ActionChip(
                                  avatar: const Icon(AppIcons.imagePlus),
                                  label: const Text('Add from a screenshot'),
                                  onPressed: () =>
                                      importPaymentScreenshots(ref),
                                ),
                              ],
                            ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: filterState.hasActiveFilters
                                  ? Padding(
                                      key: const ValueKey('active-filters'),
                                      padding: const EdgeInsets.only(top: 12),
                                      child: _ActiveFilters(
                                        filterState: filterState,
                                        notifier: ref.read(
                                          expensesListProvider.notifier,
                                        ),
                                        onClearAll: () => ref
                                            .read(expensesListProvider.notifier)
                                            .clearAllFilters(),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (groupedExpenses.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: EmptyExpensesState(
                            title: filterState.hasActiveFilters
                                ? 'No expenses match your filters'
                                : 'No expenses yet',
                            message: filterState.hasActiveFilters
                                ? 'Try clearing or adjusting your filters.'
                                : 'Tap + to add your first expense.',
                            primaryLabel: filterState.hasActiveFilters
                                ? 'Clear Filters'
                                : 'Add Expense',
                            onPrimaryPressed: filterState.hasActiveFilters
                                ? () => ref
                                      .read(expensesListProvider.notifier)
                                      .clearAllFilters()
                                : () => showAddExpenseModal(context),
                          ),
                        ),
                      )
                    else
                      SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final group = groupedExpenses[index];
                          return Padding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              index == 0 ? 6 : 18,
                              isWide ? AppTheme.columnGap / 2 : 16,
                              0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SectionTitle(
                                  AppFormatters.formatDay(group.date),
                                  trailing: AppFormatters.formatCurrency(
                                    group.total,
                                  ),
                                ),
                                for (final expense in group.expenses)
                                  Dismissible(
                                    key: ValueKey(expense.id),
                                    direction: DismissDirection.endToStart,
                                    confirmDismiss: (_) =>
                                        _confirmDelete(expense),
                                    background: const _DismissBackground(),
                                    child: ExpenseRow(
                                      expense: expense,
                                      onTap: () => _showDetails(expense),
                                      selected:
                                          isWide &&
                                          _selectedExpenseId == expense.id,
                                      onEdit: isWide
                                          ? () => showEditExpenseModal(
                                              context,
                                              expense: expense,
                                            )
                                          : null,
                                      onDelete: isWide
                                          ? () => _confirmDelete(expense)
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }, childCount: groupedExpenses.length),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: isWide ? 24 : kNavBottomInset),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// Desktop: pin the list into a fixed-width master column with the selected
  /// expense in a live detail pane beside it. Narrow screens get [list] as-is.
  Widget _wideWrap(bool isWide, List<Expense> all, Widget list) {
    if (!isWide) return list;
    final matches = all.where((e) => e.id == _selectedExpenseId);
    final selected = matches.isEmpty ? null : matches.first;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.columnGap / 2,
              4,
              16,
              24,
            ),
            child: selected == null
                ? GlassCard(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'Choose an expense to see its details',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : GlassCard(
                    padding: EdgeInsets.zero,
                    child: ExpenseDetailsContent(
                      inline: true,
                      expense: selected,
                      onEdit: () =>
                          showEditExpenseModal(context, expense: selected),
                      onDelete: () => _confirmDelete(selected),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  void _showDetails(Expense expense) {
    // Desktop: select into the detail pane instead of opening a sheet.
    if (MediaQuery.sizeOf(context).width >= kWideBreakpoint) {
      setState(() => _selectedExpenseId = expense.id);
      return;
    }
    showExpenseDetailsSheet(
      context: context,
      expense: expense,
      onEdit: () => showEditExpenseModal(context, expense: expense),
      onDelete: () => _confirmDelete(expense),
    );
  }

  Future<bool> _confirmDelete(Expense expense) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete expense?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _deleteExpenseWithUndo(expense);
      return true;
    }
    return false;
  }

  /// Awaited, so "Expense deleted" is only ever said about an expense that was
  /// actually deleted. This used to fire the delete unawaited and announce it
  /// immediately — a failed write left the row on screen under a snackbar
  /// claiming it was gone, offering an Undo for something that never happened.
  Future<void> _deleteExpenseWithUndo(Expense expense) async {
    try {
      await ref.read(expensesProvider.notifier).deleteExpense(expense.id);
    } catch (e) {
      showNotice('Could not delete that expense: $e');
      return;
    }
    showNotice(
      'Expense deleted',
      actionLabel: 'Undo',
      onAction: () async {
        try {
          await ref.read(expensesProvider.notifier).addExpense(expense);
        } catch (e) {
          showNotice('Could not undo that: $e');
        }
      },
    );
  }
}

class _DismissBackground extends StatelessWidget {
  const _DismissBackground();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.error.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: Alignment.centerRight,
      child: Icon(AppIcons.trash2, color: colorScheme.error),
    );
  }
}

class _ActiveFilters extends StatelessWidget {
  final ExpensesListState filterState;
  final ExpensesListNotifier notifier;
  final VoidCallback onClearAll;

  const _ActiveFilters({
    required this.filterState,
    required this.notifier,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      ...filterState.selectedFilters.map(
        (category) => CategoryFilterChip(
          label: category,
          isSelected: true,
          onSelected: () => notifier.filterByCategory(category),
        ),
      ),
    ];

    if (filterState.dateRange != null) {
      final range = filterState.dateRange!;
      final startLabel = AppFormatters.formatDate(
        range.start,
        format: 'MMM dd',
      );
      final endLabel = AppFormatters.formatDate(range.end, format: 'MMM dd');
      chips.add(
        Chip(
          label: Text('Date: $startLabel - $endLabel'),
          onDeleted: () => notifier.setDateRange(null),
        ),
      );
    }

    return Row(
      children: [
        Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: chips)),
        TextButton(onPressed: onClearAll, child: const Text('Clear')),
      ],
    );
  }
}
