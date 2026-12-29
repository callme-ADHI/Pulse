import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/db/daos/phase_dao.dart';
import 'package:pulse/db/daos/project_dao.dart';
import 'package:pulse/db/daos/project_item_dao.dart';
import 'package:pulse/db/daos/session_dao.dart';
import 'package:pulse/db/database.dart';
import 'package:pulse/features/project_detail/project_pdf_exporter.dart';

void main() {
  late PulseDatabase db;
  late ProjectDao projectDao;
  late SessionDao sessionDao;
  late ProjectItemDao itemDao;
  late PhaseDao phaseDao;

  setUp(() {
    db = PulseDatabase.forTesting(NativeDatabase.memory());
    projectDao = ProjectDao(db);
    sessionDao = SessionDao(db);
    itemDao = ProjectItemDao(db);
    phaseDao = PhaseDao(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('Manual time logging & chronological momentum', () {
    test('logs manual session with isManual=true and updates lastSessionAt', () async {
      final now = DateTime.now();
      await projectDao.insertProject(ProjectsCompanion.insert(
        id: 'p1',
        name: 'Pulse Core',
        createdAt: now.subtract(const Duration(days: 10)),
      ));

      final logTime = now.subtract(const Duration(hours: 2));
      await sessionDao.logManualSession(
        projectId: 'p1',
        endedAt: logTime,
        durationMinutes: 90,
        tag: 'code',
        workNote: 'Built vertical phase timeline',
      );

      final sessions = await sessionDao.getSessionsForProject('p1');
      expect(sessions, hasLength(1));
      expect(sessions.first.isManual, isTrue);
      expect(sessions.first.durationSeconds, 5400);
      expect(sessions.first.tag, 'code');
      expect(sessions.first.stopNote, 'Built vertical phase timeline');

      final proj = await projectDao.getById('p1');
      expect(proj!.lastSessionAt, isNotNull);
      expect(proj.lastNote, 'Built vertical phase timeline');
    });

    test('backfilling an older manual session does not overwrite newer lastSessionAt', () async {
      final now = DateTime.now();
      await projectDao.insertProject(ProjectsCompanion.insert(
        id: 'p2',
        name: 'Backfill Test',
        createdAt: now.subtract(const Duration(days: 14)),
      ));

      final recentEnd = now.subtract(const Duration(days: 1));
      await sessionDao.logManualSession(
        projectId: 'p2',
        endedAt: recentEnd,
        durationMinutes: 60,
        tag: 'plan',
        workNote: 'Recent work',
      );

      final olderEnd = now.subtract(const Duration(days: 7));
      await sessionDao.logManualSession(
        projectId: 'p2',
        endedAt: olderEnd,
        durationMinutes: 45,
        tag: 'research',
        workNote: 'Older research',
      );

      final proj = await projectDao.getById('p2');
      // lastSessionAt should still be the recent session (~1 day ago)
      expect(
        proj!.lastSessionAt!.difference(recentEnd).inSeconds.abs(),
        lessThan(2),
      );
      expect(proj.lastNote, 'Recent work');
      expect(proj.avgGapDays, greaterThanOrEqualTo(0.5));
    });
  });

  group('Project items (bugs, issues, features)', () {
    test('creates, resolves, and reopens items with resolvedAt tracking', () async {
      await projectDao.insertProject(ProjectsCompanion.insert(
        id: 'p3',
        name: 'Tracker App',
        createdAt: DateTime.now(),
      ));

      await itemDao.insertItem(ProjectItemsCompanion.insert(
        id: 'item1',
        projectId: 'p3',
        type: 'bug',
        title: 'Fix timer drift',
        priority: const Value('high'),
        createdAt: DateTime.now(),
      ));

      var items = await itemDao.getItemsForProject('p3');
      expect(items, hasLength(1));
      expect(items.first.status, 'open');
      expect(items.first.resolvedAt, isNull);

      await itemDao.updateStatus('item1', 'resolved');
      items = await itemDao.getItemsForProject('p3');
      expect(items.first.status, 'resolved');
      expect(items.first.resolvedAt, isNotNull);

      await itemDao.updateStatus('item1', 'open');
      items = await itemDao.getItemsForProject('p3');
      expect(items.first.status, 'open');
      expect(items.first.resolvedAt, isNull);
    });
  });

  group('Completed projects & PDF export', () {
    test('updateStatus sets completedAt and PDF exporter builds valid PDF bytes', () async {
      final created = DateTime.now().subtract(const Duration(days: 5));
      await projectDao.insertProject(ProjectsCompanion.insert(
        id: 'p4',
        name: 'Pulse — Launch 🚀',
        description: const Value('Shipped v1 → v2'),
        createdAt: created,
      ));

      await phaseDao.insertPhase(ExecutionPhasesCompanion.insert(
        id: 'ph1',
        projectId: 'p4',
        order: 0,
        name: 'Architecture & Schema',
        status: const Value('done'),
        doneAt: Value(DateTime.now()),
      ));

      await sessionDao.logManualSession(
        projectId: 'p4',
        endedAt: DateTime.now().subtract(const Duration(hours: 1)),
        durationMinutes: 120,
        tag: 'code',
        workNote: 'Implemented PDF export — tested on Linux',
      );

      await itemDao.insertItem(ProjectItemsCompanion.insert(
        id: 'it1',
        projectId: 'p4',
        type: 'feature',
        title: 'PDF Dossier',
        status: const Value('resolved'),
        createdAt: created,
        resolvedAt: Value(DateTime.now()),
      ));

      await projectDao.updateStatus('p4', 'completed');
      final proj = await projectDao.getById('p4');
      expect(proj!.completedAt, isNotNull);

      final sessions = await sessionDao.getSessionsForProject('p4');
      final phases = await phaseDao.getPhasesForProject('p4');
      final items = await itemDao.getItemsForProject('p4');

      final pdfBytes = await ProjectPdfExporter.buildDossierPdf(
        project: proj,
        sessions: sessions,
        phases: phases,
        items: items,
        goals: const [],
      );

      expect(pdfBytes.length, greaterThan(500));
      // Verify PDF magic header "%PDF-"
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });
}
