import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/app_dimensions.dart';
import '../../db/database.dart';

/// Vertical execution phase timeline with status nodes, deadlines, and reorder support.
class PhaseStrip extends StatelessWidget {
  const PhaseStrip({
    super.key,
    required this.phases,
    required this.onAddPhase,
    required this.onTapPhase,
    this.onReorder,
  });

  final List<ExecutionPhase> phases;
  final VoidCallback onAddPhase;
  final void Function(ExecutionPhase) onTapPhase;
  final void Function(int oldIndex, int newIndex)? onReorder;

  @override
  Widget build(BuildContext context) {
    final doneCount = phases.where((p) => p.status == 'done').length;
    final progress = phases.isEmpty ? 0.0 : doneCount / phases.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (phases.isNotEmpty) ...[
          Row(
            children: [
              Text(
                '$doneCount of ${phases.length} phases complete',
                style: AppText.label().copyWith(color: AppColors.textSecondary),
              ),
              const Spacer(),
              Text(
                '${(progress * 100).round()}%',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: progress == 1.0 ? AppColors.zoneActiveFg : AppColors.gold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: progress),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 4,
                backgroundColor: AppColors.surface2,
                valueColor: AlwaysStoppedAnimation<Color>(
                  value == 1.0 ? AppColors.zoneActiveFg : AppColors.gold,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (phases.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppDim.pad16),
            margin: const EdgeInsets.only(bottom: AppDim.pad12),
            decoration: BoxDecoration(
              color: AppColors.surface1,
              borderRadius: BorderRadius.circular(AppDim.radiusCard),
              border: Border.all(color: AppColors.borderDefault),
            ),
            child: Text(
              'No execution phases yet. Break the project into vertical milestones.',
              style: AppText.body().copyWith(color: AppColors.textMuted),
            ),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: phases.length,
            itemBuilder: (context, index) {
              final phase = phases[index];
              final isLast = index == phases.length - 1;
              return _VerticalPhaseRow(
                key: ValueKey(phase.id),
                index: index,
                phase: phase,
                isLast: isLast,
                onTap: () => onTapPhase(phase),
                onMoveUp: (onReorder != null && index > 0)
                    ? () => onReorder!(index, index - 1)
                    : null,
                onMoveDown: (onReorder != null && !isLast)
                    ? () => onReorder!(index, index + 2)
                    : null,
              );
            },
          ),
        const SizedBox(height: 4),
        _AddPhaseButton(onTap: onAddPhase),
      ],
    );
  }
}

class _VerticalPhaseRow extends StatelessWidget {
  const _VerticalPhaseRow({
    super.key,
    required this.index,
    required this.phase,
    required this.isLast,
    required this.onTap,
    this.onMoveUp,
    this.onMoveDown,
  });

  final int index;
  final ExecutionPhase phase;
  final bool isLast;
  final VoidCallback onTap;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  bool get _isDelayed => phase.status == 'delayed';
  bool get _isOverdue =>
      phase.deadline != null &&
      phase.status != 'done' &&
      phase.status != 'delayed' &&
      phase.deadline!.isBefore(DateTime.now());

  Color get _statusColor => switch (phase.status) {
        'in_progress' => AppColors.gold,
        'done' => AppColors.zoneActiveFg,
        'delayed' => AppColors.zoneCriticalFg,
        _ => AppColors.textMuted,
      };

  Color get _borderColor {
    if (_isDelayed || _isOverdue) {
      return AppColors.zoneCriticalFg.withValues(alpha: 0.55);
    }
    if (phase.status == 'in_progress') {
      return AppColors.gold.withValues(alpha: 0.45);
    }
    if (phase.status == 'done') {
      return AppColors.zoneActiveFg.withValues(alpha: 0.25);
    }
    return AppColors.borderDefault;
  }

  String get _deadlineLabel {
    if (phase.deadline == null) return '';
    final now = DateTime.now();
    final d = phase.deadline!;
    if (phase.status == 'done') {
      return 'Done ${_fmtDate(phase.doneAt ?? d)}';
    }
    if (d.isBefore(now)) {
      final days = now.difference(d).inDays;
      return days == 0 ? 'Due today' : '${days}d overdue';
    }
    final days = d.difference(now).inDays;
    return days == 0 ? 'Due today' : '${days}d left';
  }

