import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/occupancy_snapshot.dart';

/// Hero card featuring an animated circular occupancy ring, semantic status
/// badge, and seat summary.
class OccupancyGaugeCard extends StatelessWidget {
  const OccupancyGaugeCard({
    super.key,
    required this.snapshot,
  });

  final OccupancySnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final pct = snapshot.occupancyPercentage.clamp(0.0, 100.0);
    final statusColor = AppTheme.occupancyColor(
      snapshot.occupancyPercentage,
      overCapacity: snapshot.overCapacity,
    );
    final statusLabel = Formatters.occupancyStatus(
      snapshot.occupancyPercentage,
      overCapacity: snapshot.overCapacity,
    );

    final graceText = snapshot.gracePeriodSeconds ==
            snapshot.gracePeriodSeconds.roundToDouble()
        ? '${snapshot.gracePeriodSeconds.toInt()}s'
        : '${snapshot.gracePeriodSeconds.toStringAsFixed(1)}s';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 310;
            final gauge = _AnimatedGaugeRing(
              percentage: pct,
              color: statusColor,
            );
            final details = _GaugeDetails(
              statusLabel: statusLabel,
              statusColor: statusColor,
              snapshot: snapshot,
              graceText: graceText,
              textTheme: textTheme,
              centered: compact,
            );

            if (compact) {
              return Column(
                children: [
                  gauge,
                  const SizedBox(height: 16),
                  details,
                ],
              );
            }

            return Row(
              children: [
                gauge,
                const SizedBox(width: 22),
                Expanded(child: details),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AnimatedGaugeRing extends StatelessWidget {
  const _AnimatedGaugeRing({
    required this.percentage,
    required this.color,
  });

  final double percentage;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 124,
      height: 124,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: percentage),
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
        builder: (context, animatedPct, _) {
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 124,
                height: 124,
                child: CircularProgressIndicator(
                  value: (animatedPct / 100).clamp(0.0, 1.0),
                  strokeWidth: 11,
                  strokeCap: StrokeCap.round,
                  backgroundColor: color.withValues(alpha: 0.14),
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    Formatters.percentage(animatedPct),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F172A),
                        ),
                  ),
                  Text(
                    'occupied',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: const Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GaugeDetails extends StatelessWidget {
  const _GaugeDetails({
    required this.statusLabel,
    required this.statusColor,
    required this.snapshot,
    required this.graceText,
    required this.textTheme,
    required this.centered,
  });

  final String statusLabel;
  final Color statusColor;
  final OccupancySnapshot snapshot;
  final String graceText;
  final TextTheme textTheme;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final alignment =
        centered ? CrossAxisAlignment.center : CrossAxisAlignment.start;

    return Column(
      crossAxisAlignment: alignment,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                snapshot.overCapacity
                    ? Icons.warning_amber_rounded
                    : Icons.circle,
                size: snapshot.overCapacity ? 14 : 9,
                color: statusColor,
              ),
              const SizedBox(width: 6),
              Text(
                statusLabel,
                style: textTheme.labelMedium?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '${snapshot.occupiedSeats} of ${snapshot.totalSeats} seats',
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          snapshot.availableSeats == 0
              ? 'No empty seats estimated right now.'
              : '${snapshot.availableSeats} seats estimated available.',
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: textTheme.bodySmall?.copyWith(
            color: const Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.timer_outlined,
              size: 14,
              color: Color(0xFF64748B),
            ),
            const SizedBox(width: 4),
            Text(
              'Grace period: $graceText',
              style: textTheme.labelSmall?.copyWith(
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
