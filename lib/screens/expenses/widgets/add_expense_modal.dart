import '../../../theme/app_theme.dart';
import '../../../utils/amount_expression.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/category_styles.dart';
import '../../../models/category/expense_category.dart';
import '../../../models/expense/expense_model.dart';
import '../../../providers/categories/category_providers.dart';
import '../../../providers/ai_providers.dart';
import '../../../providers/auth/auth_provider.dart';
import '../../../providers/budget/category_budget_providers.dart';
import '../../../providers/cycle/cycle_providers.dart';
import '../../../providers/payment/payment_method_providers.dart';
import '../../../providers/spread/spread_providers.dart';
import '../../../providers/storage/storage_providers.dart';
import '../../../utils/formatters/formatters.dart';
import '../../settings/providers/settings_providers.dart';
import '../providers/expenses_providers.dart';
import '../utils/expense_helpers.dart';
import '../utils/split_helpers.dart';
import '../utils/split_persistence.dart';
import 'spread_sheet.dart';
import '../../../widgets/common/form_bits.dart';
import 'split_sheet.dart';
import '../../../providers/share/share_providers.dart';
import '../../../widgets/common/top_notice.dart';

Future<void> showAddExpenseModal(
  BuildContext context, {
  bool autoStartVoice = false,
  double? initialAmount,
  String? initialCategory,
  DateTime? initialDate,
  String? sourceLabel,
  SplitConfig? initialSplit,
  void Function(Expense expense)? onSaved,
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
            constraints: const BoxConstraints(maxWidth: 560),
            child: AddExpenseForm(
              isDialog: true,
              autoStartVoice: autoStartVoice,
              initialAmount: initialAmount,
              initialCategory: initialCategory,
              initialDate: initialDate,
              sourceLabel: sourceLabel,
              initialSplit: initialSplit,
              onSaved: onSaved,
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
          child: AddExpenseForm(
            isDialog: false,
            autoStartVoice: autoStartVoice,
            initialAmount: initialAmount,
            initialCategory: initialCategory,
            initialDate: initialDate,
            sourceLabel: sourceLabel,
            initialSplit: initialSplit,
            onSaved: onSaved,
          ),
        ),
      );
    },
  );
}

class AddExpenseForm extends ConsumerStatefulWidget {
  final bool isDialog;
  final bool autoStartVoice;
  final double? initialAmount;
  final String? initialCategory;
  final DateTime? initialDate;

  /// Provenance line shown above the form (e.g. "Detected from SMS · Mon
  /// 28 Jul") so a prefilled sheet says why it is prefilled.
  final String? sourceLabel;

  /// Opens already split, e.g. with a group's members when adding from it.
  final SplitConfig? initialSplit;

  final void Function(Expense expense)? onSaved;

  const AddExpenseForm({
    super.key,
    required this.isDialog,
    this.autoStartVoice = false,
    this.initialAmount,
    this.initialCategory,
    this.initialDate,
    this.sourceLabel,
    this.initialSplit,
    this.onSaved,
  });

  @override
  ConsumerState<AddExpenseForm> createState() => _AddExpenseFormState();
}

class _AddExpenseFormState extends ConsumerState<AddExpenseForm> {
  final _amountController = TextEditingController();
  final _notesController = TextEditingController();
  final _nlController = TextEditingController();
  final SpeechToText _speech = SpeechToText();

  late String? _selectedCategory = widget.initialCategory;

  /// Money in rather than money out. An income entry is an ordinary expense in
  /// an income-kind category — so it syncs, exports, edits and lists like
  /// everything else — and every spending total skips it by kind.
  bool _incoming = false;

  /// How many months Insights draws this payment over. 1 is "not spread";
  /// the record itself is always the full amount on the day it was paid.
  int _spreadMonths = 1;
  String? _selectedPaymentMethod;
  DateTime _selectedDate = DateTime.now();
  late SplitConfig _split = widget.initialSplit ?? const SplitConfig();
  bool _showValidation = false;
  bool _suggestingCategory = false;
  bool _parsing = false;
  bool _listening = false;

  _Section? _open;
  final _amountFocus = FocusNode();
  final _noteFocus = FocusNode();
  final _sentenceFocus = FocusNode();

  /// The number pad makes room for the keyboard while words are being typed.
  bool get _usesPad => !_noteFocus.hasFocus && !_sentenceFocus.hasFocus;

