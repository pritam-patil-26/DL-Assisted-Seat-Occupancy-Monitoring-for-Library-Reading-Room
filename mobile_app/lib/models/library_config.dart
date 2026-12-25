/// Parsed model for `GET /api/library/config` and `PUT /api/library/config`.
class LibraryConfig {
  const LibraryConfig({
    required this.id,
    required this.libraryName,
    required this.totalSeats,
    required this.gracePeriodSeconds,
    this.updatedAt,
  });

  final int id;
  final String libraryName;
  final int totalSeats;
  final double gracePeriodSeconds;
  final DateTime? updatedAt;

  factory LibraryConfig.fromJson(Map<String, dynamic> json) {
    return LibraryConfig(
      id: _asInt(json['id']),
      libraryName: json['library_name'] as String? ?? 'Main Reading Room',
      totalSeats: _asInt(json['total_seats']),
      gracePeriodSeconds: _asDouble(json['grace_period_seconds']),
      updatedAt: json['updated_at'] is String &&
              (json['updated_at'] as String).isNotEmpty
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
    );
  }

  /// Build an unchanged-values payload used to verify an `X-API-Key` against
  /// the existing `PUT /api/library/config` endpoint without modifying data.
  Map<String, dynamic> toUpdatePayload() => {
        'library_name': libraryName,
        'total_seats': totalSeats,
        'grace_period_seconds': gracePeriodSeconds,
      };

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }
}
