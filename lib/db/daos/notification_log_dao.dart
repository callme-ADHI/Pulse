import 'package:drift/drift.dart';
import '../database.dart';

/// DAO for tracking sent notifications and enforcing daily/weekly anti-spam limits.
class NotificationLogDao {
  NotificationLogDao(this._db);
  final PulseDatabase _db;

  Future<int> sentTodayForProject(String projectId, {DateTime? now}) async {
    final current = now ?? DateTime.now();
    final startOfDay = DateTime(current.year, current.month, current.day);
    final rows = await (_db.select(_db.notificationLog)
          ..where((n) =>
              n.projectId.equals(projectId) &
              n.sentAt.isBiggerOrEqualValue(startOfDay)))
        .get();
    return rows.length;
  }

  Future<int> totalSentToday({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final startOfDay = DateTime(current.year, current.month, current.day);
    final rows = await (_db.select(_db.notificationLog)
          ..where((n) =>
              n.sentAt.isBiggerOrEqualValue(startOfDay) &
              n.type.isNotIn(['weekly_digest'])))
        .get();
    return rows.length;
  }

  Future<bool> wasWeeklyDigestSentThisWeek({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final cutoff = current.subtract(const Duration(days: 6));
    final rows = await (_db.select(_db.notificationLog)
          ..where((n) =>
              n.type.equals('weekly_digest') &
              n.sentAt.isBiggerOrEqualValue(cutoff)))
        .get();
    return rows.isNotEmpty;
  }

  Future<void> logSent({
    required String id,
    String? projectId,
    required String type,
    DateTime? sentAt,
  }) async {
    await _db.into(_db.notificationLog).insert(
          NotificationLogCompanion.insert(
            id: id,
            projectId: Value(projectId),
            sentAt: sentAt ?? DateTime.now(),
            type: type,
          ),
        );
  }
}
