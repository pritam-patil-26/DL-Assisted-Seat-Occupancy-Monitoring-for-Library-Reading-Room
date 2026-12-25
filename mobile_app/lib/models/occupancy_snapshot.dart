/// Parsed result from `GET /api/occupancy/current`.
class OccupancySnapshot {
  const OccupancySnapshot({
    required this.libraryId,
    required this.libraryName,
    required this.totalSeats,
    required this.gracePeriodSeconds,
    required this.peopleInFrame,
    required this.occupiedSeats,
    required this.availableSeats,
    required this.occupancyPercentage,
    required this.overCapacity,
    this.updatedAt,
  });

  final int libraryId;
  final String libraryName;
  final int totalSeats;
  final double gracePeriodSeconds;
  final int peopleInFrame;
  final int occupiedSeats;
  final int availableSeats;
  final double occupancyPercentage;
  final bool overCapacity;
  final DateTime? updatedAt;

  factory OccupancySnapshot.fromJson(Map<String, dynamic> json) {
    return OccupancySnapshot(
      libraryId: _asInt(json['library_id']),
      libraryName: json['library_name'] as String? ?? 'Library Reading Room',
      totalSeats: _asInt(json['total_seats']),
      gracePeriodSeconds: _asDouble(json['grace_period_seconds']),
      peopleInFrame: _asInt(json['people_in_frame']),
      occupiedSeats: _asInt(json['occupied_seats']),
      availableSeats: _asInt(json['available_seats']),
      occupancyPercentage: _asDouble(json['occupancy_percentage']),
      overCapacity: json['over_capacity'] == true,
      updatedAt: _asDateTime(json['updated_at']),
    );
  }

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

  static DateTime? _asDateTime(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}
