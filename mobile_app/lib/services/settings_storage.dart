import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_settings.dart';

/// Persists non-sensitive connection and polling preferences locally.
class SettingsStorage {
  SettingsStorage({SharedPreferences? prefs}) : _prefsOverride = prefs;

  static const String _keyBaseUrl = 'api_base_url';
  static const String _keyRefreshSeconds = 'refresh_interval_seconds';
  static const String _keyHistoryLimit = 'history_limit';
  static const String _keyActiveLibraryName = 'active_library_name';

  final SharedPreferences? _prefsOverride;

  Future<SharedPreferences> _getPrefs() async =>
      _prefsOverride ?? await SharedPreferences.getInstance();

  Future<String> loadBaseUrl() async {
    final prefs = await _getPrefs();
    final saved = prefs.getString(_keyBaseUrl);
    if (saved == null || saved.trim().isEmpty) {
      return AppSettings.defaultBaseUrl;
    }
    try {
      return AppSettings.normalizeBaseUrl(saved);
    } on FormatException {
      return AppSettings.defaultBaseUrl;
    }
  }

  Future<void> saveBaseUrl(String baseUrl) async {
    final normalized = AppSettings.normalizeBaseUrl(baseUrl);
    final prefs = await _getPrefs();
    await prefs.setString(_keyBaseUrl, normalized);
  }

  Future<int> loadRefreshSeconds() async {
    final prefs = await _getPrefs();
    final saved = prefs.getInt(_keyRefreshSeconds);
    if (saved != null && AppSettings.refreshOptionsSeconds.contains(saved)) {
      return saved;
    }
    return AppSettings.defaultRefreshSeconds;
  }

  Future<void> saveRefreshSeconds(int seconds) async {
    final prefs = await _getPrefs();
    await prefs.setInt(_keyRefreshSeconds, seconds);
  }

  Future<int> loadHistoryLimit() async {
    final prefs = await _getPrefs();
    final saved = prefs.getInt(_keyHistoryLimit);
    if (saved != null && const [20, 50, 100].contains(saved)) {
      return saved;
    }
    return 50;
  }

  Future<void> saveHistoryLimit(int limit) async {
    final prefs = await _getPrefs();
    await prefs.setInt(_keyHistoryLimit, limit);
  }

  Future<String?> loadActiveLibraryName() async {
    final prefs = await _getPrefs();
    final saved = prefs.getString(_keyActiveLibraryName);
    if (saved == null) return null;
    final trimmed = saved.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> saveActiveLibraryName(String? libraryName) async {
    final prefs = await _getPrefs();
    final trimmed = libraryName?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await prefs.remove(_keyActiveLibraryName);
    } else {
      await prefs.setString(_keyActiveLibraryName, trimmed);
    }
  }
}
