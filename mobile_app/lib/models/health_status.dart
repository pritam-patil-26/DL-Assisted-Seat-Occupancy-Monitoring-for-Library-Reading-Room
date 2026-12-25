/// Parsed result from `GET /api/health`.
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.database,
    this.dbName,
    this.serverVersion,
  });

  final String status;
  final String database;
  final String? dbName;
  final String? serverVersion;

  bool get isHealthy => status == 'ok' && database == 'connected';

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    return HealthStatus(
      status: json['status'] as String? ?? 'unknown',
      database: json['database'] as String? ?? 'unknown',
      dbName: json['db_name'] as String?,
      serverVersion: json['server_version'] as String?,
    );
  }
}
