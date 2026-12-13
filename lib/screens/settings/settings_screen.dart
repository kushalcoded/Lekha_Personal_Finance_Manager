import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../navigation/floating_glass_nav.dart' show kWideBreakpoint;
import '../../providers/payment/card_providers.dart';
import '../../providers/ai_providers.dart';
import '../../providers/auth/auth_provider.dart';
import '../../providers/budget/category_budget_providers.dart';
import '../../providers/email/email_providers.dart';
import '../../providers/sms/sms_providers.dart';
import '../../providers/sync/sync_providers.dart';
import '../../providers/update_providers.dart';
import '../../services/notifications/reminder_notifications.dart';
import '../ai_chat_screen.dart';
import 'providers/productivity_providers.dart';
import 'providers/settings_providers.dart';
import '../../theme/app_theme.dart';
import '../../utils/formatters/formatters.dart';
import '../../widgets/common/glass.dart';
import '../../widgets/common/salary_day_picker.dart';
import '../../widgets/common/update_flow.dart';
import '../../utils/web_reload/web_reload_stub.dart'
    if (dart.library.js_interop) '../../utils/web_reload/web_reload_web.dart';
import '../cycle_recap_dialog.dart';
import '../dashboard/widgets/budget_settings_modal.dart';
import 'widgets/connect_email_screen.dart';
import 'widgets/export_modal.dart';
import 'widgets/manage_categories_screen.dart';
import 'widgets/manage_category_budgets_screen.dart';
import 'widgets/manage_payment_methods_screen.dart';
import 'widgets/manage_people_screen.dart';
import '../../providers/payment/payment_method_providers.dart';
import '../../widgets/common/top_notice.dart';
import '../../models/sync/sync_models.dart';
import '../../widgets/common/sync_feedback.dart';

