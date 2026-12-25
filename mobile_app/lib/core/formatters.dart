import 'package:intl/intl.dart';

/// Shared display formatting helpers for occupancy metrics and timestamps.
class Formatters {
  Formatters._();

  static final DateFormat _dateTime = DateFormat('d MMM, h:mm a');
  static final DateFormat _shortTime = DateFormat('h:mm:ss a');

  static String percentage(double value) => '${value.toStringAsFixed(1)}%';

  static String dateTime(DateTime? dt) {
    if (dt == null) return '—';
    return _dateTime.format(dt.toLocal());
  }

  static String shortTime(DateTime? dt) {
    if (dt == null) return '—';
    return _shortTime.format(dt.toLocal());
  }

  static String relativeTime(DateTime? dt, {DateTime? now}) {
    if (dt == null) return 'Never';
    final diff = (now ?? DateTime.now()).difference(dt.toLocal());
    if (diff.inSeconds < 5) return 'just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return dateTime(dt);
  }

  static String occupancyStatus(double percentage, {bool overCapacity = false}) {
    if (overCapacity) return 'Over Capacity';
    if (percentage >= 85) return 'Nearly Full';
    if (percentage >= 60) return 'Filling Up';
    return 'Seats Available';
  }
}
