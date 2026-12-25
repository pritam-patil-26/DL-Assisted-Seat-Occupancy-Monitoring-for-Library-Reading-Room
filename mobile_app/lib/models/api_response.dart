/// Generic wrapper matching the Flask backend JSON response envelope:
/// `{ "success": bool, "message": String, "data": T? }`.
class ApiResponse<T> {
  const ApiResponse({
    required this.success,
    required this.message,
    this.data,
  });

  final bool success;
  final String message;
  final T? data;

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(Object? raw) parseData,
  ) {
    final success = json['success'];
    final message = json['message'];
    if (success is! bool) {
      throw const FormatException('Missing or invalid "success" field in API response.');
    }
    return ApiResponse<T>(
      success: success,
      message: message is String ? message : '',
      data: json['data'] == null ? null : parseData(json['data']),
    );
  }
}
