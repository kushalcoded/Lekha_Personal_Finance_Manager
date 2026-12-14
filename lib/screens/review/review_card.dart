import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_icons.dart';
import '../../core/constants/category_styles.dart';
import '../../models/category/expense_category.dart';
import '../../models/expense/expense_model.dart';
import '../../models/pending/pending_transaction.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/categories/category_providers.dart';
import '../../providers/payment/payment_method_providers.dart';
import '../../providers/sms/sms_providers.dart';
import '../../providers/storage/storage_providers.dart';
import '../../services/storage/hive_service.dart' show kLocalPrefsBox;
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/form_bits.dart';
import '../../widgets/common/top_notice.dart';
import '../expenses/providers/expenses_providers.dart';
import '../expenses/utils/expense_helpers.dart';
import '../expenses/widgets/add_expense_modal.dart';
import '../settings/providers/settings_providers.dart';

/// The categories to offer for a payment: where this shop went last time, then
/// the ones used most. [usual] is that last time, if there was one.
({String? usual, List<String> offered}) suggestedCategories({
  required String? lastTime,
  required Iterable<Expense> history,
  required List<String> available,
  required bool Function(String category) isEveryday,
  int count = 3,
}) {
  final uses = <String, int>{};
  for (final e in history) {
    uses[e.category] = (uses[e.category] ?? 0) + 1;
  }
  final ranked = available.where(isEveryday).toList()
    ..sort((a, b) => (uses[b] ?? 0).compareTo(uses[a] ?? 0));
  final usual = available.contains(lastTime) ? lastTime : null;
  return (usual: usual, offered: {?usual, ...ranked}.take(count).toList());
}

/// What each shop was filed under last time. Kept on this device only: shop
/// names are deliberately not stored with the expense or sent anywhere.
class _ShopMemory {
  static const _limit = 300;

  static String _key(String userId) => 'shopCategories:$userId';

  static Map<String, String> _all(String userId) {
    if (!Hive.isBoxOpen(kLocalPrefsBox)) return {};
    final raw = Hive.box(kLocalPrefsBox).get(_key(userId));
    return raw is Map
        ? raw.map((k, v) => MapEntry(k.toString(), v.toString()))
        : {};
  }

  static String? recall(String userId, String? shop) =>
      shop == null ? null : _all(userId)[shop.toLowerCase()];

  static void remember(String userId, String? shop, String category) {
    if (shop == null || !Hive.isBoxOpen(kLocalPrefsBox)) return;
    final all = _all(userId)
      ..remove(shop.toLowerCase())
      ..[shop.toLowerCase()] = category;
    while (all.length > _limit) {
      all.remove(all.keys.first);
    }
    Hive.box(kLocalPrefsBox).put(_key(userId), all);
  }
}

/// One payment waiting for a decision. With a category picked, Add saves it on
/// the spot; without one, it opens the full form.
class ReviewCard extends ConsumerStatefulWidget {
  final PendingTransaction txn;

  /// Null unless the list is in choosing mode.
  final bool? chosen;
  final VoidCallback? onChoose;

  const ReviewCard({super.key, required this.txn, this.chosen, this.onChoose});

