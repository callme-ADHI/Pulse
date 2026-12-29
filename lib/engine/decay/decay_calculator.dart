/// Pure Dart decay calculator — zero Flutter or Drift imports.
/// Testable without a widget tree or database.
///
/// Design invariants:
/// 1. At t = 0 effective days (just touched), time decay is 0.0 ('active').
/// 2. Priority weight (0.1–5.0) scales the *rate* of decay (0.60x–1.50x),
///    never adding a constant baseline penalty at t = 0.
/// 3. Dead-time periods (sick, holiday, blocked) are subtracted from elapsed time.
/// 4. Optional project deadline (endDate) adds bounded urgency pressure as the
///    deadline approaches or becomes overdue.
library;

/// A dead-time period — plain Dart, no Drift dependencies.
class DeadPeriod {
  const DeadPeriod({required this.fromDate, required this.toDate});
  final DateTime fromDate;
  final DateTime toDate;
}

/// Inputs to the decay formula.
class DecayInput {
  const DecayInput({
    required this.lastSessionAt,
    required this.projectCreatedAt,
    required this.avgGapDays,
    required this.weight,
    this.deadPeriods = const [],
    this.endDate,
    this.status = 'active',
  });

  /// When the last session ended. Null if no sessions yet.
  final DateTime? lastSessionAt;

  /// Project creation date (fallback when no sessions).
  final DateTime projectCreatedAt;

  /// Rolling EMA gap between sessions. Seeded at 3.0.
  final double avgGapDays;

  /// User-set urgency weight (0.1–5.0). Default 1.0.
  final double weight;

  /// Dead-time periods logged against this project.
  final List<DeadPeriod> deadPeriods;

  /// Optional project deadline.
  final DateTime? endDate;

  /// Project lifecycle status ('active', 'paused', etc.).
  final String status;
}

/// The result of a decay computation.
class DecayResult {
  const DecayResult({required this.score, required this.zone});

  /// Clamped 0–100. Higher = more decayed / urgent.
  final double score;

  /// 'active' | 'drifting' | 'cold' | 'critical'
  final String zone;
}

abstract final class DecayCalculator {
  // ── Zone thresholds ────────────────────────────────────────────────────────
  static const double _thresholdDrifting = 30.0;
  static const double _thresholdCold = 55.0;
  static const double _thresholdCritical = 80.0;

  /// Compute effective days since last session, subtracting overlapping dead time.
  static double effectiveDaysSince(
    DateTime? lastSession,
    DateTime projectCreatedAt,
    List<DeadPeriod> deadPeriods, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final since = lastSession ?? projectCreatedAt;
    if (!current.isAfter(since)) return 0.0;

    double total = current.difference(since).inMinutes / 1440.0;

    for (final dt in deadPeriods) {
      final overlapStart = dt.fromDate.isAfter(since) ? dt.fromDate : since;
      final overlapEnd = dt.toDate.isBefore(current) ? dt.toDate : current;
      if (overlapEnd.isAfter(overlapStart)) {
        total -= overlapEnd.difference(overlapStart).inMinutes / 1440.0;
      }
    }
    return total.clamp(0.0, double.infinity);
  }

  /// Normalise weight (0.1–5.0) to a 0.60–1.50 decay-rate multiplier.
  static double weightFactor(double weight) =>
      0.6 + (weight.clamp(0.0, 5.0) / 5.0) * 0.9;

  /// Deadline urgency boost (0–30 points) for active projects with an [endDate].
  static double deadlinePressure(
    DateTime? endDate,
    String status, {
    DateTime? now,
  }) {
    if (endDate == null || status != 'active') return 0.0;
    final current = now ?? DateTime.now();
    final hoursLeft = endDate.difference(current).inMinutes / 60.0;
    if (hoursLeft < 0) return 30.0; // Overdue project
    if (hoursLeft <= 48) return 15.0; // Due within 48 hours
    if (hoursLeft <= 168) return 5.0; // Due within 7 days
    return 0.0;
  }

  /// Full decay formula:
  ///   recencyTerm   = (effectiveDays / 14.0) * 45.0
  ///   cadenceTerm   = (effectiveDays / safeAvgGap) * 40.0
  ///   wf            = weightFactor(weight)          // 0.60 .. 1.50
  ///   timeDecay     = (recencyTerm + cadenceTerm) * wf
  ///   score         = clamp(timeDecay + deadlinePressure, 0, 100)
  static DecayResult compute(DecayInput input, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final days = effectiveDaysSince(
      input.lastSessionAt,
      input.projectCreatedAt,
      input.deadPeriods,
      now: current,
    );
    final safeAvg = input.avgGapDays.clamp(0.5, 30.0);
    final wf = weightFactor(input.weight.clamp(0.1, 5.0));

    final recencyTerm = (days / 14.0) * 45.0;
    final cadenceTerm = (days / safeAvg) * 40.0;
    final timeDecay = (recencyTerm + cadenceTerm) * wf;
    final pressure = deadlinePressure(
      input.endDate,
      input.status,
      now: current,
    );

    final score = (timeDecay + pressure).clamp(0.0, 100.0);
    return DecayResult(score: score, zone: zoneFor(score));
  }

  /// EMA update after each session:
  ///   avgGap = (current * 0.7) + (newGap * 0.3)
  static double updateAvgGap(double currentAvg, double newGapDays) {
    return ((currentAvg * 0.7) + (newGapDays * 0.3)).clamp(0.5, 30.0);
  }

  /// Map score → zone label.
  static String zoneFor(double score) {
    if (score >= _thresholdCritical) return 'critical';
    if (score >= _thresholdCold) return 'cold';
    if (score >= _thresholdDrifting) return 'drifting';
    return 'active';
  }
}
