import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/occupancy_history_item.dart';
import '../models/occupancy_snapshot.dart';
import '../state/librarian_controller.dart';
import '../widgets/history_list_tile.dart';
import '../widgets/metric_card.dart';
import '../widgets/occupancy_gauge_card.dart';
import '../widgets/occupancy_history_chart.dart';
import '../widgets/status_views.dart';
import 'librarian_config_screen.dart';
import 'librarian_login_view.dart';

/// Auth-gated Librarian Portal showing live API/DB health, occupancy metrics,
/// configuration summary/editing, trend chart, and recent history records.
class LibrarianDashboardScreen extends StatelessWidget {
  const LibrarianDashboardScreen({
    super.key,
    required this.controller,
  });

  final LibrarianController controller;

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text(
          'This will remove the saved librarian API key from secure storage on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.statusFull,
              minimumSize: const Size(0, 40),
            ),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.signOut();
    }
  }

  void _openConfigScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LibrarianConfigScreen(controller: controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller,
        controller.occupancyController,
      ]),
      builder: (context, _) {
        final authed = controller.isAuthenticated;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Librarian Portal',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text(
                  authed
                      ? (controller.occupancyController.snapshot?.libraryName ??
                          controller.config?.libraryName ??
                          'Authenticated')
                      : 'Authentication required',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            actions: authed
                ? [
                    IconButton(
                      tooltip: 'Refresh dashboard',
                      onPressed: controller.isLoadingDashboard
                          ? null
                          : () => controller.refreshDashboard(),
                      icon: controller.isLoadingDashboard
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: 'Sign out',
                      onPressed: () => _confirmSignOut(context),
                      icon: const Icon(Icons.logout_rounded),
                    ),
                  ]
                : null,
          ),
          body: controller.isCheckingAuth
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                )
              : !authed
                  ? LibrarianLoginView(controller: controller)
                  : _buildDashboard(context),
        );
      },
    );
  }

  Widget _buildDashboard(BuildContext context) {
    final occ = controller.occupancyController;
    final snapshot = occ.snapshot;
    final recentHistory = occ.history.take(10).toList();

    return RefreshIndicator(
      color: AppTheme.primary,
      onRefresh: () => controller.refreshDashboard(),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _buildHealthCard(context),
              const SizedBox(height: 14),
              if (occ.isStale) ...[
                StaleDataBanner(
                  message: occ.errorMessage!,
                  onRetry: () => controller.refreshDashboard(),
                ),
                const SizedBox(height: 14),
              ],
              if (snapshot != null) ...[
                OccupancyGaugeCard(snapshot: snapshot),
                const SizedBox(height: 14),
                _buildMetricGrid(snapshot),
                const SizedBox(height: 14),
              ] else if (occ.errorMessage != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Occupancy unavailable: ${occ.errorMessage}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppTheme.statusFull,
                          ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              _buildConfigCard(context),
              const SizedBox(height: 14),
              OccupancyHistoryChartCard(
                records: occ.history,
                selectedLimit: occ.historyLimit,
                onLimitChanged: (limit) => occ.setHistoryLimit(limit),
                errorMessage: occ.historyErrorMessage,
              ),
              const SizedBox(height: 14),
              _buildRecentHistoryCard(context, recentHistory),
              if (snapshot != null) ...[
                const SizedBox(height: 16),
                Text(
                  'Last updated: ${Formatters.dateTime(snapshot.updatedAt)}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF64748B),
                      ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHealthCard(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final health = controller.health;
    final healthy = health?.isHealthy ?? false;
    final color = healthy ? AppTheme.statusAvailable : AppTheme.statusFull;

    final subtitle = healthy
        ? 'Database: ${health!.dbName ?? 'connected'}'
            '${health.serverVersion != null ? ' • MySQL ${health.serverVersion}' : ''}'
        : (controller.healthError ?? 'Checking server status...');

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                healthy ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                color: color,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    healthy ? 'API & Database Connected' : 'Server Disconnected',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: textTheme.labelSmall?.copyWith(
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 13,
                    color: AppTheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Key Saved',
                    style: textTheme.labelSmall?.copyWith(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricGrid(OccupancySnapshot snapshot) {
    final occupiedColor = AppTheme.occupancyColor(
      snapshot.occupancyPercentage,
      overCapacity: snapshot.overCapacity,
    );

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Total Seats',
                value: '${snapshot.totalSeats}',
                icon: Icons.event_seat_outlined,
                accentColor: AppTheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                label: 'Available',
                value: '${snapshot.availableSeats}',
                icon: Icons.check_circle_outline_rounded,
                accentColor: snapshot.availableSeats == 0
                    ? AppTheme.statusFull
                    : AppTheme.statusAvailable,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: MetricCard(
                label: 'Occupied (est.)',
                value: '${snapshot.occupiedSeats}',
                icon: Icons.chair_rounded,
                accentColor: occupiedColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                label: 'In Frame',
                value: '${snapshot.peopleInFrame}',
                icon: Icons.groups_rounded,
                accentColor: AppTheme.secondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildConfigCard(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cfg = controller.config;

    final graceLabel = cfg == null
        ? '—'
        : (cfg.gracePeriodSeconds == cfg.gracePeriodSeconds.roundToDouble()
            ? '${cfg.gracePeriodSeconds.toInt()}s'
            : '${cfg.gracePeriodSeconds.toStringAsFixed(1)}s');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.tune_rounded, color: AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Active Configuration',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (cfg != null) ...[
              _ConfigRow(label: 'Library Name', value: cfg.libraryName),
              _ConfigRow(label: 'Total Capacity', value: '${cfg.totalSeats} seats'),
              _ConfigRow(label: 'Grace Period', value: graceLabel),
            ] else if (controller.configError != null) ...[
              Text(
                controller.configError!,
                style: textTheme.bodySmall?.copyWith(
                  color: AppTheme.statusFull,
                ),
              ),
            ] else ...[
              Text(
                'Loading configuration...',
                style: textTheme.bodySmall?.copyWith(
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => _openConfigScreen(context),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit Configuration'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentHistoryCard(
    BuildContext context,
    List<OccupancyHistoryItem> records,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Recent Occupancy History',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Text(
                'No historical occupancy records found yet.',
                style: textTheme.bodySmall?.copyWith(
                  color: const Color(0xFF64748B),
                ),
              ),
            )
          else
            for (var i = 0; i < records.length; i++) ...[
              if (i > 0)
                const Divider(height: 1, indent: 16, endIndent: 16),
              HistoryListTile(item: records[i]),
            ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _ConfigRow extends StatelessWidget {
  const _ConfigRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: const Color(0xFF64748B),
                  ),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF0F172A),
                ),
          ),
        ],
      ),
    );
  }
}
