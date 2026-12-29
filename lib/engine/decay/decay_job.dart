import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:workmanager/workmanager.dart';
import '../../db/daos/dead_time_dao.dart';
import '../../db/daos/decay_log_dao.dart';
import '../../db/daos/notification_log_dao.dart';
import '../../db/daos/phase_dao.dart';
import '../../db/daos/project_dao.dart';
import '../../db/database.dart';
import '../notifications/notification_rules.dart';
import '../notifications/notification_scheduler.dart';
import 'decay_calculator.dart';

const String kDecayJobName = 'pulse_decay_job';
const String kDecayJobTag = 'aevorax.pulse.decay';
const String _kLastDecayRunKey = 'pulse_last_decay_run_ms';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task == kDecayJobName) await _runDecayJob();
    return true;
  });
}

Future<void> _runDecayJob() async {
  debugPrint('[DecayJob] Running...');
  final db = PulseDatabase();
  final projectDao = ProjectDao(db);
  final decayLogDao = DecayLogDao(db);
  final deadTimeDao = DeadTimeDao(db);
  final phaseDao = PhaseDao(db);
  final notifLogDao = NotificationLogDao(db);
  const uuid = Uuid();

  try {
    // ── 1. Decay scoring ────────────────────────────────────────────────────
    final projects = await projectDao.getProjectsForDecayJob();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dayKey =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    final scored = <({Project project, DecayResult result})>[];

    for (final project in projects) {
      final rawDeadTimes = await deadTimeDao.getDeadTimesForProject(project.id);
      final deadPeriods = rawDeadTimes
          .map((dt) => DeadPeriod(fromDate: dt.fromDate, toDate: dt.toDate))
          .toList();

      final input = DecayInput(
        lastSessionAt: project.lastSessionAt,
        projectCreatedAt: project.createdAt,
        avgGapDays: project.avgGapDays,
        weight: project.weight,
        deadPeriods: deadPeriods,
        endDate: project.endDate,
        status: project.status,
      );

      final result = DecayCalculator.compute(input, now: now);

      // Deterministic daily ID so multiple runs on the same day update cleanly.
      await decayLogDao.insertLog(
        DecayLogsCompanion(
          id: Value('${project.id}_$dayKey'),
          projectId: Value(project.id),
          date: Value(today),
          score: Value(result.score),
          zone: Value(result.zone),
        ),
      );

      scored.add((project: project, result: result));
      debugPrint(
        '[DecayJob] ${project.name}: ${result.score.toStringAsFixed(1)} (${result.zone})',
      );
    }

    // ── 2. Prioritized, rule-governed nudge notifications ───────────────────
    // Sort by score descending so 'critical' projects never get starved by
    // the daily app-wide cap (3/day).
    scored.sort((a, b) {
      final sc = b.result.score.compareTo(a.result.score);
      if (sc != 0) return sc;
      return b.project.weight.compareTo(a.project.weight);
    });

    int totalSentToday = await notifLogDao.totalSentToday(now: now);

    for (final entry in scored) {
      final zone = entry.result.zone;
      if (zone != 'critical' && zone != 'cold' && zone != 'drifting') {
        continue;
      }

      final sentForProject = await notifLogDao.sentTodayForProject(
        entry.project.id,
        now: now,
      );
      final decision = NotificationRules.canSendProjectPush(
        sentTodayForProject: sentForProject,
        totalSentToday: totalSentToday,
        currentHour: now.hour,
      );

      if (!decision.shouldSend) {
        debugPrint(
          '[DecayJob] Skipped nudge for ${entry.project.name}: ${decision.reason}',
        );
        continue;
      }

      final notifId = entry.project.id.hashCode.abs() % 100000;
      try {
        await sendProjectNudge(
          id: notifId,
          projectName: entry.project.name,
          zone: zone,
        );
        await notifLogDao.logSent(
          id: uuid.v4(),
          projectId: entry.project.id,
          type: zone == 'critical' ? 'cold_alert' : 'nudge',
          sentAt: now,
        );
        totalSentToday++;
      } catch (e) {
        debugPrint(
          '[DecayJob] Failed to send nudge for ${entry.project.name}: $e',
        );
      }
    }

    // ── 3. Weekly digest (Sunday >= 18:00, once per week) ───────────────────
    if (now.weekday == DateTime.sunday && now.hour >= 18) {
      final digestDecision = NotificationRules.canSendWeeklyDigest(
        currentHour: now.hour,
      );
      final alreadySent = await notifLogDao.wasWeeklyDigestSentThisWeek(now: now);
      if (digestDecision.shouldSend && !alreadySent && scored.isNotEmpty) {
        final criticalCount =
            scored.where((e) => e.result.zone == 'critical').length;
        final coldCount = scored.where((e) => e.result.zone == 'cold').length;
        final summary = criticalCount > 0
            ? '$criticalCount critical, $coldCount cold across ${scored.length} active projects.'
            : '${scored.length} active projects tracked. $coldCount cold.';
        try {
          await sendWeeklyDigest(summary: summary);
          await notifLogDao.logSent(
            id: uuid.v4(),
            projectId: null,
            type: 'weekly_digest',
            sentAt: now,
          );
        } catch (e) {
          debugPrint('[DecayJob] Failed to send weekly digest: $e');
        }
      }
    }

    await projectDao.hardDeleteExpired();

    // ── 4. Phase deadline check ─────────────────────────────────────────────
    try {
      final overduePhases = await phaseDao.getOverduePhases();
      for (final phase in overduePhases) {
        await phaseDao.markPhaseDelayed(phase.id);

        final project = await projectDao.getProjectById(phase.projectId);
        final projectName = project?.name ?? 'Project';
        final notifId = (phase.id.hashCode.abs() % 100000) + 200000;

        try {
          await sendPhaseDeadlineNotification(
            id: notifId,
            phaseName: phase.name,
            projectName: projectName,
            deadline: phase.deadline!,
          );
        } catch (e) {
          debugPrint(
            '[DecayJob] Phase deadline notif failed for ${phase.name}: $e',
          );
        }

        debugPrint(
          '[DecayJob] Phase "${phase.name}" in $projectName is overdue — marked delayed.',
        );
      }
    } catch (e) {
      debugPrint('[DecayJob] Phase deadline check failed: $e');
    }

    // Persist last run timestamp
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kLastDecayRunKey, now.millisecondsSinceEpoch);

    debugPrint('[DecayJob] Done. ${projects.length} projects processed.');
  } finally {
    await db.close();
  }
}

Future<void> registerDecayJob() async {
  await Workmanager().registerPeriodicTask(
    kDecayJobName,
    kDecayJobName,
    tag: kDecayJobTag,
    frequency: const Duration(hours: 24),
    initialDelay: const Duration(minutes: 5),
    constraints: Constraints(networkType: NetworkType.notRequired),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}

Future<void> runDecayJobIfStale([DateTime? lastRunAt]) async {
  DateTime? effectiveLast = lastRunAt;
  if (effectiveLast == null) {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_kLastDecayRunKey);
    if (ms != null) {
      effectiveLast = DateTime.fromMillisecondsSinceEpoch(ms);
    }
  }
  if (effectiveLast == null ||
      DateTime.now().difference(effectiveLast) > const Duration(hours: 24)) {
    await _runDecayJob();
  }
}
