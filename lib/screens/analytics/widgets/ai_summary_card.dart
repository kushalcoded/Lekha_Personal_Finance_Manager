import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_icons.dart';
import '../../../core/navigation/navigation_models.dart';
import '../../../core/navigation/navigation_provider.dart';
import '../../../models/ai/dashboard_insight.dart';
import '../../../models/reminder/reminder_model.dart';
import '../../../providers/ai_providers.dart';
import '../../../providers/auth/auth_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/ai_text.dart';
import '../../../widgets/common/form_bits.dart';
import '../../../widgets/common/glass.dart';
import '../../settings/providers/reminder_providers.dart';

/// An app alert as a point on the summary card, for when the AI summary is
/// not available — signed out, offline, or over the daily limit. The alerts
/// used to have a card of their own saying the same things as this one.
DashboardInsight _insightFromReminder(AppReminder reminder) => DashboardInsight(
  tone: switch (reminder.severity) {
    ReminderSeverity.danger => InsightTone.alert,
    ReminderSeverity.warning => InsightTone.warn,
    ReminderSeverity.success => InsightTone.good,
    ReminderSeverity.info => InsightTone.info,
  },
  text: reminder.message,
  target: switch (reminder.type) {
    ReminderType.overdueReceivable => InsightTarget.debts,
    ReminderType.upcomingRecurringExpense => InsightTarget.expenses,
    ReminderType.budgetWarning => InsightTarget.insights,
    ReminderType.monthlyBudgetPrompt => InsightTarget.insights,
    // A card bill is money owed, and Debts is where cards live.
    ReminderType.cardBillDue => InsightTarget.debts,
  },
);

/// The AI summary: two or three points, most urgent first, each with a dot
/// that says at a glance whether it needs doing (red), watching (amber) or is
/// fine (green), and a tap through to the screen it is about.
///
/// Deliberately a plain card. The accent rail and "AI" badge it had were
/// decoration; the label says where the words came from.
class AiSummaryCard extends ConsumerWidget {
  final AsyncValue<DashboardSummary?> aiSummary;
  final double bottomGap;

  const AiSummaryCard({required this.aiSummary, this.bottomGap = 0});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = aiSummary.valueOrNull;
    // No AI answer, and none coming: fall back to the app's own alerts, so the
    // card still says what needs doing.
    final fallback = summary == null && !aiSummary.isLoading
        ? [
            for (final r in ref.watch(upcomingRemindersProvider).take(3))
              _insightFromReminder(r),
          ]
        : const <DashboardInsight>[];
    if (summary == null && !aiSummary.isLoading && fallback.isEmpty) {
      return const SizedBox.shrink();
    }
    final items = summary?.items ?? fallback;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final calm = CalmColors.of(context);
    final userId = ref.read(currentUserIdProvider) ?? localUserId;

    Color dot(InsightTone tone) => switch (tone) {
      InsightTone.alert => cs.error,
      InsightTone.warn => calm.warning,
      InsightTone.good => calm.positive,
      InsightTone.info => cs.onSurfaceVariant,
    };

    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(AppTheme.blockInset, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FieldLabel(summary == null ? 'Needs attention' : 'AI summary'),
                if (summary != null)
                  Text(
                    ' · ${AppFormatters.getRelativeTime(summary.generatedAt).toLowerCase()}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh summary',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(AppIcons.refreshCw, size: 18),
                  onPressed: aiSummary.isLoading
                      ? null
                      : () =>
                            ref.invalidate(dashboardAiSummaryProvider(userId)),
                ),
              ],
            ),
            if (summary == null && aiSummary.isLoading)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 10, 6),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Reading this cycle…',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              )
            else
              for (final item in items)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: item.target == null
                      ? null
                      : () => ref.read(navigationProvider.notifier).navigateTo(
                          switch (item.target!) {
                            InsightTarget.debts => NavigationTab.debts,
                            InsightTarget.expenses => NavigationTab.expenses,
                            InsightTarget.insights => NavigationTab.insights,
                          },
                        ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 7, 4, 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          // Centres the dot on the first line of text.
                          padding: const EdgeInsets.only(top: 7),
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dot(item.tone),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AiText(
                            item.text,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.4,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 24,
                          child: item.target == null
                              ? null
                              : Icon(
                                  AppIcons.chevronRight,
                                  size: 18,
                                  color: cs.onSurfaceVariant,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
