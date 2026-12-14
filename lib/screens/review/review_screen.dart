import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/constants/app_icons.dart';
import '../../models/pending/pending_transaction.dart';
import '../../navigation/floating_glass_nav.dart' show kWideBreakpoint;
import '../../providers/sms/sms_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/blocks.dart';
import '../../widgets/common/top_notice.dart';
import '../expenses/utils/screenshot_picker.dart';
import '../expenses/widgets/add_expense_modal.dart';
import '../settings/providers/settings_providers.dart';
import 'review_card.dart';

/// "11 payments to review", for Home and Expenses. Nothing when there are none.
class ReviewLink extends ConsumerWidget {
  const ReviewLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingTransactionsProvider);
    if (pending.isEmpty) return const SizedBox.shrink();
    final shops = {for (final t in pending) ?t.merchant}.take(3).join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: LinkBlock(
        icon: AppIcons.mail,
        color: CalmColors.of(context).warning,
        title:
            '${pending.length} '
            '${AppFormatters.plural(pending.length, 'payment', 'payments')} '
            'to review',
        subtitle: shops.isEmpty ? 'Found by Lekha' : shops,
        onTap: () => openReview(context),
      ),
    );
  }
}

Future<void> openReview(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const ReviewScreen()));

/// Payments found in bank emails, SMS and screenshots, waiting for a yes or no.
///
/// They used to sit on top of the expense list, where eleven of them pushed
/// every real expense off the screen.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  /// Null when not choosing. Choosing is for merging several payments into one
  /// expense, or ignoring many at once.
  Set<String>? _chosen;

  void _toggle(String id) => setState(() {
    final chosen = _chosen ??= {};
    if (!chosen.remove(id)) chosen.add(id);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pending = ref.watch(pendingTransactionsProvider);
    final choosing = _chosen != null && pending.isNotEmpty;
    final chosen = pending
        .where((t) => _chosen?.contains(t.id) ?? false)
        .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(choosing ? '${chosen.length} chosen' : 'To review'),
        actions: [
          if (choosing)
            TextButton(
              onPressed: () => setState(() => _chosen = null),
              child: const Text('Cancel'),
            )
          else ...[
            if (pending.length > 1)
              TextButton(
                onPressed: () => setState(() => _chosen = {}),
                child: const Text('Select'),
              ),
            IconButton(
              tooltip: 'Add from a screenshot',
              icon: const Icon(AppIcons.imagePlus),
              onPressed: () => importPaymentScreenshots(ref),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: choosing
          ? _ChoiceBar(
              chosen: chosen,
              onMerge: () => _merge(chosen),
              onIgnore: () => _ignore(chosen),
            )
          : null,
      body: pending.isEmpty
          ? const _AllDone()
          : LayoutBuilder(
              builder: (context, box) {
                // Cards stay a comfortable width and the window decides how
                // many fit beside each other.
                final columns = box.maxWidth < kWideBreakpoint
                    ? 1
                    : (box.maxWidth / 400).floor().clamp(2, 3);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (choosing)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Choose payments to add as one expense, or to '
                            'ignore together.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var c = 0; c < columns; c++) ...[
                            if (c > 0) const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var i = c;
                                    i < pending.length;
                                    i += columns
                                  )
                                    Padding(
                                      key: ValueKey(pending[i].id),
                                      padding: const EdgeInsets.only(
                                        bottom: 12,
                                      ),
                                      child: ReviewCard(
                                        txn: pending[i],
                                        chosen: choosing
                                            ? _chosen!.contains(pending[i].id)
                                            : null,
                                        onChoose: () => _toggle(pending[i].id),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  /// One expense for several payments: the total, on the latest day. Saving it
  /// clears every payment that went into it.
  void _merge(List<PendingTransaction> chosen) {
    // Adding dollars to rupees gives a number that means nothing.
    final home = ref.read(settingsProvider).currency;
    if (chosen.any((t) => t.currency != home)) {
      showNotice('Add payments in other currencies one at a time.');
      return;
    }
    final total = chosen.fold<double>(0, (sum, t) => sum + t.amount);
    final latest = chosen
        .map((t) => t.dateTime)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    showAddExpenseModal(
      context,
      initialAmount: total,
      initialDate: latest,
      sourceLabel:
          '${chosen.length} payments as one · '
          'latest ${DateFormat('EEE d MMM').format(latest)}',
      onSaved: (expense) {
        final notifier = ref.read(pendingTransactionsProvider.notifier);
        for (final txn in chosen) {
          notifier.markAdded(txn.id, expense.id);
        }
        showNotice('Added');
        if (mounted) setState(() => _chosen = null);
      },
    );
  }

  Future<void> _ignore(List<PendingTransaction> chosen) async {
    final notifier = ref.read(pendingTransactionsProvider.notifier);
    for (final txn in chosen) {
      await notifier.dismiss(txn.id);
    }
    if (mounted) setState(() => _chosen = null);
    showNotice(
      'Ignored ${chosen.length} '
      '${AppFormatters.plural(chosen.length, 'payment', 'payments')}',
      actionLabel: 'Undo',
      onAction: () => chosen.forEach(notifier.restore),
    );
  }
}

class _ChoiceBar extends StatelessWidget {
  final List<PendingTransaction> chosen;
  final VoidCallback onMerge;
  final VoidCallback onIgnore;

  const _ChoiceBar({
    required this.chosen,
    required this.onMerge,
    required this.onIgnore,
  });

  @override
  Widget build(BuildContext context) {
    final total = chosen.fold<double>(0, (sum, t) => sum + t.amount);
    return ColoredBox(
      color: AppTheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: chosen.length < 2 ? null : onMerge,
                  child: Text(
                    chosen.length < 2
                        ? 'Add as one'
                        : 'Add as one · ${AppFormatters.formatCurrency(total)}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: chosen.isEmpty ? null : onIgnore,
                child: const Text('Ignore'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AllDone extends StatelessWidget {
  const _AllDone();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Nothing to review', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'New payments from your bank show up here.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
