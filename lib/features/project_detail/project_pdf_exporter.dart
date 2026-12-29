import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../db/database.dart';

/// Generates a structured, print-ready A4 PDF dossier for a project.
abstract final class ProjectPdfExporter {
  static const _gold = PdfColor.fromInt(0xFFC9A84C);
  static const _dark = PdfColor.fromInt(0xFF111111);
  static const _muted = PdfColor.fromInt(0xFF666666);
  static const _lightBg = PdfColor.fromInt(0xFFF6F6F6);
  static const _border = PdfColor.fromInt(0xFFE0E0E0);
  static const _green = PdfColor.fromInt(0xFF168A5B);
  static const _red = PdfColor.fromInt(0xFFB3261E);

  /// Normalize text so built-in PDF Helvetica font never fails on Unicode glyphs.
  static String _safe(String? input) {
    if (input == null || input.isEmpty) return '';
    return input
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('→', '->')
        .replaceAll('←', '<-')
        .replaceAll('•', '*')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF\n]'), '');
  }

  static String fmtDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
    return '${m}m';
  }

  static Future<Uint8List> buildDossierPdf({
    required Project project,
    required List<Session> sessions,
    required List<ExecutionPhase> phases,
    required List<ProjectItem> items,
    required List<LearningGoal> goals,
  }) async {
    final doc = pw.Document(
      title: '${_safe(project.name)} - Pulse Project Dossier',
      author: 'AEVORAX Pulse',
    );

    final completedSessions =
        sessions.where((s) => s.endedAt != null).toList()
          ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final totalSeconds = completedSessions.fold<int>(
      0,
      (sum, s) => sum + (s.durationSeconds ?? 0),
    );
    final manualCount = completedSessions.where((s) => s.isManual).length;
    final liveCount = completedSessions.length - manualCount;
    final avgSessionSec = completedSessions.isEmpty
        ? 0
        : totalSeconds ~/ completedSessions.length;

    final donePhases = phases.where((p) => p.status == 'done').length;
    final resolvedItems = items.where((i) => i.status == 'resolved').length;
    final doneGoals = goals.where((g) => g.isDone).length;

    final dateFmt = DateFormat('MMM d, yyyy');
    final completedDate = project.completedAt ?? project.lastSessionAt ?? DateTime.now();
    final spanDays = completedDate.difference(project.createdAt).inDays;

    // Group seconds by tag
    final Map<String, int> tagSeconds = {};
    for (final s in completedSessions) {
      final t = (s.tag == null || s.tag!.isEmpty) ? 'untagged' : s.tag!;
      tagSeconds[t] = (tagSeconds[t] ?? 0) + (s.durationSeconds ?? 0);
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (ctx) => _buildHeader(ctx, project, dateFmt, completedDate),
        footer: (ctx) => _buildFooter(ctx),
        build: (ctx) => [
          if (project.description != null &&
              project.description!.trim().isNotEmpty) ...[
            pw.Text(
              _safe(project.description),
              style: const pw.TextStyle(fontSize: 10.5, color: _muted),
            ),
            pw.SizedBox(height: 16),
          ],

          // ── KPI Summary Grid ─────────────────────────────────────────
          pw.Row(
            children: [
              _kpiBox('TOTAL TIME', fmtDuration(totalSeconds)),
              pw.SizedBox(width: 8),
              _kpiBox(
                'SESSIONS',
                '${completedSessions.length} ($liveCount live / $manualCount manual)',
              ),
              pw.SizedBox(width: 8),
              _kpiBox('AVG SESSION', fmtDuration(avgSessionSec)),
              pw.SizedBox(width: 8),
              _kpiBox('SPAN', '$spanDays days'),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              _kpiBox('PHASES', '$donePhases / ${phases.length} done'),
              pw.SizedBox(width: 8),
              _kpiBox('ISSUES / FEATURES', '$resolvedItems / ${items.length} resolved'),
              pw.SizedBox(width: 8),
              _kpiBox('LEARNING GOALS', '$doneGoals / ${goals.length} achieved'),
              pw.SizedBox(width: 8),
              _kpiBox(
                'ESTIMATE',
                project.estimatedMinutes != null
                    ? fmtDuration(project.estimatedMinutes! * 60)
                    : '-',
              ),
            ],
          ),
          pw.SizedBox(height: 20),

          // ── Time by Activity Tag ─────────────────────────────────────
          if (tagSeconds.isNotEmpty) ...[
            _sectionTitle('TIME BY ACTIVITY'),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _dark),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              headers: ['Activity', 'Time Spent', 'Share'],
              data: tagSeconds.entries.map((e) {
                final pct = totalSeconds > 0
                    ? (e.value / totalSeconds * 100).toStringAsFixed(1)
                    : '0.0';
                return [
                  _safe(e.key.toUpperCase()),
                  fmtDuration(e.value),
                  '$pct%',
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 18),
          ],

          // ── Execution Phases ─────────────────────────────────────────
          if (phases.isNotEmpty) ...[
            _sectionTitle('EXECUTION PHASES'),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _dark),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              headers: ['#', 'Phase', 'Status', 'Deadline', 'Completed'],
              data: phases.asMap().entries.map((entry) {
                final i = entry.key + 1;
                final p = entry.value;
                return [
                  i.toString().padLeft(2, '0'),
                  _safe(p.name),
                  _safe(p.status.replaceAll('_', ' ').toUpperCase()),
                  p.deadline != null ? dateFmt.format(p.deadline!) : '-',
                  p.doneAt != null ? dateFmt.format(p.doneAt!) : '-',
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 18),
          ],

          // ── Issues, Bugs & Features ──────────────────────────────────
          if (items.isNotEmpty) ...[
            _sectionTitle('ISSUES, BUGS & FEATURES'),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _dark),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 5,
              ),
              headers: ['Type', 'Title', 'Priority', 'Status', 'Resolved'],
              data: items.map((it) {
                return [
                  _safe(it.type.toUpperCase()),
                  _safe(it.title),
                  _safe(it.priority.toUpperCase()),
                  _safe(it.status.replaceAll('_', ' ').toUpperCase()),
                  it.resolvedAt != null ? dateFmt.format(it.resolvedAt!) : '-',
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 18),
          ],

          // ── Learning Goals ───────────────────────────────────────────
          if (goals.isNotEmpty) ...[
            _sectionTitle('LEARNING GOALS'),
            pw.SizedBox(height: 6),
            ...goals.map(
              (g) => pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      g.isDone ? '[DONE] ' : '[OPEN] ',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: g.isDone ? _green : _muted,
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        _safe(g.topic),
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 18),
          ],

          // ── Session Log ──────────────────────────────────────────────
          if (completedSessions.isNotEmpty) ...[
            _sectionTitle('WORK SESSION LOG'),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: _dark),
              cellStyle: const pw.TextStyle(fontSize: 8.5),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
              headers: ['Date', 'Duration', 'Mode', 'Tag', 'Notes'],
              data: completedSessions.map((s) {
                final note = _safe(
                  (s.stopNote != null && s.stopNote!.isNotEmpty)
                      ? s.stopNote
                      : s.nextStep ?? '-',
                );
                return [
                  dateFmt.format(s.startedAt),
                  fmtDuration(s.durationSeconds ?? 0),
                  s.isManual ? 'Manual' : 'Live',
                  _safe((s.tag ?? '-').toUpperCase()),
                  note,
                ];
              }).toList(),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildHeader(
    pw.Context ctx,
    Project project,
    DateFormat dateFmt,
    DateTime completedDate,
  ) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 1.5)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'AEVORAX PULSE // PROJECT DOSSIER',
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: _gold,
                    letterSpacing: 1.5,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  _safe(project.name),
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                    color: _dark,
                  ),
                ),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: pw.BoxDecoration(
                  color: project.status == 'completed' ? _green : _red,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  project.status.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                '${dateFmt.format(project.createdAt)} -> ${dateFmt.format(completedDate)}',
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFooter(pw.Context ctx) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.5)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Generated by Pulse by AEVORAX',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
          pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ],
      ),
    );
  }

  static pw.Widget _kpiBox(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          color: _lightBg,
          borderRadius: pw.BorderRadius.circular(4),
          border: pw.Border.all(color: _border, width: 0.6),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 7,
                fontWeight: pw.FontWeight.bold,
                color: _muted,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              _safe(value),
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: _dark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static pw.Widget _sectionTitle(String title) {
    return pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 10,
        fontWeight: pw.FontWeight.bold,
        color: _dark,
        letterSpacing: 1.0,
      ),
    );
  }
}
