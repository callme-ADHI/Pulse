import 'package:flutter_test/flutter_test.dart';
import 'package:pulse/engine/decay/decay_calculator.dart';

void main() {
  group('DecayCalculator — formula correctness', () {
    final fixedNow = DateTime(2026, 6, 15, 12, 0);

    test('score is 0 when project was just touched (day 0), even at max weight', () {
      final result = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow,
          projectCreatedAt: fixedNow,
          avgGapDays: 3.0,
          weight: 5.0,
        ),
        now: fixedNow,
      );
      expect(result.score, equals(0.0));
      expect(result.zone, 'active');
    });

    test('high priority decays faster than low priority at same cadence', () {
      final high = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 2)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 2)),
          avgGapDays: 3.0,
          weight: 5.0, // wf = 1.5
        ),
        now: fixedNow,
      );
      final low = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 2)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 2)),
          avgGapDays: 3.0,
          weight: 0.1, // wf ~= 0.618
        ),
        now: fixedNow,
      );
      expect(high.score, greaterThan(low.score));
    });

    test('score is clamped at 100 for very stale project', () {
      final result = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 100)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 100)),
          avgGapDays: 1.0,
          weight: 5.0,
        ),
        now: fixedNow,
      );
      expect(result.score, equals(100.0));
      expect(result.zone, 'critical');
    });

    test('cadence-respecting project stays healthier than behind-cadence project', () {
      // Project A: 10 days since session, avg gap 12 days (still on schedule)
      final onSchedule = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 10)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 10)),
          avgGapDays: 12.0,
          weight: 2.22, // wf = 1.0
        ),
        now: fixedNow,
      );
      // Project B: 10 days since session, avg gap 2 days (5x behind)
      final behind = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 10)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 10)),
          avgGapDays: 2.0,
          weight: 2.22,
        ),
        now: fixedNow,
      );
      expect(onSchedule.score, lessThan(behind.score));
      expect(behind.zone, 'critical');
    });

    test('dead time periods are subtracted from elapsed days', () {
      // 6 days since last session, but 5 days were logged as dead time -> 1 effective day
      final result = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 6)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 10)),
          avgGapDays: 3.0,
          weight: 2.22, // wf = 1.0
          deadPeriods: [
            DeadPeriod(
              fromDate: fixedNow.subtract(const Duration(days: 5)),
              toDate: fixedNow,
            ),
          ],
        ),
        now: fixedNow,
      );
      expect(result.zone, 'active');
      expect(result.score, lessThan(20.0));
    });

    test('overdue project deadline adds urgency pressure', () {
      final onTime = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 2)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 10)),
          avgGapDays: 3.0,
          weight: 2.22,
        ),
        now: fixedNow,
      );
      final overdue = DecayCalculator.compute(
        DecayInput(
          lastSessionAt: fixedNow.subtract(const Duration(days: 2)),
          projectCreatedAt: fixedNow.subtract(const Duration(days: 10)),
          avgGapDays: 3.0,
          weight: 2.22,
          endDate: fixedNow.subtract(const Duration(hours: 6)),
          status: 'active',
        ),
        now: fixedNow,
      );
      expect(overdue.score, closeTo(onTime.score + 30.0, 0.1));
    });

    group('Zone thresholds', () {
      test('score < 30 → active', () {
        expect(DecayCalculator.zoneFor(0), 'active');
        expect(DecayCalculator.zoneFor(29.9), 'active');
      });

      test('30 ≤ score < 55 → drifting', () {
        expect(DecayCalculator.zoneFor(30), 'drifting');
        expect(DecayCalculator.zoneFor(54.9), 'drifting');
      });

      test('55 ≤ score < 80 → cold', () {
        expect(DecayCalculator.zoneFor(55), 'cold');
        expect(DecayCalculator.zoneFor(79.9), 'cold');
      });

      test('score ≥ 80 → critical', () {
        expect(DecayCalculator.zoneFor(80), 'critical');
        expect(DecayCalculator.zoneFor(100), 'critical');
      });
    });

    group('EMA gap update', () {
      test('EMA update moves toward new gap', () {
        final newAvg = DecayCalculator.updateAvgGap(3.0, 7.0);
        expect(newAvg, closeTo(3.0 * 0.7 + 7.0 * 0.3, 0.001));
        expect(newAvg, closeTo(4.2, 0.001));
      });

      test('EMA weight: old value dominates (0.7)', () {
        final newAvg = DecayCalculator.updateAvgGap(10.0, 1.0);
        expect(newAvg, closeTo(7.3, 0.001));
      });
    });
  });
}
