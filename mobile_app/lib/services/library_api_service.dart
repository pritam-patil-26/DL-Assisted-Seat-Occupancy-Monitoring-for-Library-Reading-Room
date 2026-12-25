import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/app_settings.dart';
import '../models/api_response.dart';
import '../models/health_status.dart';
import '../models/library_config.dart';
import '../models/occupancy_history_item.dart';
import '../models/occupancy_snapshot.dart';
import 'api_exception.dart';

/// HTTP client for the existing Flask REST API.
///
/// Only connects to Flask (never directly to MySQL).
class LibraryApiService {
  LibraryApiService({
    required String baseUrl,
    http.Client? client,
    this.timeout = AppSettings.requestTimeout,
  })  : _baseUrl = AppSettings.normalizeBaseUrl(baseUrl),
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  String _baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  String get baseUrl => _baseUrl;

  void updateBaseUrl(String newBaseUrl) {
    _baseUrl = AppSettings.normalizeBaseUrl(newBaseUrl);
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final base = Uri.parse(_baseUrl);
    final combinedPath = '${base.path}$path';
    return base.replace(
      path: combinedPath,
      queryParameters: (queryParameters == null || queryParameters.isEmpty)
          ? null
          : queryParameters,
    );
  }

  Future<HealthStatus> getHealth() async {
    final data = await _getJson<HealthStatus>(
      '/api/health',
      (raw) => HealthStatus.fromJson(_requireMap(raw, 'health')),
    );
    return data;
  }

  Future<OccupancySnapshot> getCurrentOccupancy({String? libraryName}) async {
    final query = (libraryName != null && libraryName.trim().isNotEmpty)
        ? {'library_name': libraryName.trim()}
        : null;
    return _getJson<OccupancySnapshot>(
      '/api/occupancy/current',
      (raw) => OccupancySnapshot.fromJson(_requireMap(raw, 'occupancy')),
      queryParameters: query,
    );
  }

  Future<OccupancyHistoryResponse> getOccupancyHistory({
    int limit = 50,
    String? libraryName,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (libraryName != null && libraryName.trim().isNotEmpty) {
      query['library_name'] = libraryName.trim();
    }
    return _getJson<OccupancyHistoryResponse>(
      '/api/occupancy/history',
      (raw) => OccupancyHistoryResponse.fromJson(_requireMap(raw, 'history')),
      queryParameters: query,
    );
  }

  Future<LibraryConfig> getLibraryConfig({String? libraryName}) async {
    final query = (libraryName != null && libraryName.trim().isNotEmpty)
        ? {'library_name': libraryName.trim()}
        : null;
    return _getJson<LibraryConfig>(
      '/api/library/config',
      (raw) => LibraryConfig.fromJson(_requireMap(raw, 'library_config')),
      queryParameters: query,
    );
  }

  /// Update one or more configuration fields via `PUT /api/library/config`.
  ///
  /// The caller supplies `apiKey` for the `X-API-Key` header; this method
  /// never logs or stores the key.
  Future<LibraryConfig> updateLibraryConfig({
    required String apiKey,
    String? libraryName,
    String? newLibraryName,
    int? totalSeats,
    double? gracePeriodSeconds,
  }) async {
    final body = <String, dynamic>{};
    if (newLibraryName != null) {
      body['library_name'] = newLibraryName.trim();
    }
    if (totalSeats != null) {
      body['total_seats'] = totalSeats;
    }
    if (gracePeriodSeconds != null) {
      body['grace_period_seconds'] = gracePeriodSeconds;
    }
    final query = (libraryName != null && libraryName.trim().isNotEmpty)
        ? {'library_name': libraryName.trim()}
        : null;

    final uri = _buildUri('/api/library/config', query);
    return _sendJson<LibraryConfig>(
      () => _client.put(
        uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-API-Key': apiKey.trim(),
        },
        body: jsonEncode(body),
      ),
      (raw) => LibraryConfig.fromJson(_requireMap(raw, 'library_config')),
    );
  }

  Future<T> _getJson<T>(
    String path,
    T Function(Object? raw) parseData, {
    Map<String, String>? queryParameters,
  }) {
    final uri = _buildUri(path, queryParameters);
    return _sendJson<T>(
      () => _client.get(uri, headers: const {'Accept': 'application/json'}),
      parseData,
    );
  }

  Future<T> _sendJson<T>(
    Future<http.Response> Function() requestFn,
    T Function(Object? raw) parseData,
  ) async {
    http.Response response;
    try {
      response = await requestFn().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        'Request timed out. Verify Flask is running and reachable on this network.',
        kind: ApiErrorKind.timeout,
      );
    } on SocketException {
      throw ApiException(
        'Cannot reach server at $_baseUrl. Check that Flask is running and the URL is correct.',
        kind: ApiErrorKind.network,
      );
    } on http.ClientException catch (exc) {
      throw ApiException(
        'Network error: ${exc.message}',
        kind: ApiErrorKind.network,
      );
    }

    Map<String, dynamic> decoded;
    try {
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) {
        throw const FormatException('Response JSON must be an object.');
      }
      decoded = body;
    } on FormatException {
      throw ApiException(
        'Received an invalid response from the server (HTTP ${response.statusCode}).',
        kind: ApiErrorKind.invalidResponse,
        statusCode: response.statusCode,
      );
    }

    ApiResponse<T> envelope;
    try {
      envelope = ApiResponse<T>.fromJson(decoded, parseData);
    } on FormatException catch (exc) {
      throw ApiException(
        'Unexpected data format from server: ${exc.message}',
        kind: ApiErrorKind.invalidResponse,
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300 && envelope.success) {
      final data = envelope.data;
      if (data == null) {
        throw ApiException(
          'Server returned an empty payload.',
          kind: ApiErrorKind.invalidResponse,
          statusCode: response.statusCode,
        );
      }
      return data;
    }

    final fallbackMessage = envelope.message.isNotEmpty
        ? envelope.message
        : 'Server error (HTTP ${response.statusCode}).';
    throw ApiException(
      fallbackMessage,
      kind: _kindForStatus(response.statusCode),
      statusCode: response.statusCode,
    );
  }

  static Map<String, dynamic> _requireMap(Object? raw, String label) {
    if (raw is Map<String, dynamic>) return raw;
    throw FormatException('Expected object for $label payload.');
  }

  static ApiErrorKind _kindForStatus(int code) {
    switch (code) {
      case 400:
        return ApiErrorKind.badRequest;
      case 401:
        return ApiErrorKind.unauthorized;
      case 404:
        return ApiErrorKind.notFound;
      case 409:
        return ApiErrorKind.conflict;
      case 500:
      case 502:
      case 503:
      case 504:
        return ApiErrorKind.serverUnavailable;
      default:
        return ApiErrorKind.invalidResponse;
    }
  }
}
