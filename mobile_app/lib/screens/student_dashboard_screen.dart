import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_settings.dart';
import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/occupancy_snapshot.dart';
import '../services/api_exception.dart';
import '../state/occupancy_controller.dart';
import '../widgets/metric_card.dart';
import '../widgets/occupancy_gauge_card.dart';
import '../widgets/occupancy_history_chart.dart';
import '../widgets/status_views.dart';

/// Material 3 Student Dashboard displaying live seat occupancy from Flask.
class StudentDashboardScreen extends StatefulWidget {
  const StudentDashboardScreen({
    super.key,
    required this.controller,
  });

  final OccupancyController controller;

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  late final AppLifecycleListener _lifecycleListener;
  Timer? _clockTicker;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onPause: () => widget.controller.setAppPaused(true),
      onHide: () => widget.controller.setAppPaused(true),
      onResume: () => widget.controller.setAppPaused(false),
    );
    // Updates the "Updated Xs ago" subtitle without hitting the API.
    _clockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.controller.hasData) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clockTicker?.cancel();
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _openSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) => _ConnectionSettingsSheet(
        controller: widget.controller,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final snapshot = ctrl.snapshot;
        final title = snapshot?.libraryName ?? 'Library Occupancy';
        final dotColor = ctrl.isStale
            ? AppTheme.statusFilling
            : ctrl.hasData
                ? AppTheme.statusAvailable
                : const Color(0xFF94A3B8);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ctrl.hasData
                          ? (ctrl.isStale
                              ? 'Offline · last synced ${Formatters.relativeTime(ctrl.lastSyncedAt)}'
                              : 'Updated ${Formatters.relativeTime(ctrl.lastSyncedAt)}')
                          : 'Waiting for server',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh',
                onPressed: ctrl.isRefreshing ? null : () => ctrl.refresh(),
                icon: ctrl.isRefreshing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: 'Connection settings',
                onPressed: _openSettingsSheet,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          body: _buildBody(ctrl),
        );
      },
    );
  }

  Widget _buildBody(OccupancyController ctrl) {
    if (ctrl.isInitialLoading && !ctrl.hasData) {
      return DashboardLoadingView(baseUrl: ctrl.baseUrl);
    }

    if (!ctrl.hasData) {
      return DashboardErrorView(
        message: ctrl.errorMessage ?? 'Unable to connect to the server.',
        baseUrl: ctrl.baseUrl,
        onRetry: () => ctrl.refresh(isInitial: true),
        onOpenSettings: _openSettingsSheet,
      );
    }

    final snapshot = ctrl.snapshot!;
    final autoLabel =
        ctrl.refreshSeconds <= 0 ? 'Manual' : 'Auto ${ctrl.refreshSeconds}s';

    return RefreshIndicator(
      color: AppTheme.primary,
      onRefresh: () => ctrl.refresh(),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              if (ctrl.isStale) ...[
                StaleDataBanner(
                  message: ctrl.errorMessage!,
                  onRetry: () => ctrl.refresh(),
                ),
                const SizedBox(height: 14),
              ],
              OccupancyGaugeCard(snapshot: snapshot),
              const SizedBox(height: 14),
              _buildMetricGrid(snapshot),
              const SizedBox(height: 14),
              OccupancyHistoryChartCard(
                records: ctrl.history,
                selectedLimit: ctrl.historyLimit,
                onLimitChanged: (limit) => ctrl.setHistoryLimit(limit),
                errorMessage: ctrl.historyErrorMessage,
              ),
              const SizedBox(height: 16),
              Text(
                'Last server update: ${Formatters.dateTime(snapshot.updatedAt)}  •  $autoLabel',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: const Color(0xFF64748B),
                    ),
              ),
            ],
          ),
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
                subtitle: 'Reading room capacity',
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
                subtitle: 'Estimated empty seats',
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
                subtitle: 'Includes grace period',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                label: 'In Frame',
                value: '${snapshot.peopleInFrame}',
                icon: Icons.groups_rounded,
                accentColor: AppTheme.secondary,
                subtitle: 'Detected right now',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lightweight modal bottom sheet to configure server URL, test `/api/health`,
/// and adjust the auto-refresh interval.
class _ConnectionSettingsSheet extends StatefulWidget {
  const _ConnectionSettingsSheet({required this.controller});

  final OccupancyController controller;

  @override
  State<_ConnectionSettingsSheet> createState() =>
      _ConnectionSettingsSheetState();
}

class _ConnectionSettingsSheetState extends State<_ConnectionSettingsSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  late int _selectedRefresh;

  bool _isTesting = false;
  bool _isSaving = false;
  String? _testMessage;
  bool _testSucceeded = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.controller.baseUrl);
    _selectedRefresh = widget.controller.refreshSeconds;
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _isTesting = true;
      _testMessage = null;
    });
    try {
      final health = await widget.controller.testConnection(_urlController.text);
      if (!mounted) return;
      setState(() {
        _testSucceeded = health.isHealthy;
        _testMessage = health.isHealthy
            ? 'Connected (DB: ${health.dbName ?? 'ok'}, MySQL ${health.serverVersion ?? ''})'
            : 'API responded, but database is ${health.database}.';
      });
    } on ApiException catch (exc) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = exc.message;
      });
    } on FormatException catch (exc) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = exc.message;
      });
    } finally {
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  Future<void> _saveSettings() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    try {
      await widget.controller.applySettings(
        baseUrl: _urlController.text,
        refreshSeconds: _selectedRefresh,
      );
      if (mounted) Navigator.of(context).pop();
    } on FormatException catch (exc) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testMessage = exc.message;
      });
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Connection & Refresh Settings',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Flask API Base URL',
                  hintText: 'http://10.0.2.2:5000',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
                validator: (value) {
                  try {
                    AppSettings.normalizeBaseUrl(value ?? '');
                    return null;
                  } on FormatException catch (exc) {
                    return exc.message;
                  }
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.phone_android_rounded, size: 16),
                    label: const Text('Emulator (10.0.2.2)'),
                    onPressed: () {
                      _urlController.text = AppSettings.defaultEmulatorBaseUrl;
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Auto-refresh Interval',
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AppSettings.refreshOptionsSeconds.map((sec) {
                  return ChoiceChip(
                    label: Text(sec == 0 ? 'Off' : '${sec}s'),
                    selected: _selectedRefresh == sec,
                    onSelected: (selected) {
                      if (selected) setState(() => _selectedRefresh = sec);
                    },
                  );
                }).toList(),
              ),
              if (_testMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _testSucceeded
                        ? AppTheme.statusAvailable.withValues(alpha: 0.1)
                        : AppTheme.statusFull.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _testSucceeded
                            ? Icons.check_circle_rounded
                            : Icons.error_outline_rounded,
                        size: 18,
                        color: _testSucceeded
                            ? AppTheme.statusAvailable
                            : AppTheme.statusFull,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _testMessage!,
                          style: textTheme.bodySmall?.copyWith(
                            color: _testSucceeded
                                ? AppTheme.statusAvailable
                                : AppTheme.statusFull,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isTesting || _isSaving ? null : _testConnection,
                      child: _isTesting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Test Connection'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _isSaving || _isTesting ? null : _saveSettings,
                      child: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save & Refresh'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
