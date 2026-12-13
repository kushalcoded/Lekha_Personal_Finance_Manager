import 'package:flutter/material.dart';

import '../../../core/constants/category_styles.dart';
import '../../../utils/formatters/formatters.dart';
import '../../../widgets/common/blocks.dart';

/// Categories, biggest first, each with its amount and a bar against the
/// biggest one.
class CategoryBreakdown extends StatelessWidget {
  final List<MapEntry<String, double>> categories;
  final ValueChanged<String>? onTap;

  const CategoryBreakdown({super.key, required this.categories, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final max = categories.first.value;
    return Column(
      children: [
        for (final MapEntry(key: name, value: amount) in categories)
          InkWell(
            onTap: onTap == null ? null : () => onTap!(name),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  CategoryBadge(name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              AppFormatters.formatCurrency(amount),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: max > 0 ? (amount / max).clamp(0.02, 1.0) : 0,
                          minHeight: 8,
                          borderRadius: BorderRadius.circular(999),
                          backgroundColor: theme.colorScheme.surface,
                          color: CategoryStyles.of(name).color,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
