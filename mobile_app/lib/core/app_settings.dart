/// Configurable runtime settings for connecting to the Flask REST API.
///
/// Defaults to the Android Emulator loopback address (`http://10.0.2.2:5000`).
/// Physical Android devices on the same Wi-Fi network should be configured to
/// use `http://<YOUR_LAPTOP_LAN_IP>:5000` via the Settings screen or via
/// `--dart-define=API_BASE_URL=http://192.168.1.50:5000`.
class AppSettings {
  AppSettings._();

  static const String defaultEmulatorBaseUrl = 'http://10.0.2.2:5000';
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: defaultEmulatorBaseUrl,
  );

  static const int defaultRefreshSeconds = 5;
  static const List<int> refreshOptionsSeconds = [0, 3, 5, 10, 15];
  static const Duration requestTimeout = Duration(seconds: 8);

  /// Normalize and validate a user-entered backend URL.
  ///
  /// Throws [FormatException] if the value is empty, lacks an http/https scheme,
  /// or does not contain a valid host.
  static String normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Server URL cannot be empty.');
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const FormatException(
        'Enter a valid URL starting with http:// or https:// (e.g. http://192.168.1.50:5000).',
      );
    }

    final normalizedPath = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;

    return uri
        .replace(path: normalizedPath, query: null, fragment: null)
        .toString();
  }
}
