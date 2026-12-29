import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../db/database.dart';
import '../../engine/decay/decay_calculator.dart';
import '../../engine/session/session_lifecycle_service.dart';
import '../../providers.dart';

/// Data object combining a project with its live decay score/zone.
class ProjectWithDecay {
  final Project project;
  final double score;
  final String zone;
  const ProjectWithDecay({
    required this.project,
    required this.score,
    required this.zone,
  });
}

List<ProjectWithDecay> _enrichAndSort(
  List<Project> projects,
  List<DeadTime> allDeadTimes,
) {
  final now = DateTime.now();
  final zoneOrder = {'critical': 0, 'cold': 1, 'drifting': 2, 'active': 3};

  final Map<String, List<DeadPeriod>> deadByProject = {};
  for (final dt in allDeadTimes) {
    (deadByProject[dt.projectId] ??= []).add(
      DeadPeriod(fromDate: dt.fromDate, toDate: dt.toDate),
    );
  }

  final enriched = projects.map((p) {
    final result = DecayCalculator.compute(
      DecayInput(
        lastSessionAt: p.lastSessionAt,
        projectCreatedAt: p.createdAt,
        avgGapDays: p.avgGapDays,
        weight: p.weight,
        deadPeriods: deadByProject[p.id] ?? const [],
        endDate: p.endDate,
        status: p.status,
      ),
      now: now,
    );
    return ProjectWithDecay(
      project: p,
      score: result.score,
      zone: result.zone,
    );
  }).toList();

  enriched.sort((a, b) {
    final zo = (zoneOrder[a.zone] ?? 9).compareTo(zoneOrder[b.zone] ?? 9);
    if (zo != 0) return zo;
    final sc = b.score.compareTo(a.score);
    if (sc != 0) return sc;
    return b.project.weight.compareTo(a.project.weight);
  });

  return enriched;
}

final allDeadTimesProvider = StreamProvider<List<DeadTime>>((ref) {
  return ref.watch(deadTimeDaoProvider).watchAll();
});

/// Provider: all active & paused projects enriched with live decay score.
/// Sorted Critical → Active, then by score & weight descending.
final enrichedProjectsProvider =
    StreamProvider<List<ProjectWithDecay>>((ref) {
  final deadTimes = ref.watch(allDeadTimesProvider).valueOrNull ?? const [];
  return ref.watch(projectDaoProvider).watchHomeProjects().map(
        (projects) => _enrichAndSort(projects, deadTimes),
      );
});

/// Provider: ALL non-deleted projects (including completed/dropped) for the
/// full Projects screen list.
final enrichedAllProjectsProvider =
    StreamProvider<List<ProjectWithDecay>>((ref) {
  final deadTimes = ref.watch(allDeadTimesProvider).valueOrNull ?? const [];
  return ref.watch(projectDaoProvider).watchAllLive().map(
        (projects) => _enrichAndSort(projects, deadTimes),
      );
});

/// Live decay calculation for a single project (always up-to-date with sessions & dead time).
final projectDecayProvider =
    Provider.family<DecayResult, String>((ref, projectId) {
  final project = ref.watch(projectByIdProvider(projectId)).valueOrNull;
  if (project == null) {
    return const DecayResult(score: 0.0, zone: 'active');
  }
  final deadTimes =
      ref.watch(projectDeadTimesProvider(projectId)).valueOrNull ?? const [];
  return DecayCalculator.compute(
    DecayInput(
      lastSessionAt: project.lastSessionAt,
      projectCreatedAt: project.createdAt,
      avgGapDays: project.avgGapDays,
      weight: project.weight,
      deadPeriods: deadTimes
          .map((dt) => DeadPeriod(fromDate: dt.fromDate, toDate: dt.toDate))
          .toList(),
      endDate: project.endDate,
      status: project.status,
    ),
  );
});

/// Provider: the currently live (un-ended) session, if any.
final liveSessionProvider = StreamProvider<Session?>((ref) {
  return ref.watch(sessionDaoProvider).watchActiveSession();
});

// ── Session notifier ──────────────────────────────────────────────────────────

class SessionNotifier extends StateNotifier<AsyncValue<void>> {
  SessionNotifier(this.ref) : super(const AsyncData(null));
  final Ref ref;

  Future<String?> startSession(String projectId) async {
    state = const AsyncLoading();
    try {
      final live = await ref.read(sessionDaoProvider).getActiveSession();

      // If the live session is for THIS project, just resume it.
      if (live != null && live.projectId == projectId) {
        state = const AsyncData(null);
        await SessionLifecycleService.setActiveSessionId(live.id);
        return live.id;
      }

      // A different project is running — end it first.
      if (live != null) {
        await _endLive(live, stopReason: 'external_interrupt');
      }

      final sessionId = await _startNew(projectId);
      await SessionLifecycleService.setActiveSessionId(sessionId);
      state = const AsyncData(null);
      return sessionId;
    } catch (e, st) {
      state = AsyncError(e, st);
      return null;
    }
  }

  Future<void> endSession(
    String sessionId, {
    String? tag,
    String? stopReason,
    String? nextStep,
  }) async {
    final sessionDao = ref.read(sessionDaoProvider);
    final projectDao = ref.read(projectDaoProvider);

    final projectId = await _projectIdFromSession(sessionId);
    final sessions = await sessionDao.getSessionsForProject(projectId);
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (session == null) return;

    await sessionDao.endSession(
      sessionId,
      tag: tag,
      stopReason: stopReason,
      nextStep: nextStep,
    );

    // Clear persisted session ID so recovery logic doesn't re-open it.
    await SessionLifecycleService.setActiveSessionId(null);

    await sessionDao.recalculateProjectMomentum(
      session.projectId,
      candidateNote: nextStep,
      candidateEndedAt: DateTime.now(),
    );

    // Fallback: ensure lastNote is updated if provided
    if (nextStep != null && nextStep.isNotEmpty) {
      await projectDao.updateLastNote(session.projectId, nextStep);
    }
  }

  Future<void> _endLive(
    Session live, {
    required String stopReason,
  }) async {
    await ref.read(sessionDaoProvider).endSession(
      live.id,
      tag: null,
      stopReason: stopReason,
      nextStep: null,
    );
    await ref.read(sessionDaoProvider).recalculateProjectMomentum(live.projectId);
  }

  Future<String> _startNew(String projectId) async {
    final id = 'ses_${DateTime.now().millisecondsSinceEpoch}';
    await ref.read(sessionDaoProvider).startSession(
      SessionsCompanion.insert(
        id: id,
        projectId: projectId,
        startedAt: DateTime.now(),
      ),
    );
    return id;
  }

  Future<String> _projectIdFromSession(String sessionId) async {
    final live = await ref.read(sessionDaoProvider).getActiveSession();
    if (live?.id == sessionId) return live!.projectId;
    throw Exception('Session $sessionId not found');
  }
}

final sessionNotifierProvider =
    StateNotifierProvider<SessionNotifier, AsyncValue<void>>(
  (ref) => SessionNotifier(ref),
);
