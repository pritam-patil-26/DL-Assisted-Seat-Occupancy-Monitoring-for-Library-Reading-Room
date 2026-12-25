import 'package:flutter/foundation.dart';

import '../models/health_status.dart';
import '../models/library_config.dart';
import '../services/api_exception.dart';
import '../services/library_api_service.dart';
import '../services/secure_credential_storage.dart';
import 'occupancy_controller.dart';

/// Manages librarian authentication (`X-API-Key` stored exclusively in
/// `flutter_secure_storage`), API/DB health status, and library configuration
/// updates through the existing Flask REST API.
class LibrarianController extends ChangeNotifier {
  LibrarianController({
    required this.occupancyController,
    required this.credentialStorage,
  });

  final OccupancyController occupancyController;
  final SecureCredentialStorage credentialStorage;

  LibraryApiService get _api => occupancyController.apiService;
  String? get _activeLibraryName => occupancyController.activeLibraryName;

  bool _isCheckingAuth = true;
  bool _isAuthenticating = false;
  bool _isLoadingDashboard = false;
  bool _isSavingConfig = false;
  bool _isDisposed = false;

  String? _apiKey;
  LibraryConfig? _config;
  HealthStatus? _health;
  String? _authError;
  String? _healthError;
  String? _configError;
  bool _keyRejected = false;

  bool get isCheckingAuth => _isCheckingAuth;
  bool get isAuthenticating => _isAuthenticating;
  bool get isAuthenticated => _apiKey != null && _apiKey!.isNotEmpty;
  bool get isLoadingDashboard => _isLoadingDashboard;
  bool get isSavingConfig => _isSavingConfig;
  bool get keyRejected => _keyRejected;

  LibraryConfig? get config => _config;
  HealthStatus? get health => _health;
  String? get authError => _authError;
  String? get healthError => _healthError;
  String? get configError => _configError;

  /// Restore any saved `X-API-Key` from secure storage on startup.
  /// Does not expose the key to logs or UI.
  Future<void> initialize() async {
    try {
      _apiKey = await credentialStorage.readApiKey();
    } catch (_) {
      _apiKey = null;
    } finally {
      _isCheckingAuth = false;
      _safeNotify();
    }

    if (isAuthenticated) {
      await refreshDashboard();
    }
  }

  /// Verify a candidate `X-API-Key` by calling `GET /api/library/config` and
  /// submitting an unchanged-value `PUT /api/library/config`.
  ///
  /// The key is persisted in `flutter_secure_storage` **only** when Flask
  /// responds with HTTP 200 OK. Nothing is stored on 401, 503, or any error.
  Future<bool> signIn(String rawApiKey) async {
    final candidate = rawApiKey.trim();
    if (candidate.isEmpty) {
      _authError = 'Please enter the librarian API key.';
      _safeNotify();
      return false;
    }

    _isAuthenticating = true;
    _authError = null;
    _keyRejected = false;
    _safeNotify();

    try {
      final currentConfig = await _api.getLibraryConfig(
        libraryName: _activeLibraryName,
      );
      final verifiedConfig = await _api.updateLibraryConfig(
        apiKey: candidate,
        libraryName: currentConfig.libraryName,
        newLibraryName: currentConfig.libraryName,
        totalSeats: currentConfig.totalSeats,
        gracePeriodSeconds: currentConfig.gracePeriodSeconds,
      );

      await credentialStorage.saveApiKey(candidate);
      _apiKey = candidate;
      _config = verifiedConfig;
      _configError = null;
      _authError = null;
      _keyRejected = false;
      _safeNotify();

      await refreshDashboard();
      return true;
    } on ApiException catch (exc) {
      // Never store the key when verification fails.
      _authError = exc.kind == ApiErrorKind.unauthorized
          ? 'Invalid API key. Please check the key configured on the server.'
          : exc.message;
      _safeNotify();
      return false;
    } catch (_) {
      _authError = 'Unable to verify API key right now. Please try again.';
      _safeNotify();
      return false;
    } finally {
      _isAuthenticating = false;
      _safeNotify();
    }
  }

  /// Clear stored credentials from `flutter_secure_storage` and exit session.
  Future<void> signOut() async {
    try {
      await credentialStorage.deleteApiKey();
    } catch (_) {
      // Always clear in-memory state even if secure storage reports an error.
    }
    _apiKey = null;
    _config = null;
    _authError = null;
    _configError = null;
    _keyRejected = false;
    _safeNotify();
  }

  /// Refresh API health, library config, and shared live occupancy/history data.
  Future<void> refreshDashboard() async {
    if (_isLoadingDashboard || _isDisposed) return;
    _isLoadingDashboard = true;
    _safeNotify();

    try {
      await Future.wait([
        occupancyController.refresh(),
        _loadHealth(),
        _loadConfig(),
      ]);
    } finally {
      _isLoadingDashboard = false;
      _safeNotify();
    }
  }

  Future<LibraryConfig?> fetchLatestConfig() async {
    await _loadConfig();
    return _config;
  }

  Future<void> _loadHealth() async {
    try {
      _health = await _api.getHealth();
      _healthError = null;
    } on ApiException catch (exc) {
      _health = null;
      _healthError = exc.message;
    } catch (_) {
      _health = null;
      _healthError = 'Unable to check server health.';
    }
  }

  Future<void> _loadConfig() async {
    try {
      _config = await _api.getLibraryConfig(
        libraryName: _activeLibraryName,
      );
      _configError = null;
    } on ApiException catch (exc) {
      _configError = exc.message;
    } catch (_) {
      _configError = 'Unable to load library configuration.';
    }
  }

  /// Save configuration updates via `PUT /api/library/config`.
  ///
  /// When the library is renamed, persists the new active `library_name` in
  /// `OccupancyController` / `SettingsStorage` before refreshing so every
  /// occupancy, history, and config request immediately uses the new name.
  ///
  /// Returns `null` on success, or a user-facing error message on failure.
  Future<String?> saveConfig({
    required String newLibraryName,
    required int totalSeats,
    required double gracePeriodSeconds,
  }) async {
    final key = _apiKey;
    if (key == null || key.isEmpty) {
      _keyRejected = true;
      _safeNotify();
      return 'Not signed in. Please enter the librarian API key again.';
    }

    _isSavingConfig = true;
    _configError = null;
    _safeNotify();

    try {
      final previousName = _config?.libraryName ?? _activeLibraryName;
      final updated = await _api.updateLibraryConfig(
        apiKey: key,
        libraryName: previousName,
        newLibraryName: newLibraryName.trim(),
        totalSeats: totalSeats,
        gracePeriodSeconds: gracePeriodSeconds,
      );

      _config = updated;
      _keyRejected = false;

      if (updated.libraryName != previousName ||
          (_activeLibraryName != null &&
              updated.libraryName != _activeLibraryName)) {
        await occupancyController.setActiveLibraryName(updated.libraryName);
      }

      await occupancyController.refresh();
      return null;
    } on ApiException catch (exc) {
      if (exc.kind == ApiErrorKind.unauthorized) {
        _keyRejected = true;
        _configError =
            'Stored API key was rejected by the server. Please sign out and sign in again.';
      } else {
        _configError = exc.message;
      }
      return _configError;
    } catch (_) {
      _configError = 'Unexpected error while saving configuration.';
      return _configError;
    } finally {
      _isSavingConfig = false;
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
