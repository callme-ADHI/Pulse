import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../providers.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimensions.dart';
import '../../theme/app_text.dart';

/// Modal bottom sheet to manually log time worked on a project:
/// how much time, for what (tag + work note), and when (date & time).
class LogTimeSheet extends ConsumerStatefulWidget {
  const LogTimeSheet({
    super.key,
    required this.projectId,
    required this.projectName,
  });

  final String projectId;
  final String projectName;

  @override
  ConsumerState<LogTimeSheet> createState() => _LogTimeSheetState();
}

class _LogTimeSheetState extends ConsumerState<LogTimeSheet> {
  int _hours = 1;
  int _minutes = 0;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  String _tag = 'code';
  final _whatCtrl = TextEditingController();
  final _nextStepCtrl = TextEditingController();
  bool _saving = false;

  static const _tags = ['code', 'read', 'plan', 'design', 'research'];
  static const _presets = [
    (label: '15m', h: 0, m: 15),
    (label: '30m', h: 0, m: 30),
    (label: '1h', h: 1, m: 0),
    (label: '2h', h: 2, m: 0),
    (label: '4h', h: 4, m: 0),
  ];

  @override
  void dispose() {
    _whatCtrl.dispose();
    _nextStepCtrl.dispose();
    super.dispose();
  }

  int get _totalMinutes => (_hours * 60) + _minutes;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: now,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.gold,
            onPrimary: Colors.black,
            surface: AppColors.surface2,
            onSurface: AppColors.textPrimary,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppColors.gold,
            onPrimary: Colors.black,
            surface: AppColors.surface2,
            onSurface: AppColors.textPrimary,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedTime = picked);
    }
  }

  Future<void> _save() async {
    if (_totalMinutes <= 0 || _saving) return;
    setState(() => _saving = true);

    try {
      final endedAt = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
        _selectedTime.hour,
        _selectedTime.minute,
      );

      await ref.read(sessionDaoProvider).logManualSession(
            projectId: widget.projectId,
            endedAt: endedAt,
            durationMinutes: _totalMinutes,
            tag: _tag,
            workNote: _whatCtrl.text.trim().isEmpty
                ? null
                : _whatCtrl.text.trim(),
            nextStep: _nextStepCtrl.text.trim().isEmpty
                ? null
                : _nextStepCtrl.text.trim(),
          );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('EEE, MMM d, yyyy').format(_selectedDate);
    final timeStr = _selectedTime.format(context);

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        decoration: const BoxDecoration(
          color: AppColors.surface2,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          border: Border(top: BorderSide(color: AppColors.borderStrong)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text('Log Worked Time', style: AppText.title()),
              const SizedBox(height: 2),
              Text(
                widget.projectName,
                style: AppText.body().copyWith(color: AppColors.gold, fontSize: 12),
              ),
              const SizedBox(height: 20),

              // ── Duration Presets & Steppers ──────────────────────────
              Text('HOW MUCH TIME', style: AppText.label()),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _presets.map((p) {
                  final sel = _hours == p.h && _minutes == p.m;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _hours = p.h;
                      _minutes = p.m;
                    }),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: sel ? AppColors.gold : AppColors.surface1,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: sel ? AppColors.gold : AppColors.borderDefault,
                        ),
                      ),
                      child: Text(
                        p.label,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: sel ? Colors.black : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StepperBox(
                      label: 'HOURS',
                      value: _hours,
                      onDec: _hours > 0 ? () => setState(() => _hours--) : null,
                      onInc: _hours < 23 ? () => setState(() => _hours++) : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StepperBox(
                      label: 'MINUTES',
                      value: _minutes,
                      onDec: _minutes >= 5
                          ? () => setState(() => _minutes -= 5)
                          : (_minutes > 0 ? () => setState(() => _minutes = 0) : null),
                      onInc: _minutes <= 50
                          ? () => setState(() => _minutes += 5)
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ── When (Date & Time) ────────────────────────────────────
              Text('WHEN', style: AppText.label()),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: GestureDetector(
                      onTap: _pickDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: AppColors.surface1,
                          borderRadius:
                              BorderRadius.circular(AppDim.radiusBtn),
                          border: Border.all(color: AppColors.borderDefault),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today_rounded,
                                size: 15, color: AppColors.gold),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                dateStr,
                                style: AppText.bodyWhite().copyWith(fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: GestureDetector(
                      onTap: _pickTime,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: AppColors.surface1,
                          borderRadius:
                              BorderRadius.circular(AppDim.radiusBtn),
                          border: Border.all(color: AppColors.borderDefault),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.schedule_rounded,
                                size: 15, color: AppColors.textSecondary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                timeStr,
                                style: AppText.bodyWhite().copyWith(fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ── For What (Tag + Note) ─────────────────────────────────
              Text('FOR WHAT', style: AppText.label()),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _tags.map((t) {
                  final sel = _tag == t;
                  return ChoiceChip(
                    label: Text(t.toUpperCase()),
                    selected: sel,
                    onSelected: (_) => setState(() => _tag = t),
                    selectedColor: AppColors.gold,
                    backgroundColor: AppColors.surface1,
                    labelStyle: TextStyle(
                      color: sel ? Colors.black : AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                    showCheckmark: false,
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _whatCtrl,
                maxLines: 2,
                style: AppText.bodyWhite(),
                decoration: const InputDecoration(
                  hintText: 'What did you work on? (e.g. Implemented auth flow)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nextStepCtrl,
                style: AppText.bodyWhite(),
                decoration: const InputDecoration(
                  hintText: 'Next step / where to pick up (optional)',
                ),
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _totalMinutes > 0 && !_saving ? _save : null,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black,
                          ),
                        )
                      : Text(
                          'Log ${_hours > 0 ? "${_hours}h " : ""}${_minutes}m',
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepperBox extends StatelessWidget {
  const _StepperBox({
    required this.label,
    required this.value,
    required this.onDec,
    required this.onInc,
  });

  final String label;
  final int value;
  final VoidCallback? onDec;
  final VoidCallback? onInc;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface1,
        borderRadius: BorderRadius.circular(AppDim.radiusBtn),
        border: Border.all(color: AppColors.borderDefault),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.label().copyWith(fontSize: 9)),
              Text(
                value.toString().padLeft(2, '0'),
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            onPressed: onDec,
            icon: const Icon(Icons.remove_rounded, size: 18),
            color: onDec != null ? AppColors.textPrimary : AppColors.textMuted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
          IconButton(
            onPressed: onInc,
            icon: const Icon(Icons.add_rounded, size: 18),
            color: onInc != null ? AppColors.gold : AppColors.textMuted,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }
}
