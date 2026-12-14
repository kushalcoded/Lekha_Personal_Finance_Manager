import '../../../core/constants/app_icons.dart';
import '../../../utils/amount_expression.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/receivable/receivable_model.dart';
import '../../../providers/storage/storage_providers.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/responsive/responsive_sheet.dart';
import '../../expenses/widgets/amount_input.dart';
import '../../expenses/widgets/expense_notes_field.dart';
import '../../expenses/widgets/save_expense_button.dart';
import '../../../widgets/common/top_notice.dart';

Future<void> showReceivableSettlementModal(
  BuildContext context, {
  required Receivable receivable,
}) {
  return showResponsiveSheet(
    context,
    maxWidth: 520,
    mobileChild: ReceivableSettlementForm(
      receivable: receivable,
      isDialog: false,
    ),
    desktopChild: ReceivableSettlementForm(
      receivable: receivable,
      isDialog: true,
    ),
  );
}

class ReceivableSettlementForm extends ConsumerStatefulWidget {
  final Receivable receivable;
  final bool isDialog;

  const ReceivableSettlementForm({
    super.key,
    required this.receivable,
    required this.isDialog,
  });

  @override
  ConsumerState<ReceivableSettlementForm> createState() =>
      _ReceivableSettlementFormState();
}

class _ReceivableSettlementFormState
    extends ConsumerState<ReceivableSettlementForm> {
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();
  bool _showValidation = false;

  @override
  void initState() {
    super.initState();
    _amountController.text = widget.receivable.remaining.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  bool get _isAmountValid {
    final value = parseAmountExpression(_amountController.text.trim());
    return value != null && value > 0 && value <= widget.receivable.remaining;
  }

  void _markInteracted() {
    if (!_showValidation) setState(() => _showValidation = true);
  }

  Future<void> _handleSave() async {
    if (!_isAmountValid) {
      setState(() => _showValidation = true);
      return;
    }
    final amount = (parseAmountExpression(_amountController.text.trim()) ?? 0);
    final note = _notesController.text.trim().isEmpty
        ? null
        : _notesController.text.trim();

    await ref
        .read(receivablesProvider.notifier)
        .addReceivableSettlement(widget.receivable.id, amount, note: note);

    if (!mounted) return;
    Navigator.of(context).pop();
    showNotice('Payment recorded');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, widget.isDialog ? 20 : 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.isDialog)
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: cs.outline.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Record a payment',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.receivable.fromPerson} owes ${AppFormatters.formatCurrency(widget.receivable.remaining)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(AppIcons.x),
                  tooltip: 'Close',
                ),
              ],
            ),
            const SizedBox(height: 20),
            AmountInput(
              controller: _amountController,
              onChanged: (_) {
                _markInteracted();
                setState(() {});
              },
              showError: _showValidation && !_isAmountValid,
            ),
            const SizedBox(height: 16),
            ExpenseNotesField(
              controller: _notesController,
              onChanged: (_) => _markInteracted(),
            ),
            const SizedBox(height: 20),
            if (widget.isDialog)
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SaveExpenseButton(
                      label: 'Record Payment',
                      onPressed: _handleSave,
                      isEnabled: _isAmountValid,
                    ),
                  ),
                ],
              )
            else
              SaveExpenseButton(
                label: 'Record Payment',
                onPressed: _handleSave,
                isEnabled: _isAmountValid,
              ),
          ],
        ),
      ),
    );
  }
}