  @override
  void initState() {
    super.initState();
    _noteFocus.addListener(_focusMoved);
    _sentenceFocus.addListener(_focusMoved);
    // Prefill from a detected SMS transaction (amount + date).
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      final a = widget.initialAmount!;
      _amountController.text = a % 1 == 0 ? a.toInt().toString() : a.toString();
      _showValidation = true;
    }
    if (widget.initialDate != null) _selectedDate = widget.initialDate!;
    // Most spends go the same way every time; preselecting the user's default
    // takes a tap out of the common case. They can still change it.
    _selectedPaymentMethod = ref.read(defaultPaymentMethodProvider);
    // Opened from the home-screen widget's mic button: start dictation.
    if (widget.autoStartVoice && ref.read(geminiConfiguredProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _open = _Section.sentence);
        _toggleListen();
      });
    }
  }

  void _focusMoved() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    _noteFocus.dispose();
    _sentenceFocus.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _nlController.dispose();
    _speech.stop();
    super.dispose();
  }

  /// Feature 2: parse the free-text/voice phrase into the form fields.
  Future<void> _parseNl() async {
    final text = _nlController.text.trim();
    if (text.isEmpty) return;
    setState(() => _parsing = true);
    try {
      final result = await ref
          .read(geminiServiceProvider)
          .parseExpenseFromText(
            text: text,
            categories: ref.read(expenseCategoriesProvider),
            paymentMethods: ref.read(paymentMethodsProvider),
            todayIso: DateTime.now().toIso8601String().split('T').first,
          );
      _applyParsed(result);
    } catch (_) {
      if (mounted) {
        showNotice('Could not understand that. Try rephrasing.');
      }
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  void _applyParsed(Map<String, dynamic> parsed) {
    final categories = ref.read(expenseCategoriesProvider);
    final amount = (parsed['amount'] as num?)?.toDouble() ?? 0;
    final category = (parsed['category'] as String? ?? '').trim();
    final note = (parsed['note'] as String? ?? '').trim();
    final dateStr = (parsed['date'] as String? ?? '').trim();
    final method = (parsed['paymentMethod'] as String? ?? '').trim();
    String pick(List<String> options, String value) => options.firstWhere(
      (o) => o.toLowerCase() == value.toLowerCase(),
      orElse: () => '',
    );
    setState(() {
      if (amount > 0) {
        _amountController.text = amount % 1 == 0
            ? amount.toInt().toString()
            : amount.toString();
      }
      final cat = pick(categories, category);
      if (cat.isNotEmpty) _selectedCategory = cat;
      if (note.isNotEmpty) _notesController.text = note;
      final parsedDate = DateTime.tryParse(dateStr);
      if (parsedDate != null) _selectedDate = parsedDate;
      final methodMatch = pick(ref.read(paymentMethodsProvider), method);
      if (methodMatch.isNotEmpty) _selectedPaymentMethod = methodMatch;
      _open = null;
      _showValidation = true;
    });
  }

  /// Feature 2: dictate the quick-add phrase; auto-parses on the final result.
  Future<void> _toggleListen() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final available = await _speech.initialize();
    if (!available) {
      if (mounted) {
        showNotice('Speech recognition unavailable.');
      }
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      onResult: (result) {
        setState(() => _nlController.text = result.recognizedWords);
        if (result.finalResult) {
          setState(() => _listening = false);
          _parseNl();
        }
      },
    );
  }

  bool get _isAmountValid {
    final text = _amountController.text.trim();
    final value = parseAmountExpression(text);
    return value != null && value > 0;
  }

  bool get _isFormValid {
    return _isAmountValid &&
        _selectedCategory != null &&
        _selectedPaymentMethod != null;
  }

  void _markInteracted() {
    if (!_showValidation) {
      setState(() => _showValidation = true);
    }
  }

  /// Picking a pill means the typing is over, so drop the keyboard. The pill's
  /// own InkWell swallows the sheet's tap-to-dismiss, and this can't live in
  /// [_markInteracted] — the amount field calls that on every keystroke.
  void _chose(VoidCallback change) {
    FocusScope.of(context).unfocus();
    _markInteracted();
    setState(change);
  }

  /// Feature 1: ask Gemini to pick a category from the notes/amount.
  Future<void> _suggestCategory() async {
    final categories = ref.read(expenseCategoriesProvider);
    final notes = _notesController.text.trim();
    if (notes.isEmpty) return;
    setState(() => _suggestingCategory = true);
    try {
      final suggestion = await ref
          .read(geminiServiceProvider)
          .suggestExpenseCategory(
            categories: categories,
            notes: notes,
            amount: parseAmountExpression(_amountController.text.trim()),
          );
      final match = categories.firstWhere(
        (c) => c.toLowerCase() == suggestion.trim().toLowerCase(),
        orElse: () => '',
      );
      if (match.isNotEmpty) {
        setState(() => _selectedCategory = match);
      }
    } catch (_) {
      // Offline / not configured / bad response: leave selection untouched.
    } finally {
      if (mounted) setState(() => _suggestingCategory = false);
    }
  }

  /// Feature 5: local duplicate/anomaly check; if flagged, confirm before
  /// saving. Warning text comes from Gemini when configured, local otherwise.
  Future<bool> _confirmIfWarned(
    String userId,
    double amount,
    String category,
    DateTime date,
  ) async {
    final cycleExpenses = ref
        .read(cycleExpensesProvider)
        .where((e) => e.userId == userId)
        .toList();
    final warning = detectExpenseWarning(
      amount: amount,
      category: category,
      date: date,
      cycleExpenses: cycleExpenses,
      categoryBudgets: ref.read(categoryBudgetsProvider),
    );
    if (warning.kind == ExpenseWarningKind.none) return true;

    final message = await _warningMessage(warning);
    if (!mounted) return false;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(switch (warning.kind) {
          ExpenseWarningKind.duplicate => 'Possible duplicate',
          ExpenseWarningKind.anomaly => 'Unusually high',
          ExpenseWarningKind.overBudget =>
            'Over the ${warning.category} budget',
          ExpenseWarningKind.none => '',
        }),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Add anyway'),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  Future<String> _warningMessage(ExpenseWarning warning) async {
    final local = switch (warning.kind) {
      ExpenseWarningKind.duplicate =>
        'This looks like a duplicate of a ${warning.category} expense you '
            'already added today.',
      ExpenseWarningKind.anomaly =>
        'This ${warning.category} expense is much higher than your usual '
            'spend this cycle.',
      ExpenseWarningKind.overBudget =>
        'This takes ${warning.category} to '
            '${AppFormatters.formatCurrency(warning.spentAfter)} against a '
            '${AppFormatters.formatCurrency(warning.budget)} budget.',
      ExpenseWarningKind.none => '',
    };
    final service = ref.read(geminiServiceProvider);
    // The model is told about spend habits, not about a limit the user set —
    // it would talk around the number instead of stating it.
    if (!service.isConfigured ||
        warning.kind == ExpenseWarningKind.overBudget) {
      return local;
    }
    try {
      return await service.explainSpendingWarning(
        kind: warning.kind.name,
        category: warning.category,
        amount: warning.amount,
        typical: warning.typical,
      );
    } catch (_) {
      return local;
    }
  }

  /// Short marker for the expense row — the stored amount is only your share,
  /// so we note the real bill but keep it terse. The names live on the debts.
  String? _expenseNote(double total) {
    final typed = _notesController.text.trim();
    if (!_split.isActive) return typed.isEmpty ? null : typed;
    final amount = AppFormatters.formatCurrency(total);
    return typed.isEmpty ? 'Split $amount' : '$typed · Split $amount';
  }

  void _handleSave() async {
    if (!_isFormValid) {
      setState(() => _showValidation = true);
      return;
    }

    final userId = ref.read(currentUserIdProvider) ?? localUserId;
    final total = (parseAmountExpression(_amountController.text.trim()) ?? 0);

    // When the bill is split, the expense is only what YOU consumed — the rest
    // is money you're owed (or owe), not spending.
    final split = _split.isActive ? _splitResult : null;
    final amount = split?.myShare ?? total;
    final note = _expenseNote(total);

    if (!await _confirmIfWarned(
      userId,
      amount,
      _selectedCategory!,
      _selectedDate,
    )) {
      return;
    }
    if (!mounted) return;

    final expense = Expense(
      id: const Uuid().v4(),
      userId: userId,
      amount: amount,
      category: _selectedCategory!,
      description: note,
      date: _selectedDate,
      paymentMethod: _selectedPaymentMethod,
      createdAt: DateTime.now(),
      updatedAt: null,
    );

    try {
      await ref.read(expensesProvider.notifier).addExpense(expense);
      // Same short note as the expense: what it was for + the real bill. The
      // person's name is already the ledger you're looking at, so no names.
      String? postedTo;
      var postedNow = true;
      if (split != null) {
        await createSplitDebts(
          ref: ref,
          userId: userId,
          sourceExpenseId: expense.id,
          config: _split,
          split: split,
          note: note,
          date: _selectedDate,
          category: _selectedCategory!,
        );
        final group = ref
            .read(sharedInboxProvider)
            .groups
            .where((g) => g.id == _split.groupId)
            .firstOrNull;
        if (group != null) {
          final entry = groupEntryForSplit(
            ownerName: group.ownerName,
            config: _split,
            split: split,
          );
          final typed = _notesController.text.trim();
          postedTo = group.title;
          postedNow = await ref
              .read(sharedInboxProvider.notifier)
              .publishSplit(
                groupId: group.id,
                expenseId: expense.id,
                total: entry.total,
                payerName: entry.payer,
                shares: entry.shares,
                // The page already shows the bill and every share, so the
                // "· Split ₹X" marker the expense row carries is just noise.
                note: typed.isEmpty ? _selectedCategory : typed,
                date: _selectedDate,
              );
        }
      }
      if (_spreadMonths > 1) {
        await ref
            .read(spreadExpensesProvider.notifier)
            .set(expense.id, _spreadMonths);
      }
      widget.onSaved?.call(expense);
      if (!mounted) {
        return;
      }
      showNotice(
        postedTo == null
            ? 'Expense saved'
            : postedNow
            ? 'Saved · on $postedTo too'
            : 'Saved · goes on $postedTo when you are back online',
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) {
        return;
      }
      showNotice('Error saving expense: $e');
    }
  }

  /// Local, synchronous heads-up shown inline as the user fills the form.
  /// The AI-worded version still appears in the confirm dialog on save.
  String? _inlineWarning() {
    if (!_isAmountValid || _selectedCategory == null) return null;
    final userId = ref.read(currentUserIdProvider) ?? localUserId;
    final amount = (parseAmountExpression(_amountController.text.trim()) ?? 0);
    final cycleExpenses = ref
        .read(cycleExpensesProvider)
        .where((e) => e.userId == userId)
        .toList();
    final warning = detectExpenseWarning(
      amount: amount,
      category: _selectedCategory!,
      date: _selectedDate,
      cycleExpenses: cycleExpenses,
      categoryBudgets: ref.read(categoryBudgetsProvider),
    );
    return switch (warning.kind) {
      ExpenseWarningKind.duplicate =>
        'Looks like a duplicate of a ${warning.category} expense you already '
            'added today.',
      ExpenseWarningKind.anomaly =>
        'This ${warning.category} expense is much higher than your usual spend '
            'this cycle.',
      ExpenseWarningKind.overBudget =>
        'This takes ${warning.category} to '
            '${AppFormatters.formatCurrency(warning.spentAfter)} against a '
            '${AppFormatters.formatCurrency(warning.budget)} budget.',
      ExpenseWarningKind.none => null,
    };
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null) {
      _markInteracted();
      setState(() => _selectedDate = picked);
    }
  }

  /// Does any income category exist yet? Until one does, the Spent/Received
  /// switch would be a control with nothing behind it, so it stays hidden.
  bool _hasIncomeCategory(WidgetRef ref) =>
      ref.watch(categoriesProvider).any((c) => c.kind == CategoryKind.income);

  /// Income categories belong on the Received side and nowhere else — picking
  /// "Salary" as a spend category is always a mistake.
  List<String> _forDirection(WidgetRef ref, List<String> names) {
    final kinds = ref.watch(categoryKindsProvider);
    return names
        .where((name) => (kinds.of(name) == CategoryKind.income) == _incoming)
        .toList();
  }

  /// Where the chosen category stands this cycle. Only drawn for categories
  /// the user actually capped — the point is a nudge before the money is gone,
  /// not a progress bar on everything.
  Widget _categoryBudgetLine(ThemeData theme, ColorScheme cs) {
    final category = _selectedCategory;
    if (category == null) return const SizedBox.shrink();
    final status = ref.watch(categoryBudgetStatusProvider(category));
    if (!status.isCapped) return const SizedBox.shrink();

    final over = status.isOver;
    final tail = over
        ? '${AppFormatters.formatCurrency(-status.remaining)} over'
        : '${AppFormatters.formatCurrency(status.remaining)} left';

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${AppFormatters.formatCurrency(status.spent)} of '
                  '${AppFormatters.formatCurrency(status.limit)} this cycle',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                tail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: over ? cs.error : cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: status.fraction,
              minHeight: 4,
              backgroundColor: Colors.white.withValues(alpha: 0.07),
              color: over ? cs.error : cs.primary,
            ),
          ),
        ],
      ),
    );
  }

  /// The expenses list and every cycle total are scoped to the current
  /// salary cycle, so an expense dated before it saves correctly but is
  /// invisible there — which reads as "it didn't save". Detected SMS from
  /// just before a cycle rollover land here most often.
  bool _outOfCycle(WidgetRef ref) => OutOfCycleNote.applies(
    _selectedDate,
    ref.watch(settingsProvider.select((s) => s.currentCycleStartDate)),
  );

  double get _total =>
      parseAmountExpression(_amountController.text.trim()) ?? 0;

  /// Shares for the current bill total — recomputed each build so editing the
  /// amount after configuring a split stays correct.
  SplitResult get _splitResult => computeSplit(
    total: _total,
    people: _split.people,
    mode: _split.mode,
    exactAmounts: _split.exact,
  );

  Future<void> _openSpread() async {
    // Spread what will actually be saved: your share when the bill is split.
    final amount = _split.isActive ? _splitResult.myShare : _total;
    final months = await showSpreadSheet(
      context,
      amount: amount,
      date: _selectedDate,
      months: _spreadMonths,
    );
    if (months == null || !mounted) return;
    _markInteracted();
    setState(() => _spreadMonths = months);
  }

  Future<void> _openSplit() async {
    if (_total <= 0) {
      showNotice('Enter the total amount first');
      return;
    }
    final result = await showSplitSheet(
      context,
      total: _total,
      initial: _split,
    );
    if (result != null && mounted) setState(() => _split = result);
  }

  /// What is still missing, in words, on the button itself: a greyed-out "Save"
  /// leaves people hunting for the reason.
  String get _saveLabel {
    if (!_isAmountValid) return 'Enter an amount';
    if (_selectedCategory == null) return 'Choose a category';
    if (_selectedPaymentMethod == null) {
      return _incoming ? 'Choose where it came' : 'Choose how you paid';
    }
    return 'Save';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final inlineWarning = _inlineWarning();
    final typing = !widget.isDialog && !_usesPad;
    final gap = SizedBox(
      height: MediaQuery.sizeOf(context).height < 700 ? 12 : 16,
    );

    return CallbackShortcuts(
      // Works even while a field has focus — key events bubble up to here.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
          if (_isFormValid) _handleSave();
        },
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
          if (_isFormValid) _handleSave();
        },
      },
      child: GestureDetector(
        onTap: _backToAmount,
        // The pad and the button sit outside the scroll view, so they stay put
        // above the keyboard however long the rest gets.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _titleRow(theme),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.sourceLabel != null)
                      Text(
                        widget.sourceLabel!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    if (_open == _Section.sentence) ...[
                      _sentenceBar(theme),
                      gap,
                    ],
                    _amountBox(theme, cs),
                    gap,
                    _categories(ref),
                    if (_incoming && !_hasIncomeCategory(ref)) ...[
                      const SizedBox(height: 4),
                      _NoIncomeCategory(
                        onCreate: () async {
                          await ref
                              .read(categoriesProvider.notifier)
                              .addCategory(
                                name: 'Salary',
                                iconKey: 'savings',
                                colorHex: '#7BC98F',
                                kind: CategoryKind.income,
                              );
                          if (mounted) {
                            setState(() => _selectedCategory = 'Salary');
                          }
                        },
                      ),
                    ],
                    _categoryBudgetLine(theme, cs),
                    // Right under the amount and category it is about: a
                    // warning you have to scroll for is one you find out about
                    // after saving.
                    if (inlineWarning != null) ...[
                      const SizedBox(height: 12),
                      _WarnBanner(text: inlineWarning),
                    ],
                    gap,
                    _details(theme),
                    if (_outOfCycle(ref)) ...[
                      const SizedBox(height: 12),
                      OutOfCycleNote(
                        date: _selectedDate,
                        onUseToday: () {
                          _markInteracted();
                          setState(() => _selectedDate = DateTime.now());
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!widget.isDialog && !typing)
              NumberPad(
                controller: _amountController,
                onChanged: () {
                  _markInteracted();
                  setState(() {});
                },
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: GradientButton(
                label: _saveLabel,
                enabled: _isFormValid,
                onPressed: _handleSave,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tapping empty space ends whatever was being typed, which brings the pad
  /// back.
  void _backToAmount() => FocusScope.of(context).unfocus();

  Widget _titleRow(ThemeData theme) {
    final showDirection = _hasIncomeCategory(ref) || _incoming;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
      child: Row(
        children: [
          if (showDirection) ...[
            ChoicePill(
              label: 'Spent',
              selected: !_incoming,
              onTap: () => _setIncoming(false),
            ),
            const SizedBox(width: 8),
            ChoicePill(
              label: 'Received',
              selected: _incoming,
              onTap: () => _setIncoming(true),
            ),
          ] else
            Text('Add expense', style: theme.textTheme.titleLarge),
          const Spacer(),
          if (ref.watch(geminiConfiguredProvider))
            IconButton(
              tooltip: 'Say it or type it',
              isSelected: _open == _Section.sentence,
              icon: const Icon(Icons.mic_none_rounded),
              onPressed: () => _toggle(_Section.sentence),
            ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  void _setIncoming(bool incoming) => setState(() {
    _incoming = incoming;
    _selectedCategory = null;
  });

  void _toggle(_Section section) =>
      setState(() => _open = _open == section ? null : section);

  /// "420 groceries yesterday on gpay", typed or spoken, into the fields.
  Widget _sentenceBar(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        controller: _nlController,
        focusNode: _sentenceFocus,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _parseNl(),
        decoration: InputDecoration(
          hintText: '420 groceries yesterday on gpay',
          suffixIcon: _parsing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _listening ? 'Stop listening' : 'Speak',
                      color: _listening ? theme.colorScheme.error : null,
                      icon: Icon(
                        _listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                      ),
                      onPressed: _toggleListen,
                    ),
                    IconButton(
                      tooltip: 'Fill it in',
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: _parseNl,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _amountBox(ThemeData theme, ColorScheme cs) {
    final style = theme.textTheme.displayMedium?.copyWith(height: 1.2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              AppFormatters.symbol,
              style: style?.copyWith(color: cs.onSurfaceVariant),
            ),
            Expanded(
              child: TextField(
                controller: _amountController,
                focusNode: _amountFocus,
                autofocus: widget.isDialog,
                // The pad below does the typing on a phone. A real keyboard
                // still works if one is attached.
                keyboardType: widget.isDialog
                    ? const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      )
                    : TextInputType.none,
                style: style,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                  hintText: '0',
                  hintStyle: style?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                ),
                onChanged: (_) {
                  _markInteracted();
                  setState(() {});
                },
              ),
            ),
          ],
        ),
        // '450+89' and '15,000' say what they came to.
        if (isMultiTermAmount(_amountController.text))
          Text(
            '= ${AppFormatters.formatCurrency(_total)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  /// The few categories used most, and the rest one tap away.
  Widget _categories(WidgetRef ref) {
    final ordered = ref.watch(orderedCategoriesProvider);
    final all = _forDirection(ref, [...ordered.frequent, ...ordered.rest]);
    final expanded = _open == _Section.categories || all.length <= 6;
    final shown = expanded ? all : {...all.take(5), ?_selectedCategory};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final name in shown)
          ChoicePill(
            label: name,
            icon: CategoryStyles.of(name).icon,
            selected: _selectedCategory == name,
            selectedColor: CategoryStyles.of(name).color,
            onTap: () => _chose(() {
              _selectedCategory = name;
              _open = null;
            }),
          ),
        if (!expanded)
          ChoicePill(
            label: 'More',
            selected: false,
            onTap: () => _toggle(_Section.categories),
          ),
      ],
    );
  }

  /// Everything with a sensible default, as one row of pills: each says what it
  /// is set to, and opens to change it.
  Widget _details(ThemeData theme) {
    final note = _notesController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _DetailPill(
              icon: Icons.account_balance_wallet_outlined,
              label:
                  _selectedPaymentMethod ??
                  (_incoming ? 'Received in' : 'Paid with'),
              open: _open == _Section.method,
              onTap: () => _toggle(_Section.method),
            ),
            _DetailPill(
              icon: Icons.calendar_today_outlined,
              label: AppFormatters.formatDay(_selectedDate),
              onTap: _pickDate,
            ),
            if (!_incoming) ...[
              _DetailPill(
                icon: Icons.people_outline_rounded,
                label: _split.isActive
                    ? 'Your share '
                          '${AppFormatters.formatCurrency(_splitResult.myShare)}'
                    : 'Just me',
                onTap: _openSplit,
              ),
              // Income is not spread: it has no months to cover.
              _DetailPill(
                icon: Icons.date_range_outlined,
                label: _spreadMonths > 1
                    ? spreadLabel(_spreadMonths)
                    : 'Spread',
                onTap: _openSpread,
              ),
            ],
            _DetailPill(
              icon: Icons.notes_rounded,
              label: note.isEmpty ? 'Note' : note,
              open: _open == _Section.note,
              onTap: () {
                _toggle(_Section.note);
                if (_open == _Section.note) _noteFocus.requestFocus();
              },
            ),
          ],
        ),
        if (_open == _Section.method) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final method in ref.watch(paymentMethodsProvider))
                ChoicePill(
                  label: method,
                  selected: _selectedPaymentMethod == method,
                  onTap: () => _chose(() {
                    _selectedPaymentMethod = method;
                    _open = null;
                  }),
                ),
            ],
          ),
        ],
        if (_open == _Section.note) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _notesController,
            focusNode: _noteFocus,
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'What was it for?'),
            onChanged: (_) => setState(() {}),
          ),
          if (note.isNotEmpty &&
              _selectedCategory == null &&
              ref.watch(geminiConfiguredProvider))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _suggestingCategory ? null : _suggestCategory,
                child: Text(
                  _suggestingCategory
                      ? 'Looking…'
                      : 'Choose a category from this',
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// The optional parts of the form. One is open at a time.
enum _Section { sentence, categories, method, note }

class _DetailPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool open;
  final VoidCallback onTap;

  const _DetailPill({
    required this.icon,
    required this.label,
    this.open = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: open ? AppTheme.surface2 : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: theme.colorScheme.outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Types into the amount. Plus and minus are here because bills get added up:
/// 450+89 is one expense.
class NumberPad extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onChanged;

  const NumberPad({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  static const _rows = [
    ['1', '2', '3', '+'],
    ['4', '5', '6', '-'],
    ['7', '8', '9', '<'],
    ['.', '0', '00', ''],
  ];

  void _press(String key) {
    final text = controller.text;
    final next = key == '<'
        ? (text.isEmpty ? text : text.substring(0, text.length - 1))
        : text + key;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = (MediaQuery.sizeOf(context).height * 0.062).clamp(
      40.0,
      56.0,
    );

    Widget key(String label) => Expanded(
      flex: label == '00' ? 2 : 1,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: '+-<'.contains(label) ? Colors.transparent : AppTheme.surface2,
          borderRadius: BorderRadius.circular(AppTheme.controlRadius),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            label: switch (label) {
              '<' => 'Delete',
              '+' => 'Plus',
              '-' => 'Minus',
              _ => null,
            },
            child: InkWell(
              onTap: () => _press(label),
              onLongPress: label == '<'
                  ? () {
                      controller.clear();
                      onChanged();
                    }
                  : null,
              child: SizedBox(
                height: height,
                child: Center(
                  child: label == '<'
                      ? const Icon(Icons.backspace_outlined, size: 22)
                      : Text(
                          label == '-' ? '−' : label,
                          textScaler: TextScaler.noScaling,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(17, 4, 17, 0),
      child: Column(
        children: [
          for (final row in _rows)
            Row(
              children: [
                for (final label in row)
                  if (label != '') key(label),
              ],
            ),
        ],
      ),
    );
  }
}

/// Amber inline warning for a possible duplicate or an unusual amount.
class _WarnBanner extends StatelessWidget {
  final String text;

  const _WarnBanner({required this.text});

  @override
  Widget build(BuildContext context) {
    final warn = CalmColors.of(context).warning;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: warn.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppTheme.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: warn),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

/// Received is picked but there is nowhere to put the money yet. Offered
/// rather than created silently: a category the user never asked for would
/// reappear every time they deleted it.
class _NoIncomeCategory extends StatelessWidget {
  final Future<void> Function() onCreate;

  const _NoIncomeCategory({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No income categories yet.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        TextButton(
          onPressed: onCreate,
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          child: const Text('Add a Salary category'),
        ),
      ],
    );
  }
}