  @override
  ConsumerState<ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends ConsumerState<ReviewCard> {
  String? _picked;
  bool _saving = false;

  PendingTransaction get _txn => widget.txn;
  String get _userId => ref.read(currentUserIdProvider) ?? localUserId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final kinds = ref.watch(categoryKindsProvider);
    final suggestions = suggestedCategories(
      lastTime: _ShopMemory.recall(_userId, _txn.merchant),
      history: ref.watch(expensesProvider).expenses,
      available: ref.watch(expenseCategoriesProvider),
      isEveryday: (c) => kinds.of(c) == CategoryKind.everyday,
    );
    final picked = _picked ?? suggestions.usual;
    final choosing = widget.chosen != null;
    final bank = smsSenderLabel(_txn.rawBody);

    return Material(
      color: widget.chosen == true ? AppTheme.surface2 : AppTheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.blockRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: choosing ? widget.onChoose : () => _openForm(picked),
        onLongPress: widget.onChoose,
        child: Padding(
          padding: AppTheme.blockPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (choosing) ...[
                    Icon(
                      widget.chosen! ? AppIcons.circleCheck : AppIcons.circle,
                      size: 22,
                      color: widget.chosen! ? theme.colorScheme.primary : muted,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      bank,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('d MMM, h:mm a').format(_txn.dateTime),
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  AppFormatters.formatIn(_txn.amount, _txn.currency),
                  style: theme.textTheme.headlineLarge?.copyWith(height: 1.15),
                ),
              ),
              // Always there, so cards side by side stay equally tall.
              Text(
                _txn.merchant ?? 'No shop name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: _txn.merchant == null ? muted : null,
                ),
              ),
              // Hidden, not removed, while choosing: removing it shrinks every
              // card, and the one under your finger slides away.
              Visibility(
                visible: !choosing,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final category in {
                          ...suggestions.offered,
                          ?picked,
                        })
                          ChoicePill(
                            label: category,
                            icon: CategoryStyles.of(category).icon,
                            selectedColor: CategoryStyles.of(category).color,
                            selected: category == picked,
                            onTap: () => setState(() => _picked = category),
                          ),
                        ChoicePill(
                          label: 'More',
                          selected: false,
                          onTap: () => _openForm(null),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: _saving ? null : () => _add(picked),
                            child: Text(
                              picked == null ? 'Add' : 'Add to $picked',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _ignore,
                          style: TextButton.styleFrom(foregroundColor: muted),
                          child: const Text('Ignore'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _add(String? category) async {
    // A payment in another currency needs its amount typed in, so it always
    // goes through the form.
    final home = ref.read(settingsProvider).currency;
    if (category == null || _txn.currency != home) return _openForm(category);

    setState(() => _saving = true);
    // Read now: the card is gone by the time Undo is pressed.
    final expenses = ref.read(expensesProvider.notifier);
    final pending = ref.read(pendingTransactionsProvider.notifier);
    final txn = _txn;
    final expense = Expense(
      id: const Uuid().v4(),
      userId: _userId,
      amount: txn.amount,
      category: category,
      paymentMethod: resolveAutoPaymentMethod(
        ref.read(defaultPaymentMethodProvider),
        inferPaymentMethod(txn.rawBody),
      ),
      date: txn.dateTime,
      createdAt: DateTime.now(),
    );
    try {
      await expenses.addExpense(expense);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      showNotice('Could not add that: $e');
      return;
    }
    _ShopMemory.remember(expense.userId, txn.merchant, category);
    await pending.markAdded(txn.id, expense.id);
    showNotice(
      '${AppFormatters.formatCurrency(txn.amount)} added to $category',
      actionLabel: 'Undo',
      onAction: () async {
        await expenses.deleteExpense(expense.id);
        await pending.restore(txn);
      },
    );
  }

  Future<void> _openForm(String? category) {
    final home = ref.read(settingsProvider).currency;
    final pending = ref.read(pendingTransactionsProvider.notifier);
    final userId = _userId;
    final txn = _txn;
    return showAddExpenseModal(
      context,
      initialAmount: prefillAmount(txn, home: home),
      initialCategory: category,
      initialDate: txn.dateTime,
      sourceLabel: detectionLabel(txn, home: home),
      onSaved: (expense) {
        _ShopMemory.remember(userId, txn.merchant, expense.category);
        pending.markAdded(txn.id, expense.id);
        showNotice('Added to ${expense.category}');
      },
    );
  }

  Future<void> _ignore() async {
    final pending = ref.read(pendingTransactionsProvider.notifier);
    final txn = _txn;
    await pending.dismiss(txn.id);
    showNotice(
      'Payment ignored',
      actionLabel: 'Undo',
      onAction: () => pending.restore(txn),
    );
  }
}
