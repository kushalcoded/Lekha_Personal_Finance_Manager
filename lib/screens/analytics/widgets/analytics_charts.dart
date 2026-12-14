import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_icons.dart';
import '../../../utils/formatters/formatters.dart';
import '../models/analytics_models.dart';
import 'analytics_empty_state.dart';
import 'axis_labels.dart';

class MonthlySpendingBarChart extends StatelessWidget {
  final List<MonthlyTotal> data;

  const MonthlySpendingBarChart({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return const AnalyticsEmptyState(
        title: 'No monthly data',
        message: 'Your monthly totals will appear here.',
        icon: AppIcons.chartColumn,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxValue = data
        .map((e) => e.total)
        .fold<double>(0.0, (a, b) => a > b ? a : b);

    return SizedBox(
      height: 220,
      child: LayoutBuilder(
        builder: (context, box) {
          final textScaler = MediaQuery.textScalerOf(context);
          final axisLabels = [
            for (final d in data) DateFormat('MMM').format(d.month),
          ];
          final labelStyle = theme.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          );
          final step = axisLabelStep(
            width: box.maxWidth,
            labels: axisLabels,
            style: labelStyle,
            textScaler: textScaler,
            bars: true,
          );
          return BarChart(
            BarChartData(
              alignment: BarChartAlignment.spaceAround,
              maxY: maxValue <= 0 ? 1 : maxValue * 1.2,
              barTouchData: BarTouchData(
                enabled: true,
                touchTooltipData: BarTouchTooltipData(
                  tooltipPadding: const EdgeInsets.all(8),
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final month = data[group.x.toInt()].month;
                    final label = DateFormat('MMM').format(month);
                    return BarTooltipItem(
                      '$label\n${AppFormatters.formatCurrency(rod.toY)}',
                      theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ) ??
                          const TextStyle(),
                    );
                  },
                ),
              ),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: axisLabelSpace(textScaler),
                    interval: 1,
                    getTitlesWidget: (value, meta) {
                      final index = value.round();
                      // The ends of the axis lie between points.
                      if ((value - index).abs() > 0.01 ||
                          index < 0 ||
                          index >= data.length ||
                          !axisLabelShown(index, data.length, step)) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(axisLabels[index], style: labelStyle),
                      );
                    },
                  ),
                ),
              ),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: maxValue <= 0 ? 1 : maxValue / 4,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: colorScheme.outline.withValues(alpha: 0.15),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              barGroups: data.asMap().entries.map((entry) {
                final index = entry.key;
                final total = entry.value.total;
                // Spec chart rule: history bars 32% accent, current bar full.
                final isCurrent = index == data.length - 1;
                return BarChartGroupData(
                  x: index,
                  barRods: [
                    // Mockup: wide rectangular bars, slight rounding, no
                    // background track.
                    BarChartRodData(
                      toY: total,
                      width: 30,
                      borderRadius: BorderRadius.circular(8),
                      color: colorScheme.onSurface.withValues(
                        alpha: isCurrent ? 1 : 0.32,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          );
        },
      ),
    );
  }
}

class SpendingTrendLineChart extends StatelessWidget {
  final List<TrendPoint> points;
  final String period;

  const SpendingTrendLineChart({
    super.key,
    required this.points,
    required this.period,
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const AnalyticsEmptyState(
        title: 'No trend data',
        message: 'Your spending trend will show here.',
        icon: AppIcons.chartLine,
      );
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final maxValue = points
        .map((e) => e.total)
        .fold<double>(0.0, (a, b) => a > b ? a : b);

    return SizedBox(
      height: 220,
      child: LayoutBuilder(
        builder: (context, box) {
          final textScaler = MediaQuery.textScalerOf(context);
          final axisLabels = [
            for (final p in points) _trendLabel(p.date, period),
          ];
          final labelStyle = theme.textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          );
          final step = axisLabelStep(
            width: box.maxWidth,
            labels: axisLabels,
            style: labelStyle,
            textScaler: textScaler,
          );
          final room = axisEdgeRoom(
            width: box.maxWidth,
            labels: axisLabels,
            style: labelStyle,
            textScaler: textScaler,
          );
          return LineChart(
            LineChartData(
              minX: -room,
              maxX: points.length - 1 + room,
              minY: 0,
              maxY: maxValue <= 0 ? 1 : maxValue * 1.2,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: maxValue <= 0 ? 1 : maxValue / 4,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: colorScheme.outline.withValues(alpha: 0.15),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: axisLabelSpace(textScaler),
                    interval: 1,
                    getTitlesWidget: (value, meta) {
                      final index = value.round();
                      // The ends of the axis lie between points.
                      if ((value - index).abs() > 0.01 ||
                          index < 0 ||
                          index >= points.length ||
                          !axisLabelShown(index, points.length, step)) {
                        return const SizedBox.shrink();
                      }
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(axisLabels[index], style: labelStyle),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                enabled: true,
                touchTooltipData: LineTouchTooltipData(
                  tooltipPadding: const EdgeInsets.all(8),
                  getTooltipItems: (spots) {
                    return spots.map((spot) {
                      final index = spot.x.toInt();
                      final date = points[index].date;
                      final label = period == 'week'
                          ? DateFormat('EEE, MMM d').format(date)
                          : DateFormat('MMM d').format(date);
                      return LineTooltipItem(
                        '$label\n${AppFormatters.formatCurrency(spot.y)}',
                        theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ) ??
                            const TextStyle(),
                      );
                    }).toList();
                  },
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: points
                      .asMap()
                      .entries
                      .map(
                        (entry) =>
                            FlSpot(entry.key.toDouble(), entry.value.total),
                      )
                      .toList(),
                  isCurved: true,
                  // Never dips below a value that was never reached.
                  preventCurveOverShooting: true,
                  curveSmoothness: 0.25,
                  color: colorScheme.primary,
                  barWidth: 3,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, bar, index) {
                      return FlDotCirclePainter(
                        radius: 4,
                        color: colorScheme.surface,
                        strokeColor: colorScheme.primary,
                        strokeWidth: 2,
                      );
                    },
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: colorScheme.primary.withValues(alpha: 0.12),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class PaymentMethodBreakdown extends StatelessWidget {
  final List<PaymentMethodStat> stats;

  const PaymentMethodBreakdown({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final total = stats.fold<double>(0.0, (sum, stat) => sum + stat.amount);

    if (total <= 0) {
      return const AnalyticsEmptyState(
        title: 'Payment methods not tracked yet',
        message: 'Add payment method info to unlock this breakdown.',
        icon: AppIcons.creditCard,
      );
    }

    // Mockup: only methods actually used, violet bars whose intensity
    // tracks their share.
    final visible = stats.where((s) => s.amount > 0).toList();
    final maxShare = visible.fold<double>(
      0,
      (m, s) => s.share > m ? s.share : m,
    );

    return Column(
      children: visible.map((stat) {
        final barColor = colorScheme.onSurface.withValues(
          alpha: maxShare <= 0 ? 1.0 : 0.28 + 0.72 * (stat.share / maxShare),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      stat.method,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    AppFormatters.formatCurrency(stat.amount),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${(stat.share * 100).toStringAsFixed(0)}%',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LinearProgressIndicator(
                  value: stat.share,
                  minHeight: 8,
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

String _trendLabel(DateTime date, String period) => switch (period) {
  'week' => DateFormat('E').format(date),
  'month' => DateFormat('MMM d').format(date),
  _ => DateFormat('MMM').format(date),
};
