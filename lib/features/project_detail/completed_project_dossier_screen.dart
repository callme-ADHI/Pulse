import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../../db/database.dart';
import '../../providers.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimensions.dart';
import '../../theme/app_text.dart';
import 'project_pdf_exporter.dart';

/// Executive summary & PDF export screen for completed (or any) projects.
class CompletedProjectDossierScreen extends ConsumerStatefulWidget {
  const CompletedProjectDossierScreen({super.key, required this.projectId});
  final String projectId;

  @override
  ConsumerState<CompletedProjectDossierScreen> createState() =>
      _CompletedProjectDossierScreenState();
}

class _CompletedProjectDossierScreenState
    extends ConsumerState<CompletedProjectDossierScreen> {
  bool _exporting = false;

  Future<void> _exportPdf({
    required Project project,
    required List<Session> sessions,
    required List<ExecutionPhase> phases,
    required List<ProjectItem> items,
    required List<LearningGoal> goals,
    required bool printMode,
  }) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await ProjectPdfExporter.buildDossierPdf(
        project: project,
        sessions: sessions,
        phases: phases,
        items: items,
        goals: goals,
      );

      final safeName = project.name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      final fileName = '${safeName.isEmpty ? "project" : safeName}_dossier.pdf';

      if (printMode) {
        await Printing.layoutPdf(
          name: fileName,
          onLayout: (_) async => bytes,
        );
      } else {
        final dir = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$fileName');
        await file.writeAsBytes(bytes);

        if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('PDF saved to ${file.path}'),
                backgroundColor: AppColors.surface3,
              ),
            );
          }
          await Printing.layoutPdf(
            name: fileName,
            onLayout: (_) async => bytes,
          );
        } else {
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(file.path, mimeType: 'application/pdf')],
              subject: '${project.name} — Project Dossier',
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('PDF export failed: $e'),
            backgroundColor: AppColors.zoneCriticalBg,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final projectAsync = ref.watch(projectByIdProvider(widget.projectId));
    final sessionsAsync = ref.watch(projectSessionsProvider(widget.projectId));
    final phasesAsync = ref.watch(projectPhasesProvider(widget.projectId));
    final itemsAsync = ref.watch(projectItemsProvider(widget.projectId));
    final goalsAsync = ref.watch(projectLearningGoalsProvider(widget.projectId));

    return projectAsync.when(
      loading: () => const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.gold),
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: Text('Error: $e', style: AppText.body())),
      ),
      data: (project) {
        if (project == null) {
          return Scaffold(
            backgroundColor: AppColors.background,
            body: Center(child: Text('Project not found', style: AppText.body())),
          );
        }

        final sessions = sessionsAsync.valueOrNull ?? [];
        final phases = phasesAsync.valueOrNull ?? [];
        final items = itemsAsync.valueOrNull ?? [];
        final goals = goalsAsync.valueOrNull ?? [];

        final completedSessions = sessions
            .where((s) => s.endedAt != null)
            .toList()
          ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
        final totalSeconds = completedSessions.fold<int>(
          0,
          (sum, s) => sum + (s.durationSeconds ?? 0),
        );
        final manualCount = completedSessions.where((s) => s.isManual).length;
        final liveCount = completedSessions.length - manualCount;
        final donePhases = phases.where((p) => p.status == 'done').length;
        final resolvedItems = items.where((i) => i.status == 'resolved').length;
        final doneGoals = goals.where((g) => g.isDone).length;

        final dateFmt = DateFormat('MMM d, yyyy');
        final completedAt =
            project.completedAt ?? project.lastSessionAt ?? DateTime.now();
        final spanDays = completedAt.difference(project.createdAt).inDays;

        // Tag breakdown
        final Map<String, int> tagSeconds = {};
        for (final s in completedSessions) {
          final tag = (s.tag == null || s.tag!.isEmpty) ? 'untagged' : s.tag!;
          tagSeconds[tag] = (tagSeconds[tag] ?? 0) + (s.durationSeconds ?? 0);
        }

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: AppColors.background,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.chevron_left_rounded,
                  color: AppColors.textSecondary, size: 28),
              onPressed: () => context.pop(),
            ),
            title: Text('Project Dossier', style: AppText.title()),
            actions: [
              IconButton(
                tooltip: 'Print / Preview PDF',
                icon: const Icon(Icons.print_rounded,
                    color: AppColors.textSecondary, size: 20),
                onPressed: _exporting
                    ? null
                    : () => _exportPdf(
                          project: project,
                          sessions: sessions,
                          phases: phases,
                          items: items,
                          goals: goals,
                          printMode: true,
                        ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: GestureDetector(
                  onTap: _exporting
                      ? null
                      : () => _exportPdf(
                            project: project,
                            sessions: sessions,
                            phases: phases,
                            items: items,
                            goals: goals,
                            printMode: false,
                          ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_exporting)
                          const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        else
                          const Icon(Icons.picture_as_pdf_rounded,
                              size: 14, color: Colors.black),
                        const SizedBox(width: 6),
                        Text(
                          'Export PDF',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.black,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
            children: [
              // ── Hero Card ──────────────────────────────────────────────
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.surface2, AppColors.surface1],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.statusColor(project.status)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            project.status.toUpperCase(),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppColors.statusColor(project.status),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${dateFmt.format(project.createdAt)} → ${dateFmt.format(completedAt)}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      project.name,
                      style: AppText.display().copyWith(fontSize: 22),
                    ),
                    if (project.description != null &&
                        project.description!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        project.description!,
                        style: AppText.body()
                            .copyWith(color: AppColors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ── KPI Grid ───────────────────────────────────────────────
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 2.1,
                children: [
                  _KpiTile(
                    label: 'TOTAL TIME',
                    value: ProjectPdfExporter.fmtDuration(totalSeconds),
                    accent: AppColors.gold,
                  ),
                  _KpiTile(
                    label: 'SESSIONS',
                    value: '${completedSessions.length} ($liveCount live · $manualCount manual)',
                  ),
                  _KpiTile(
                    label: 'PHASES DONE',
                    value: '$donePhases / ${phases.length}',
                    accent: AppColors.zoneActiveFg,
                  ),
                  _KpiTile(
                    label: 'ISSUES / FEATURES',
                    value: '$resolvedItems / ${items.length} resolved',
                  ),
                  _KpiTile(
                    label: 'LEARNING GOALS',
                    value: '$doneGoals / ${goals.length} achieved',
                  ),
                  _KpiTile(
                    label: 'CALENDAR SPAN',
                    value: '$spanDays day${spanDays == 1 ? '' : 's'}',
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── Time by Activity ───────────────────────────────────────
              if (tagSeconds.isNotEmpty) ...[
                Text('TIME BY ACTIVITY', style: AppText.label()),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface1,
                    borderRadius: BorderRadius.circular(AppDim.radiusCard),
                    border: Border.all(color: AppColors.borderDefault),
                  ),
                  child: Column(
                    children: tagSeconds.entries.map((e) {
                      final ratio = totalSeconds > 0
                          ? (e.value / totalSeconds).clamp(0.0, 1.0)
                          : 0.0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  e.key.toUpperCase(),
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${ProjectPdfExporter.fmtDuration(e.value)} (${(ratio * 100).round()}%)',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    color: AppColors.gold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 5,
                                backgroundColor: AppColors.surface2,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppColors.gold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 24),
              ],

              // ── Execution Phases ───────────────────────────────────────
              if (phases.isNotEmpty) ...[
                Text('EXECUTION PHASES', style: AppText.label()),
                const SizedBox(height: 10),
                ...phases.asMap().entries.map((entry) {
                  final idx = entry.key + 1;
                  final p = entry.value;
                  final isDone = p.status == 'done';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface1,
                      borderRadius: BorderRadius.circular(AppDim.radiusCard),
                      border: Border.all(color: AppColors.borderDefault),
                    ),
                    child: Row(
                      children: [
                        Text(
                          idx.toString().padLeft(2, '0'),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.name,
                            style: AppText.bodyWhite(),
                          ),
                        ),
                        Text(
                          p.doneAt != null
                              ? dateFmt.format(p.doneAt!)
                              : p.status.replaceAll('_', ' ').toUpperCase(),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            color: isDone
                                ? AppColors.zoneActiveFg
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 16),
              ],

              // ── Issues, Bugs & Features ────────────────────────────────
              if (items.isNotEmpty) ...[
                Text('ISSUES, BUGS & FEATURES', style: AppText.label()),
                const SizedBox(height: 10),
                ...items.map((it) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surface1,
                        borderRadius: BorderRadius.circular(AppDim.radiusCard),
                        border: Border.all(color: AppColors.borderDefault),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surface2,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              it.type.toUpperCase(),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 9,
                                color: AppColors.gold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(it.title, style: AppText.bodyWhite()),
                          ),
                          Text(
                            it.status.replaceAll('_', ' ').toUpperCase(),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              color: it.status == 'resolved'
                                  ? AppColors.zoneActiveFg
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    )),
                const SizedBox(height: 16),
              ],

              // ── Session History ────────────────────────────────────────
              if (completedSessions.isNotEmpty) ...[
                Text('SESSION HISTORY', style: AppText.label()),
                const SizedBox(height: 10),
                ...completedSessions.map((s) {
                  final note = (s.stopNote != null && s.stopNote!.isNotEmpty)
                      ? s.stopNote!
                      : (s.nextStep ?? '');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface1,
                      borderRadius: BorderRadius.circular(AppDim.radiusCard),
                      border: Border.all(color: AppColors.borderDefault),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              dateFmt.format(s.startedAt),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (s.isManual)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'MANUAL',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 8.5,
                                    color: AppColors.gold,
                                  ),
                                ),
                              ),
                            const Spacer(),
                            if (s.tag != null) ...[
                              Text(
                                s.tag!.toUpperCase(),
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Text(
                              ProjectPdfExporter.fmtDuration(
                                  s.durationSeconds ?? 0),
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.gold,
                              ),
                            ),
                          ],
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            note,
                            style: AppText.body().copyWith(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface1,
        borderRadius: BorderRadius.circular(AppDim.radiusCard),
        border: Border.all(color: AppColors.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: AppText.label().copyWith(fontSize: 9.5)),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: accent ?? AppColors.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
