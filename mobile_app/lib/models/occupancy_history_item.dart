/// Single historical record returned by `GET /api/occupancy/history`.
class OccupancyHistoryItem {
  const OccupancyHistoryItem({
    required this.id,
    required this.libraryName,
    required this.totalSeats,
    required this.peopleInFrame,
    required this.occupiedSeats,
    required this.availableSeats,
    required this.occupancyPercentage,
    required this.overCapacity,
    required this.recordedAt,
  });

  final int id;
  final String libraryName;
  final int totalSeats;
  final int peopleInFrame;
  final int occupiedSeats;
  final int availableSeats;
  final double occupancyPercentage;
  final bool overCapacity;
  final DateTime? recordedAt;

  factory OccupancyHistoryItem.fromJson(Map<String, dynamic> json) {
    return OccupancyHistoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      libraryName: json['library_name'] as String? ?? 'Library Reading Room',
      totalSeats: (json['total_seats'] as num?)?.toInt() ?? 0,
      peopleInFrame: (json['people_in_frame'] as num?)?.toInt() ?? 0,
      occupiedSeats: (json['occupied_seats'] as num?)?.toInt() ?? 0,
      availableSeats: (json['available_seats'] as num?)?.toInt() ?? 0,
      occupancyPercentage: (json['occupancy_percentage'] as num?)?.toDouble() ?? 0.0,
      overCapacity: json['over_capacity'] == true,
      recordedAt: json['recorded_at'] is String
          ? DateTime.tryParse(json['recorded_at'] as String)
          : null,
    );
  }
}

/// Envelope payload returned inside `data` of `GET /api/occupancy/history`.
class OccupancyHistoryResponse {
  const OccupancyHistoryResponse({
    required this.libraryName,
    required this.count,
    required this.limit,
    required this.records,
  });

  final String libraryName;
  final int count;
  final int limit;
  final List<OccupancyHistoryItem> records;

  factory OccupancyHistoryResponse.fromJson(Map<String, dynamic> json) {
    final rawRecords = json['records'];
    final items = <OccupancyHistoryItem>[];
    if (rawRecords is List) {
      for (final entry in rawRecords) {
        if (entry is Map<String, dynamic>) {
          items.add(OccupancyHistoryItem.fromJson(entry));
        }
      }
    }
    return OccupancyHistoryResponse(
      libraryName: json['library_name'] as String? ?? 'Library Reading Room',
      count: (json['count'] as num?)?.toInt() ?? items.length,
      limit: (json['limit'] as num?)?.toInt() ?? items.length,
      records: items,
    );
  }
}
