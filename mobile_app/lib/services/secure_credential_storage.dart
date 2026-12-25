import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted on-device storage for the librarian's `X-API-Key`.
///
/// Credentials are stored exclusively via `flutter_secure_storage`
/// (Android Keystore) and are never logged, printed, or written to
/// `SharedPreferences`.
class SecureCredentialStorage {
  SecureCredentialStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const String _keyApiKey = 'librarian_api_key';

  final FlutterSecureStorage _storage;

  Future<String?> readApiKey() async {
    final value = await _storage.read(key: _keyApiKey);
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> saveApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('API key cannot be empty.');
    }
    await _storage.write(key: _keyApiKey, value: trimmed);
  }

  Future<void> deleteApiKey() async {
    await _storage.delete(key: _keyApiKey);
  }
}