  Color get _deadlineColor {
    if (phase.deadline == null) return AppColors.textMuted;
    final now = DateTime.now();
    if (phase.status == 'done') return AppColors.zoneActiveFg;
    if (phase.deadline!.isBefore(now)) return AppColors.zoneCriticalFg;
    final days = phase.deadline!.difference(now).inDays;
    if (days <= 2) return AppColors.zoneColdFg;
    if (days <= 7) return AppColors.zoneDriftingFg;
    return AppColors.textSecondary;
  }

  static String _fmtDate(DateTime d) =>
      '${d.day} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

  @override
  Widget build(BuildContext context) {
    final effectiveStatusColor =
        (_isDelayed || _isOverdue) ? AppColors.zoneCriticalFg : _statusColor;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Timeline Gutter ───────────────────────────────────────────
          SizedBox(
            width: 28,
            child: Column(
              children: [
                const SizedBox(height: 14),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: phase.status == 'done'
                        ? AppColors.zoneActiveFg
                        : (_isDelayed || _isOverdue)
                            ? AppColors.zoneCriticalBg
                            : phase.status == 'in_progress'
                                ? AppColors.gold.withValues(alpha: 0.18)
                                : AppColors.surface1,
                    border: Border.all(
                      color: effectiveStatusColor,
                      width: phase.status == 'in_progress' ? 2 : 1.4,
                    ),
                    boxShadow: phase.status == 'in_progress'
                        ? [
                            BoxShadow(
                              color: AppColors.gold.withValues(alpha: 0.4),
                              blurRadius: 8,
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: phase.status == 'done'
                        ? const Icon(Icons.check_rounded, size: 11, color: Colors.black)
                        : (_isDelayed || _isOverdue)
                            ? const Icon(Icons.priority_high_rounded,
                                size: 11, color: AppColors.zoneCriticalFg)
                            : phase.status == 'in_progress'
                                ? Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: AppColors.gold,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            effectiveStatusColor.withValues(alpha: 0.45),
                            AppColors.borderDefault,
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // ── Phase Card ────────────────────────────────────────────────
          Expanded(
            child: GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                margin: EdgeInsets.only(bottom: isLast ? 8 : 10),
                padding: const EdgeInsets.all(AppDim.pad12),
                decoration: BoxDecoration(
                  color: (_isDelayed || _isOverdue)
                      ? AppColors.zoneCriticalBg.withValues(alpha: 0.55)
                      : phase.status == 'in_progress'
                          ? AppColors.surface2
                          : AppColors.surface1,
                  borderRadius: BorderRadius.circular(AppDim.radiusCard),
                  border: Border.all(color: _borderColor, width: 1.1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          (index + 1).toString().padLeft(2, '0'),
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            color: AppColors.textMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: effectiveStatusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            (_isDelayed || _isOverdue)
                                ? 'DELAYED'
                                : phase.status.replaceAll('_', ' ').toUpperCase(),
                            style: AppText.label().copyWith(
                              color: effectiveStatusColor,
                              fontSize: 9,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (phase.deadline != null) ...[
                          Icon(
                            (_isDelayed || _isOverdue)
                                ? Icons.warning_amber_rounded
                                : Icons.schedule_rounded,
                            size: 11,
                            color: _deadlineColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _deadlineLabel,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 10,
                              color: _deadlineColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (onMoveUp != null || onMoveDown != null) ...[
                          const SizedBox(width: 6),
                          if (onMoveUp != null)
                            GestureDetector(
                              onTap: onMoveUp,
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.keyboard_arrow_up_rounded,
                                    size: 16, color: AppColors.textMuted),
                              ),
                            ),
                          if (onMoveDown != null)
                            GestureDetector(
                              onTap: onMoveDown,
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.keyboard_arrow_down_rounded,
                                    size: 16, color: AppColors.textMuted),
                              ),
                            ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      phase.name,
                      style: AppText.titleSmall().copyWith(
                        fontSize: 14,
                        decoration: phase.status == 'done'
                            ? TextDecoration.lineThrough
                            : null,
                        decorationColor: AppColors.textMuted,
                        color: phase.status == 'done'
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                      ),
                    ),
                    if (phase.summary != null && phase.summary!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        phase.summary!,
                        style: AppText.body().copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddPhaseButton extends StatelessWidget {
  const _AddPhaseButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.surface1,
          borderRadius: BorderRadius.circular(AppDim.radiusBtn),
          border: Border.all(color: AppColors.borderDefault),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_rounded, color: AppColors.gold, size: 16),
            const SizedBox(width: 6),
            Text(
              'Add Phase',
              style: AppText.label().copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
