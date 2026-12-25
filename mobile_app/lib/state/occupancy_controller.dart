import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_settings.dart';
import '../models/health_status.dart';
import '../models/occupancy_history_item.dart';
import '../models/occupancy_snapshot.dart';
import '../services/api_exception.dart';
import '../services/library_api_service.dart';
import '../services/settings_storage.dart';

/// Holds live occupancy state, history data, polling timer, and error state
/// for the Student Dashboard.
///
/// Guarantees that concurrent API requests never overlap and preserves the last
/// known snapshot if a transient refresh fails.
class OccupancyController extends ChangeNotifier {
  OccupancyController({
    required this.apiService,
    required this.storage,
    int initialRefreshSeconds = AppSettings.defaultRefreshSeconds,
    int initialHistoryLimit = 50,
  })  : _refreshSeconds = initialRefreshSeconds,
        _historyLimit = initialHistoryLimit;

  final LibraryApiService apiService;
  final SettingsStorage storage;

  OccupancySnapshot? _snapshot;
  List<OccupancyHistoryItem> _history = const [];
  String? _errorMessage;
  String? _historyErrorMessage;
  DateTime? _lastSyncedAt;

  bool _isInitialLoading = true;
  bool _isRefreshing = false;
  bool _isDisposed = false;
  bool _isPaused = false;
  int _refreshSeconds;
  int _historyLimit;
  String? _activeLibraryName;
  Timer? _pollTimer;

  OccupancySnapshot? get snapshot => _snapshot;
  List<OccupancyHistoryItem> get history => _history;
  String? get errorMessage => _errorMessage;
  String? get historyErrorMessage => _historyErrorMessage;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get isInitialLoading => _isInitialLoading;
  bool get isRefreshing => _isRefreshing;
  bool get hasData => _snapshot != null;
  bool get isStale => _snapshot != null && _errorMessage != null;
  int get refreshSeconds => _refreshSeconds;
  int get historyLimit => _historyLimit;
  String? get activeLibraryName => _activeLibraryName;
  String get baseUrl => apiService.baseUrl;

  /// Load persisted settings and perform the first fetch.
  Future<void> initialize() async {
    try {
      final savedUrl = await storage.loadBaseUrl();
      final savedRefresh = await storage.loadRefreshSeconds();
      final savedLimit = await storage.loadHistoryLimit();
      final savedLibraryName = await storage.loadActiveLibraryName();
      apiService.updateBaseUrl(savedUrl);
      _refreshSeconds = savedRefresh;
      _historyLimit = savedLimit;
      _activeLibraryName = savedLibraryName;
    } catch (_) {
      // Fall back to defaults if local preferences cannot be read.
    }

    await refresh(isInitial: true);
    _schedulePolling();
  }

  /// Fetch current occupancy and recent history without allowing overlapping calls.
  Future<void> refresh({bool isInitial = false}) async {
    if (_isRefreshing || _isDisposed) return;

    _isRefreshing = true;
    if (isInitial) {
      _isInitialLoading = true;
    }
    _safeNotify();

    try {
      final latest = await apiService.getCurrentOccupancy(
        libraryName: _activeLibraryName,
      );
      _snapshot = latest;
      _errorMessage = null;
      _lastSyncedAt = DateTime.now();

      try {
        final historyResp = await apiService.getOccupancyHistory(
          limit: _historyLimit,
          libraryName: _activeLibraryName,
        );
        _history = historyResp.records;
        _historyErrorMessage = null;
      } on ApiException catch (exc) {
        _historyErrorMessage = exc.message;
      }
    } on ApiException catch (exc) {
      _errorMessage = exc.message;
    } catch (exc) {
      _errorMessage = 'Unexpected error: $exc';
    } finally {
      _isRefreshing = false;
      _isInitialLoading = false;
      _safeNotify();
    }
  }

  /// Persist and apply the active library name so all occupancy, history, and
  /// config requests remain consistent after renames and app restarts.
  Future<void> setActiveLibraryName(String? libraryName) async {
    final trimmed = libraryName?.trim();
    _activeLibraryName = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    try {
      await storage.saveActiveLibraryName(_activeLibraryName);
    } catch (_) {
      // Preference persistence is best effort.
    }
    _safeNotify();
  }

  /// Change how many historical records are fetched for the trend chart.
  Future<void> setHistoryLimit(int limit) async {
    if (limit == _historyLimit) return;
    _historyLimit = limit;
    _safeNotify();
    try {
      await storage.saveHistoryLimit(limit);
    } catch (_) {
      // Preference persistence is best effort.
    }
    await refresh();
  }

  /// Update backend base URL and auto-refresh interval from the Settings modal.
  Future<void> applySettings({
    required String baseUrl,
    required int refreshSeconds,
  }) async {
    final normalized = AppSettings.normalizeBaseUrl(baseUrl);
    apiService.updateBaseUrl(normalized);
    _refreshSeconds = refreshSeconds;
    _errorMessage = null;
    _historyErrorMessage = null;
    _safeNotify();

    await storage.saveBaseUrl(normalized);
    await storage.saveRefreshSeconds(refreshSeconds);

    _schedulePolling();
    await refresh(isInitial: _snapshot == null);
  }

  /// Probe `GET /api/health` on an arbitrary candidate URL without mutating state.
  Future<HealthStatus> testConnection(String candidateUrl) async {
    final normalized = AppSettings.normalizeBaseUrl(candidateUrl);
    if (normalized == apiService.baseUrl) {
      return apiService.getHealth();
    }
    final tempService = LibraryApiService(baseUrl: normalized);
    try {
      return await tempService.getHealth();
    } finally {
      tempService.dispose();
    }
  }

  /// Pause polling while the app is backgrounded.
  void setAppPaused(bool paused) {
    if (_isPaused == paused) return;
    _isPaused = paused;
    if (paused) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else {
      _schedulePolling();
      refresh();
    }
  }

  void _schedulePolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_isDisposed || _isPaused || _refreshSeconds <= 0) return;

    _pollTimer = Timer.periodic(
      Duration(seconds: _refreshSeconds),
      (_) => refresh(),
    );
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    super.dispose();
  }
}
