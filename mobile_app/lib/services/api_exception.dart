/// Typed error categories returned by [LibraryApiService].
enum ApiErrorKind {
  network,
  timeout,
  notFound,
  badRequest,
  unauthorized,
  conflict,
  serverUnavailable,
  invalidResponse,
}

class ApiException implements Exception {
  const ApiException(
    this.message, {
    required this.kind,
    this.statusCode,
  });

  final String message;
  final ApiErrorKind kind;
  final int? statusCode;

  @override
  String toString() => message;
}
