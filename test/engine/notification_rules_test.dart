import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/db/daos/notification_log_dao.dart';
import 'package:pulse/db/database.dart';
import 'package:pulse/engine/notifications/notification_rules.dart';

void main() {
  group('NotificationRules', () {
    test('blocks pushes during quiet hours (22:00–07:59)', () {
      for (final h in [22, 23, 0, 3, 7]) {
        final d = NotificationRules.canSendProjectPush(
          sentTodayForProject: 0,
          totalSentToday: 0,
          currentHour: h,
        );
        expect(d.shouldSend, isFalse, reason: 'Hour $h should be quiet');
      }
      final morning = NotificationRules.canSendProjectPush(
        sentTodayForProject: 0,
        totalSentToday: 0,
        currentHour: 8,
      );
      expect(morning.shouldSend, isTrue);
    });

    test('enforces max 1 push per project per day and max 3 total per day', () {
      final perProjectBlocked = NotificationRules.canSendProjectPush(
        sentTodayForProject: 1,
        totalSentToday: 1,
        currentHour: 14,
      );
      expect(perProjectBlocked.shouldSend, isFalse);

      final appCapBlocked = NotificationRules.canSendProjectPush(
        sentTodayForProject: 0,
        totalSentToday: 3,
        currentHour: 14,
      );
      expect(appCapBlocked.shouldSend, isFalse);
    });
  });

  group('NotificationLogDao', () {
    late PulseDatabase db;
    late NotificationLogDao dao;

    setUp(() {
      db = PulseDatabase.forTesting(NativeDatabase.memory());
      dao = NotificationLogDao(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('tracks per-project daily count, total daily count, and weekly digest', () async {
      final now = DateTime(2026, 6, 15, 14, 0);

      await dao.logSent(
        id: 'n1',
        projectId: 'p1',
        type: 'cold_alert',
        sentAt: now,
      );
      await dao.logSent(
        id: 'n2',
        projectId: 'p2',
        type: 'nudge',
        sentAt: now,
      );

      expect(await dao.sentTodayForProject('p1', now: now), 1);
      expect(await dao.sentTodayForProject('p3', now: now), 0);
      expect(await dao.totalSentToday(now: now), 2);
      expect(await dao.wasWeeklyDigestSentThisWeek(now: now), isFalse);

      await dao.logSent(
        id: 'n3',
        projectId: null,
        type: 'weekly_digest',
        sentAt: now,
      );

      // Weekly digest does not count against daily project nudge cap
      expect(await dao.totalSentToday(now: now), 2);
      expect(await dao.wasWeeklyDigestSentThisWeek(now: now), isTrue);
    });
  });
}
