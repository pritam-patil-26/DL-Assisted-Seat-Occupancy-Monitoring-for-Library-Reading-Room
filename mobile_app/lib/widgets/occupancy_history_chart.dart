import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/occupancy_history_item.dart';

enum ChartMetric { percentage, seats }

/// Interactive `fl_chart` trend card with a Percentage / Seats toggle and
/// record-limit selector chips.
class OccupancyHistoryChartCard extends StatefulWidget {
  const OccupancyHistoryChartCard({
    super.key,
    required this.records,
    required this.selectedLimit,
    required this.onLimitChanged,
    this.errorMessage,
  });

  /// Records as returned by the backend (newest first).
  final List<OccupancyHistoryItem> records;
  final int selectedLimit;
  final ValueChanged<int> onLimitChanged;
  final String? errorMessage;

  @override
  State<OccupancyHistoryChartCard> createState() =>
      _OccupancyHistoryChartCardState();
}

class _OccupancyHistoryChartCardState extends State<OccupancyHistoryChartCard> {
  static final DateFormat _axisTime = DateFormat('HH:mm');
  ChartMetric _metric = ChartMetric.percentage;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // Backend returns newest -> oldest; plot chronologically left -> right.
    final chronological = widget.records.reversed.toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Occupancy Trend',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        chronological.isEmpty
                            ? 'No recorded points yet'
                            : '${chronological.length} record${chronological.length == 1 ? '' : 's'} shown',
                        style: textTheme.labelSmall?.copyWith(
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                SegmentedButton<ChartMetric>(
                  segments: const [
                    ButtonSegment(
                      value: ChartMetric.percentage,
                      label: Text('%'),
                    ),
                    ButtonSegment(
                      value: ChartMetric.seats,
                      label: Text('Seats'),
                    ),
                  ],
                  selected: {_metric},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onSelectionChanged: (selection) {
                    setState(() => _metric = selection.first);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [20, 50, 100].map((limit) {
                return ChoiceChip(
                  label: Text('Last $limit'),
                  selected: widget.selectedLimit == limit,
                  visualDensity: VisualDensity.compact,
                  onSelected: (selected) {
                    if (selected) widget.onLimitChanged(limit);
                  },
                );
              }).toList(),
            ),
            if (widget.errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'History refresh issue: ${widget.errorMessage}',
                        style: textTheme.bodySmall?.copyWith(
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: chronological.isEmpty
                  ? _buildEmptyState(context)
                  : _buildChart(chronological),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.show_chart_rounded,
            size: 36,
            color: Color(0xFF94A3B8),
          ),
          const SizedBox(height: 8),
          Text(
            'No occupancy history recorded yet.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: const Color(0xFF475569),
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            'Trend points appear automatically as the camera syncs data.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: const Color(0xFF64748B),
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildChart(List<OccupancyHistoryItem> items) {
    final isPct = _metric == ChartMetric.percentage;
    final lineColor = isPct ? AppTheme.primary : AppTheme.secondary;
    final spots = <FlSpot>[];

    double maxSeatValue = 10;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final y = isPct
          ? item.occupancyPercentage.clamp(0.0, 100.0)
          : item.occupiedSeats.toDouble();
      if (!isPct) {
        maxSeatValue = math.max(maxSeatValue, y);
        maxSeatValue = math.max(maxSeatValue, item.totalSeats.toDouble());
      }
      spots.add(FlSpot(i.toDouble(), y));
    }

    final double maxY = isPct ? 100 : (maxSeatValue * 1.1).ceilToDouble();
    final double yInterval = isPct
        ? 25
        : math.max(1, (maxY / 4).ceilToDouble());
    final double xInterval =
        items.length <= 4 ? 1 : (items.length - 1) / 3;
    final bool singlePoint = items.length == 1;

    return Padding(
      padding: const EdgeInsets.only(right: 10, top: 4),
      child: LineChart(
        LineChartData(
          minX: singlePoint ? -0.5 : 0,
          maxX: singlePoint ? 0.5 : (items.length - 1).toDouble(),
          minY: 0,
          maxY: maxY,
          clipData: const FlClipData.none(),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (_) => const FlLine(
            color: Color(0xFFE2E8F0),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: yInterval,
              getTitlesWidget: (value, meta) {
                final label = isPct
                    ? '${value.toInt()}%'
                    : '${value.toInt()}';
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: xInterval,
              getTitlesWidget: (value, meta) {
                final idx = value.round();
                if (idx < 0 || idx >= items.length || (value - idx).abs() > 0.2) {
                  return const SizedBox.shrink();
                }
                final dt = items[idx].recordedAt;
                final text = dt == null ? '#${idx + 1}' : _axisTime.format(dt.toLocal());
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Color(0xFF64748B),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF0F172A),
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final idx = spot.x.round().clamp(0, items.length - 1);
                final item = items[idx];
                final timeStr = Formatters.shortTime(item.recordedAt);
                final valueStr = isPct
                    ? Formatters.percentage(item.occupancyPercentage)
                    : '${item.occupiedSeats} / ${item.totalSeats} seats';
                return LineTooltipItem(
                  '$valueStr\n$timeStr',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                );
              }).toList();
            },
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: !singlePoint,
            preventCurveOverShooting: true,
            color: lineColor,
            barWidth: 2.8,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: items.length <= 15,
              getDotPainter: (spot, percent, bar, index) =>
                  FlDotCirclePainter(
                radius: singlePoint ? 5 : 3.2,
                color: lineColor,
                strokeWidth: 1.5,
                strokeColor: Colors.white,
              ),
            ),
            belowBarData: BarAreaData(
              show: !singlePoint,
              color: lineColor.withValues(alpha: 0.12),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