/// Settings screen — grouped, compact rows (icon · label · value/chevron/toggle)
/// over frosted cards, matching the Calm Ledger mockup.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final settingsNotifier = ref.read(settingsProvider.notifier);
    final backups = ref.watch(backupProvider);
    final backupNotifier = ref.read(backupProvider.notifier);
    final exportFormats = ref.watch(exportFormatsProvider);
    final export = ref.watch(exportProvider);
    final aiConfigured = ref.watch(geminiConfiguredProvider);

    ref.listen(backupProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        showNotice(next.error!);
      }
      if (previous?.isLoading == true &&
          next.isLoading == false &&
          next.error == null) {
        showNotice('Backup operation completed');
      }
    });

    ref.listen(exportProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        showNotice(next.error!);
      }
      if (previous?.isRunning == true &&
          next.isRunning == false &&
          next.error == null &&
          next.lastFile != null) {
        showNotice('Export generated: ${next.lastFile!.fileName}');
      }
    });

    final remindersOn = settings.remindersEnabled;
    final appVersion = ref.watch(appVersionProvider).valueOrNull;
    final updateCheck = ref.watch(updateAvailableProvider);
    final updateVersion = updateCheck.valueOrNull;
    final updateCheckFailed = updateCheck.hasError;

    // Desktop: settings groups pair up two per row inside a capped column,
    // equalized via IntrinsicHeight (safe: no LayoutBuilder in the rows).
    final isWide = MediaQuery.sizeOf(context).width >= kWideBreakpoint;
    Widget twoUp(Widget a, Widget b) => isWide
        ? IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: a),
                const SizedBox(width: 14),
                Expanded(child: b),
              ],
            ),
          )
        : Column(children: [a, b]);

    final sync = ref.watch(syncProvider);
    final syncStatus = sync.isSyncing
        ? 'Syncing…'
        : sync.error != null
        ? 'Last sync failed — tap Sync now to retry'
        : sync.lastSyncedAt != null
        ? 'Last synced ${_formatCycleDate(sync.lastSyncedAt!)}'
        : 'Not synced yet';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Settings'), elevation: 0),
      body: settings.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () async {
                await settingsNotifier.loadSettings();
                await backupNotifier.loadBackups();
              },
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1160),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      twoUp(
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Account',
                          rows: [
                            _SettingRow(
                              icon: Icons.person_rounded,
                              title: 'Signed in',
                              subtitle: ref.watch(currentUserEmailProvider),
                              trailing: const _SignOutButton(),
                            ),
                            _SettingRow(
                              icon: Icons.badge_rounded,
                              title: 'Display name',
                              value: settings.displayName.isEmpty
                                  ? 'Not set'
                                  : settings.displayName,
                              onTap: () => _editDisplayName(context, ref),
                            ),
                            _SettingRow(
                              icon: Icons.cloud_sync_rounded,
                              title: 'Sync',
                              subtitle: syncStatus,
                              onTap: () => _showSyncDetails(context, sync),
                              trailing: sync.isSyncing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : _PillButton(
                                      label: 'Sync now',
                                      onTap: () => syncWithFeedback(ref),
                                    ),
                            ),
                          ],
                        ),
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Salary cycle',
                          rows: [
                            _SettingRow(
                              icon: Icons.flag_rounded,
                              title: 'Cycle budget',
                              value: settings.currentCycleBudget > 0
                                  ? AppFormatters.formatCurrency(
                                      settings.currentCycleBudget,
                                    )
                                  : 'Not set',
                              onTap: () => showBudgetSettingsModal(context),
                            ),
                            _SettingRow(
                              icon: Icons.account_balance_wallet_rounded,
                              title: 'Cycle salary',
                              value: settings.currentCycleSalary > 0
                                  ? AppFormatters.formatCurrency(
                                      settings.currentCycleSalary,
                                    )
                                  : 'Not set',
                              onTap: () => showSalarySettingsModal(context),
                            ),
                            _SettingRow(
                              icon: Icons.event_repeat_rounded,
                              title: 'Salary day',
                              subtitle: settings.salaryDay == null
                                  ? 'Get asked to start a new cycle'
                                  : 'Asks around the '
                                        '${_ordinal(settings.salaryDay!)} — '
                                        'you confirm the real date',
                              value: settings.salaryDay == null
                                  ? 'Not set'
                                  : _ordinal(settings.salaryDay!),
                              onTap: () => pickSalaryDay(context, ref),
                            ),
                            _SettingRow(
                              icon: Icons.restart_alt_rounded,
                              title: 'Current cycle',
                              subtitle:
                                  'Started ${_formatCycleDate(settings.currentCycleStartDate)}',
                              trailing: _PillButton(
                                label: 'Reset',
                                onTap: () => _confirmReset(context, ref),
                              ),
                            ),
                          ],
                        ),
                      ),
                      twoUp(
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Preferences',
                          rows: [
                            _SettingRow(
                              icon: Icons.payments_outlined,
                              title: 'Currency',
                              value: settings.currency,
                              onTap: () => pickCurrency(context, ref),
                            ),
                            _SettingRow(
                              icon: Icons.file_download_outlined,
                              title: 'Default export',
                              value: settings.defaultExportFormat.toUpperCase(),
                              onTap: () => _pickOption(
                                context,
                                title: 'Default export format',
                                options: exportFormats,
                                current: settings.defaultExportFormat,
                                labelOf: (v) => v.toUpperCase(),
                                onSelected:
                                    settingsNotifier.setDefaultExportFormat,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.bolt_rounded,
                              title: 'Recurring quick-generate',
                              subtitle: 'One-tap generation from due templates',
                              trailing: Switch(
                                value: settings.recurringQuickGenerateEnabled,
                                onChanged: settingsNotifier
                                    .setRecurringQuickGenerateEnabled,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.bug_report_outlined,
                              title: 'Send crash reports',
                              subtitle:
                                  'The error and app version — no '
                                  'expenses, no message text',
                              trailing: Switch(
                                value: settings.errorReportsEnabled,
                                onChanged:
                                    settingsNotifier.setErrorReportsEnabled,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.savings_outlined,
                              title: 'Category budgets',
                              subtitle: _categoryBudgetsSubtitle(
                                ref.watch(categoryBudgetsProvider),
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const ManageCategoryBudgetsScreen(),
                                ),
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.category_rounded,
                              title: 'Categories',
                              subtitle: 'Add, rename, restyle, or delete',
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const ManageCategoriesScreen(),
                                ),
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.group_rounded,
                              title: 'People',
                              subtitle: 'Pin or hide split suggestions',
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const ManagePeopleScreen(),
                                ),
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.account_balance_wallet_rounded,
                              title: 'Payment methods',
                              subtitle: _defaultMethodSubtitle(
                                ref.watch(defaultPaymentMethodProvider),
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const ManagePaymentMethodsScreen(),
                                ),
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.forum_rounded,
                              title: 'AI Assistant',
                              subtitle: aiConfigured
                                  ? 'Ask about spending, budget, history'
                                  : 'Sign in to enable AI features',
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AiChatScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Reminders',
                          rows: [
                            _SettingRow(
                              icon: Icons.notifications_active_rounded,
                              title: 'Enable reminders',
                              subtitle: ReminderNotifications.supported
                                  ? 'On the dashboard, and once a day on your '
                                        'phone'
                                  : 'On the dashboard',
                              trailing: Switch(
                                value: remindersOn,
                                onChanged: (v) =>
                                    _setReminders(context, ref, v),
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.warning_amber_rounded,
                              title: 'Budget warnings',
                              trailing: Switch(
                                value: settings.budgetWarningReminderEnabled,
                                onChanged: remindersOn
                                    ? settingsNotifier
                                          .setBudgetWarningReminderEnabled
                                    : null,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.schedule_rounded,
                              title: 'Debts paid late to you',
                              trailing: Switch(
                                value:
                                    settings.overdueReceivableReminderEnabled,
                                onChanged: remindersOn
                                    ? settingsNotifier
                                          .setOverdueReceivableReminderEnabled
                                    : null,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.repeat_rounded,
                              title: 'Recurring due',
                              trailing: Switch(
                                value: settings.recurringDueReminderEnabled,
                                onChanged: remindersOn
                                    ? settingsNotifier
                                          .setRecurringDueReminderEnabled
                                    : null,
                              ),
                            ),
                            if (ref.watch(cardsProvider).isNotEmpty)
                              _SettingRow(
                                icon: Icons.credit_card_outlined,
                                title: 'Card bill due',
                                trailing: Switch(
                                  value: settings.cardBillReminderEnabled,
                                  onChanged: remindersOn
                                      ? settingsNotifier
                                            .setCardBillReminderEnabled
                                      : null,
                                ),
                              ),
                            _SettingRow(
                              icon: Icons.calendar_month_rounded,
                              title: 'Monthly budget',
                              trailing: Switch(
                                value: settings.monthlyBudgetReminderEnabled,
                                onChanged: remindersOn
                                    ? settingsNotifier
                                          .setMonthlyBudgetReminderEnabled
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      twoUp(
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Transactions',
                          rows: [
                            if (_readsSms) ...[
                              _SettingRow(
                                icon: Icons.manage_search_rounded,
                                title: 'Detect payments from',
                                subtitle: settings.smsAutoDetectEnabled
                                    ? 'Bank SMS on this phone'
                                    : 'Bank emails',
                                onTap: () => _chooseDetection(context, ref),
                              ),
                              if (settings.smsAutoDetectEnabled)
                                _SettingRow(
                                  icon: Icons.notifications_active_rounded,
                                  title: 'Notify on detection',
                                  subtitle:
                                      'Add or ignore from the notification',
                                  trailing: Switch(
                                    value: settings.smsNotifyEnabled,
                                    onChanged: (v) =>
                                        _setSmsNotify(context, ref, v),
                                  ),
                                ),
                            ],
                            if (ref.watch(isAuthenticatedProvider) &&
                                !(_readsSms && settings.smsAutoDetectEnabled))
                              const _BankEmailsRow(),
                            if (_readsSms && settings.smsAutoDetectEnabled)
                              _SettingRow(
                                icon: Icons.bug_report_rounded,
                                title: 'Try an SMS',
                                subtitle: 'Paste one to see what Lekha reads',
                                onTap: () =>
                                    _showSimulateSmsDialog(context, ref),
                              ),
                            if (kIsWeb)
                              // Web had no version anywhere, so "is my browser
                              // running the latest build?" was unanswerable —
                              // a stale cached PWA looked identical to a
                              // feature that never shipped.
                              _SettingRow(
                                icon: Icons.public_rounded,
                                title: 'App version',
                                subtitle: 'v${appVersion ?? '…'} · web',
                                trailing: _PillButton(
                                  label: 'Reload',
                                  onTap: () => reloadForUpdate(),
                                ),
                              )
                            else
                              _SettingRow(
                                icon: Icons.system_update_rounded,
                                title: 'App version',
                                // Distinguishes "checked, you're current" from
                                // "couldn't reach GitHub" — the old row claimed
                                // up to date when the check had failed.
                                subtitle: updateVersion != null
                                    ? 'Update available — v${updateVersion.version}'
                                    : updateCheckFailed
                                    ? 'v${appVersion ?? '…'} · couldn\'t check'
                                    : 'v${appVersion ?? '…'} · up to date',
                                trailing: updateVersion != null
                                    ? _PillButton(
                                        label: 'Update',
                                        onTap: () => runAppUpdate(
                                          context,
                                          updateVersion,
                                        ),
                                      )
                                    : null,
                              ),
                          ],
                        ),
                        _SettingsGroup(
                          stretch: isWide,
                          label: 'Data & backup',
                          rows: [
                            _SettingRow(
                              icon: Icons.file_upload_outlined,
                              title: 'Export center',
                              subtitle: export.lastFile != null
                                  ? 'Last: ${export.lastFile!.fileName}'
                                  : null,
                              onTap: () => showExportModal(context),
                            ),
                            _SettingRow(
                              icon: Icons.backup_rounded,
                              title: 'Local backups',
                              subtitle: backups.backups.isEmpty
                                  ? 'No restore points yet'
                                  : '${backups.backups.length} restore '
                                        '${backups.backups.length == 1 ? 'point' : 'points'} · tap to restore',
                              trailing: backups.isLoading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : _PillButton(
                                      label: 'Create',
                                      onTap: () =>
                                          backupNotifier.createBackup(),
                                    ),
                              onTap: () => _showBackupsSheet(
                                context,
                                backupNotifier,
                                backups.backups,
                              ),
                            ),
                            _SettingRow(
                              icon: Icons.ios_share_rounded,
                              title: 'Export / share backup',
                              subtitle: 'Save a restorable file off your phone',
                              onTap: backups.isLoading
                                  ? null
                                  : () => backupNotifier.exportBackupFile(),
                            ),
                            _SettingRow(
                              icon: Icons.file_open_rounded,
                              title: 'Import backup file',
                              onTap: backups.isLoading
                                  ? null
                                  : () async {
                                      final picked = await backupNotifier
                                          .pickBackup();
                                      if (picked == null || !context.mounted) {
                                        return;
                                      }
                                      if (await _confirmRestore(
                                        context,
                                        picked.about,
                                      )) {
                                        await backupNotifier.importBackup(
                                          picked.snapshot,
                                        );
                                      }
                                    },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start new salary cycle?'),
        content: const Text(
          'Dashboard and budget tracking restart from the date you pick. '
          'Previous records remain saved for history and analytics.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Pick date'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    // Salary lands early some months and late others, so the cycle must be
    // able to start on the day the money actually arrived — not just today.
    final start = await _pickCycleStart(context, ref);
    if (start == null || !context.mounted) return;
    await ref
        .read(settingsProvider.notifier)
        .resetSalaryCycle(startDate: start);
    if (!context.mounted) return;
    await showCycleResetRecap(context, ref);
  }

  /// Date picker for a new cycle's first day, defaulting to the salary day
  /// this month when one is set, else today. Never allows a future start.
  static Future<DateTime?> _pickCycleStart(
    BuildContext context,
    WidgetRef ref,
  ) {
    final settings = ref.read(settingsProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var initial = today;
    final day = settings.salaryDay;
    if (day != null) {
      final lastDayOfMonth = DateTime(now.year, now.month + 1, 0).day;
      final thisMonth = DateTime(
        now.year,
        now.month,
        day.clamp(1, lastDayOfMonth),
      );
      if (!thisMonth.isAfter(today)) initial = thisMonth;
    }
    return showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: today,
      helpText: 'Cycle starts on',
    );
  }

  Future<bool> _confirmRestore(
    BuildContext context,
    BackupMetadata item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup?'),
        content: Text(
          'This will replace what is in this account with:\n'
          '${item.expenseCount} ${AppFormatters.plural(item.expenseCount, 'expense', 'expenses')}, '
          '${item.receivableCount} ${AppFormatters.plural(item.receivableCount, 'receivable', 'receivables')}, '
          '${item.payableCount} ${AppFormatters.plural(item.payableCount, 'payable', 'payables')}, '
          '${item.recurringTemplateCount} recurring '
          '${AppFormatters.plural(item.recurringTemplateCount, 'template', 'templates')}.\n\n'
          'Backup from ${_formatCycleDate(item.createdAt)}. What you have now is '
          'saved under Local backups first, on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// List local restore points; each restores via the existing confirm flow.
  void _showBackupsSheet(
    BuildContext context,
    BackupNotifier backupNotifier,
    List<BackupMetadata> items,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Local backups',
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Text(
                  'No backups yet. Tap Create to make a restore point.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in items)
                      ListTile(
                        leading: const Icon(Icons.history_rounded),
                        title: Text(
                          'Backup · ${AppFormatters.getRelativeTime(item.createdAt)}',
                        ),
                        subtitle: Text(
                          '${item.expenseCount} exp · ${item.receivableCount} recv · ${item.payableCount} pay',
                        ),
                        trailing: _PillButton(
                          label: 'Restore',
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            if (await _confirmRestore(context, item)) {
                              await backupNotifier.restoreLocalBackup(
                                item.backupId,
                              );
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Also used on first run.
Future<void> pickCurrency(BuildContext context, WidgetRef ref) => _pickOption(
  context,
  title: 'Currency',
  note: 'Amounts you already saved keep their number. Nothing is converted.',
  options: currencyNames.keys.toList(),
  current: ref.read(settingsProvider).currency,
  labelOf: currencyLabel,
  onSelected: ref.read(settingsProvider.notifier).setCurrency,
);

Future<void> _pickOption(
  BuildContext context, {
  required String title,
  required List<String> options,
  required String current,
  required ValueChanged<String> onSelected,
  String Function(String)? labelOf,
  String? note,
}) async {
  final selected = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppTheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                title,
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  note,
                  style: Theme.of(
                    ctx,
                  ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final option in options)
                    ListTile(
                      title: Text(labelOf?.call(option) ?? option),
                      trailing: option == current
                          ? Icon(Icons.check_rounded, color: cs.primary)
                          : null,
                      onTap: () => Navigator.of(ctx).pop(option),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
  if (selected != null) onSelected(selected);
}

/// Edit the dashboard-greeting display name.
Future<void> _editDisplayName(BuildContext context, WidgetRef ref) async {
  final ctrl = TextEditingController(
    text: ref.read(settingsProvider).displayName,
  );
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Display name'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(hintText: 'Your name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (name != null && name.isNotEmpty) {
    await ref.read(settingsProvider.notifier).setDisplayName(name);
  }
}

/// Debug: run a pasted SMS body through the detection pipeline.
Future<void> _showSimulateSmsDialog(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  final body = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Try an SMS'),
      content: TextField(
        controller: controller,
        minLines: 3,
        maxLines: 6,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Paste a bank SMS body…'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text),
          child: const Text('Run'),
        ),
      ],
    ),
  );
  if (body == null || body.trim().isEmpty) return;
  final added = await ref.read(smsCaptureServiceProvider).simulate(body.trim());
  ref.read(pendingTransactionsProvider.notifier).refresh();
  if (!context.mounted) return;
  showNotice(
    added
        ? 'Detected — see the "Detected" section in Expenses.'
        : 'Not a debit, or no amount found.',
  );
}

String _defaultMethodSubtitle(String? method) =>
    method == null ? 'Edit the list, pick a default' : 'Default: $method';

/// Store the toggle, mirror it to the native receiver, and say so when Android
/// withholds the permission — otherwise the switch reads "on" while nothing
/// ever arrives.
Future<void> _setSmsNotify(BuildContext context, WidgetRef ref, bool on) async {
  await ref.read(settingsProvider.notifier).setSmsNotifyEnabled(on);
  final allowed = await ref.read(smsCaptureServiceProvider).setNotify(on);
  if (!on || allowed || !context.mounted) return;
  showNotice('Allow notifications for Lekha in system settings to get these.');
}

/// Turning reminders on is what asks for the Android 13 notification
/// permission — never at launch. A refusal turns the switch back off rather
/// than leaving it on next to a phone that will stay silent.
Future<void> _setReminders(BuildContext context, WidgetRef ref, bool on) async {
  final notifier = ref.read(settingsProvider.notifier);
  if (!on) {
    await notifier.setRemindersEnabled(false);
    await ReminderNotifications.cancel();
    return;
  }
  await notifier.setRemindersEnabled(true);
  if (!ReminderNotifications.supported) return;
  final granted = await ReminderNotifications.requestPermission();
  if (granted) return;
  await notifier.setRemindersEnabled(false);
  if (!context.mounted) return;
  showNotice('Notifications are off for Lekha in Android settings');
}

String _categoryBudgetsSubtitle(Map<String, double> budgets) {
  if (budgets.isEmpty) return 'Cap the categories that get away from you';
  final total = budgets.values.fold<double>(0, (sum, v) => sum + v);
  final count = budgets.length;
  return '$count ${count == 1 ? 'category' : 'categories'} capped · '
      '${AppFormatters.formatCurrency(total)} a cycle';
}

/// dd/MM/yyyy in the reader's own timezone.
///
/// `.toLocal()` first: `.day` and `.month` on a UTC DateTime are UTC calendar
/// fields, and this is handed `lastSyncedAt`, which is deliberately stored UTC.
/// That is what showed "Last synced 20/08" for a sync that happened on the
/// 21st. A no-op for the cycle dates, which are already local.
String _formatCycleDate(DateTime date) {
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return '$day/$month/${local.year}';
}

/// "7th", "1st", "22nd" — used wherever the salary day is shown.
String _ordinal(int day) {
  if (day >= 11 && day <= 13) return '${day}th';
  switch (day % 10) {
    case 1:
      return '${day}st';
    case 2:
      return '${day}nd';
    case 3:
      return '${day}rd';
    default:
      return '${day}th';
  }
}

/// A tiny uppercase section label above a frosted card of rows.
class _SettingsGroup extends StatelessWidget {
  final String label;
  final List<Widget> rows;

  /// True inside the desktop IntrinsicHeight pairs: the card fills the row
  /// height so paired groups share a bottom edge. Must stay a plain flag —
  /// a LayoutBuilder here would report zero intrinsic height in release
  /// builds and collapse the row.
  final bool stretch;

  const _SettingsGroup({
    required this.label,
    required this.rows,
    this.stretch = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final divided = <Widget>[];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        divided.add(
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
        );
      }
      divided.add(rows[i]);
    }

    final card = GlassCard(
      padding: EdgeInsets.zero,
      child: Column(children: divided),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              label,
              style: TextStyle(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          if (stretch) Expanded(child: card) else card,
        ],
      ),
    );
  }
}

/// Only Android lets an app read SMS.
bool get _readsSms =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// SMS or email, one at a time: with both on, every payment is reported twice.
Future<void> _chooseDetection(BuildContext context, WidgetRef ref) async {
  final useSms = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.sms_rounded),
            title: const Text('Bank SMS on this phone'),
            subtitle: const Text(
              'Nothing to set up. Some banks no longer send an SMS for small '
              'payments, so a few may be missed.',
            ),
            onTap: () => Navigator.of(ctx).pop(true),
          ),
          ListTile(
            leading: const Icon(Icons.mark_email_read_rounded),
            title: const Text('Bank emails'),
            subtitle: const Text(
              'Works on every device. Takes 5 minutes to set up on a computer.',
            ),
            onTap: () => Navigator.of(ctx).pop(false),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (useSms == null || !context.mounted) return;
  await ref.read(settingsProvider.notifier).setSmsAutoDetectEnabled(useSms);
  final sms = ref.read(smsCaptureServiceProvider);
  final email = ref.read(emailConnectionProvider.notifier);
  // Waited for: nothing on this screen loads it while SMS is the choice, and
  // "not loaded yet" was taken for "never connected", which left it paused.
  final connected = await ref
      .read(emailConnectionProvider.future)
      .then((c) => c != null, onError: (_) => false);
  if (useSms) {
    await sms.requestPermission();
    if (connected) await email.setPaused(true);
    return;
  }
  await sms.setNotify(false); // No SMS detection, nothing to notify about.
  if (connected) await email.setPaused(false);
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const ConnectEmailScreen()));
}

/// Bank emails, with how they are doing.
class _BankEmailsRow extends ConsumerWidget {
  const _BankEmailsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(emailConnectionProvider).valueOrNull;
    final health = connection == null
        ? null
        : emailHealth(connection, DateTime.now());
    return _SettingRow(
      icon: Icons.mark_email_read_rounded,
      title: 'Bank emails',
      subtitle: connection == null
          ? 'Find payments in your bank emails by themselves'
          : emailStatusText(connection, health!),
      // Going quiet is the only sign that a script has stopped, so say it here.
      subtitleColor: health == EmailHealth.quiet
          ? CalmColors.of(context).warning
          : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ConnectEmailScreen()),
      ),
    );
  }
}

/// What the last sync on this device saw and decided. Compared side by side
/// across two devices, it shows which one is out of step and why.
void _showSyncDetails(BuildContext context, SyncState sync) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Sync details'),
      content: SelectableText(
        [
          if (sync.lastAttemptAt != null)
            'Last attempt ${AppFormatters.formatDateTime(sync.lastAttemptAt!)}',
          sync.detail ?? 'Nothing recorded yet. Tap Sync now, then look again.',
        ].join('\n\n'),
        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  /// Lets a row raise its own alarm (e.g. iPhone SMS capture gone quiet).
  final Color? subtitleColor;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.value,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final showChevron = onTap != null && trailing == null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 19, color: cs.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: subtitleColor ?? cs.onSurfaceVariant,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 10),
                Text(
                  value!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
              if (trailing != null)
                trailing!
              else if (showChevron) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Small bordered violet pill button (Reset / Restore).
/// Signing out first saves the latest changes to the account, which takes a
/// moment on a slow connection, so it says so and cannot be pressed twice.
class _SignOutButton extends ConsumerWidget {
  const _SignOutButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(authStateProvider.select((s) => s.isLoading));
    return _PillButton(
      label: busy ? 'Signing out…' : 'Sign out',
      onTap: busy
          ? null
          : () async {
              final done = await ref.read(authStateProvider.notifier).logout();
              if (!done) showNotice("Couldn't sign you out. Try again.");
            },
    );
  }
}

class _PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const _PillButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: cs.primary,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.primary.withValues(alpha: 0.3)),
        ),
      ),
      child: Text(label, style: const TextStyle(fontSize: 14)),
    );
  }
}
