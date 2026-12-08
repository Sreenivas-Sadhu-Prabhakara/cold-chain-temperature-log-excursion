import 'package:coldchain_log/domain/analysis.dart';
import 'package:coldchain_log/domain/chain.dart';
import 'package:coldchain_log/domain/trip.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 8, 6);

/// A 2–8 °C pharma load read every 30 minutes; [at] gives each reading's
/// minute offset from opening (default: every 30 minutes).
Trip trip(
  List<int> temps, {
  List<int>? at,
  int tolerated = 0,
  Limits limits = const Limits(minTenths: 20, maxTenths: 80),
}) {
  var t = openTrip(
    id: 't',
    reference: 'INV-77',
    unit: 'Cold room 2',
    origin: '',
    destination: '',
    product: 'Vaccines',
    limits: limits,
    intervalMinutes: 30,
    toleratedMinutes: tolerated,
    now: t0,
  );
  for (var i = 0; i < temps.length; i++) {
    t = appendReading(
      t,
      tenths: temps[i],
      now: t0.add(Duration(minutes: at?[i] ?? 30 * (i + 1))),
    );
  }
  return t;
}

TripAnalysis run(Trip t, {DateTime? now}) =>
    analyse(t, now: now ?? t0.add(const Duration(days: 1)));

void main() {
  test('no readings', () {
    final a = run(trip([]));
    expect(a.verdict, Verdict.noReadings);
    expect(a.meanTenths, isNull);
    expect(a.mktTenths, isNull);
    expect(a.excursions, isEmpty);
  });

  test('all in range, on time: within limits', () {
    final a = run(
      closeTrip(
        trip([40, 45, 50, 80, 20]),
        now: t0.add(const Duration(minutes: 160)),
      ),
    );
    expect(a.verdict, Verdict.withinLimits);
    expect(a.minTenths, 20);
    expect(a.maxTenths, 80);
    expect(a.meanTenths, 47); // 235 / 5
    expect(a.withoutPhoto, 5);
    expect(a.withoutLocation, 5);
    expect(verdictLabel(a.verdict), 'WITHIN LIMITS');
  });

  test('one warm reading is a resolved excursion with a worst-case window', () {
    //  30: 5.0  60: 9.5  90: 5.0
    final a = run(trip([50, 95, 50]));
    expect(a.excursions, hasLength(1));
    final e = a.excursions.single;
    expect(e.side, Side.high);
    expect(e.firstSeq, 2);
    expect(e.lastSeq, 2);
    expect(e.peakTenths, 95);
    expect(e.resolved, isTrue);
    expect(e.mayHaveStartedAt, t0.add(const Duration(minutes: 30)));
    expect(e.endedAt, t0.add(const Duration(minutes: 90)));
    expect(e.endedInRange, isTrue);
    expect(e.worstCaseDuration, const Duration(minutes: 60));
    expect(e.observedDuration, const Duration(minutes: 30));
    expect(
      e.isBreach,
      isTrue,
      reason: 'tolerance 0: any excursion is a breach',
    );
    expect(a.verdict, Verdict.excursion);
  });

  test('tolerance: an excursion inside it is review, beyond it a breach', () {
    expect(run(trip([50, 95, 50], tolerated: 60)).verdict, Verdict.review);
    expect(run(trip([50, 95, 50], tolerated: 59)).verdict, Verdict.excursion);
  });

  test('an unresolved excursion is always a breach', () {
    final a = run(trip([50, 95, 110], tolerated: 600));
    final e = a.excursions.single;
    expect(e.resolved, isFalse);
    expect(e.lastSeq, 3);
    expect(e.peakTenths, 110);
    expect(e.worstCaseDuration, const Duration(minutes: 60));
    expect(e.isBreach, isTrue);
    expect(a.currentlyOut, isTrue);
  });

  test('starting out of range counts from the first reading', () {
    final e = run(trip([100, 90, 50])).excursions.single;
    expect(e.mayHaveStartedAt, e.firstOutAt);
    expect(e.worstCaseDuration, const Duration(minutes: 60));
    expect(e.readingCount, 2);
  });

  test('too cold is caught too, with the lowest reading as the peak', () {
    final e = run(trip([40, 10, -5, 30])).excursions.single;
    expect(e.side, Side.low);
    expect(e.peakTenths, -5);
  });

  test('a jump from too warm to too cold is two excursions', () {
    final a = run(trip([50, 95, 10, 50]));
    expect(a.excursions.map((e) => e.side), [Side.high, Side.low]);
    expect(a.excursions[1].mayHaveStartedAt, a.excursions[0].lastOutAt);
    expect(a.excursions[0].endedAt, a.excursions[1].firstOutAt);
    expect(a.excursions[0].endedInRange, isFalse);
    expect(a.excursions[1].endedInRange, isTrue);
  });

  test('separate excursions add up', () {
    final a = run(trip([50, 95, 50, 50, 90, 50]));
    expect(a.excursions, hasLength(2));
    expect(a.worstCaseOutOfRange, const Duration(minutes: 120));
    expect(a.breaches, hasLength(2));
  });

  test('frozen goods: only a ceiling', () {
    final a = run(
      trip([-200, -150, -250], limits: const Limits(maxTenths: -180)),
    );
    expect(a.excursions.single.side, Side.high);
    expect(a.excursions.single.peakTenths, -150);
  });

  group('missed readings', () {
    test('up to 1.5 intervals apart is on time', () {
      expect(allowedSpacing(30), const Duration(minutes: 45));
      expect(allowedSpacing(1), const Duration(minutes: 2));
      final a = run(trip([50, 50, 50], at: [30, 75, 120]));
      expect(a.gaps, isEmpty);
      expect(a.verdict, Verdict.withinLimits);
    });

    test('a longer gap is listed and needs review', () {
      final a = run(trip([50, 50, 50], at: [30, 76, 106]));
      expect(a.gaps, hasLength(1));
      expect(a.gaps.single.afterSeq, 1);
      expect(a.gaps.single.length, const Duration(minutes: 46));
      expect(a.verdict, Verdict.review);
    });

    test('closing long after the last reading is a gap', () {
      final a = run(
        closeTrip(trip([50]), now: t0.add(const Duration(hours: 3))),
      );
      expect(a.gaps.single.afterSeq, 1);
      expect(a.gaps.single.length, const Duration(minutes: 150));
    });
  });

  test('a clock set backwards is flagged, not counted as a gap', () {
    final a = run(trip([50, 50, 50], at: [30, 60, 40]));
    expect(a.clockIssues.single.seq, 3);
    expect(a.gaps, isEmpty);
    expect(a.verdict, Verdict.review);
  });

  group('reading due', () {
    test('an open trip with a late reading is overdue', () {
      final t = trip([50]); // last reading at +30, due at +60
      expect(
        run(t, now: t0.add(const Duration(minutes: 59))).overdueBy,
        isNull,
      );
      expect(
        run(t, now: t0.add(const Duration(minutes: 70))).overdueBy,
        const Duration(minutes: 10),
      );
    });

    test('a new trip is due one interval after opening', () {
      expect(
        run(trip([]), now: t0.add(const Duration(minutes: 31))).overdueBy,
        const Duration(minutes: 1),
      );
    });

    test('a closed trip is never overdue', () {
      expect(run(closeTrip(trip([50]), now: t0)).overdueBy, isNull);
    });
  });

  test('mean rounds half away from zero', () {
    final cold = const Limits(maxTenths: 0);
    expect(run(trip([-181, -184], limits: cold)).meanTenths, -183); // -182.5
    expect(
      run(trip([181, 184], limits: const Limits(maxTenths: 900))).meanTenths,
      183,
    );
    expect(run(trip([-181, -182], limits: cold)).meanTenths, -182); // -181.5
  });

  group('mean kinetic temperature', () {
    test('a constant temperature is its own MKT', () {
      expect(meanKineticTenths([50, 50, 50]), 50);
      expect(meanKineticTenths([-180]), -180);
    });

    test('MKT sits above the arithmetic mean when temperatures swing', () {
      // 2 °C and 8 °C average 5 °C, but warm hours do more harm.
      final mkt = meanKineticTenths([20, 80])!;
      expect(mkt, greaterThan(50));
      expect(mkt, 55); // 5.54 °C, computed independently
    });

    test('a known worked value: 20 °C and 30 °C', () {
      // Computed independently with ΔH/R = 10000 K: 26.26 °C.
      expect(meanKineticTenths([200, 300]), 263);
      expect(meanKineticTenths([250, 250, 250, 400]), 313); // 31.28 °C
    });

    test('a different activation energy changes the weighting', () {
      expect(
        meanKineticTenths([20, 80], activationEnergy: 40000)!,
        lessThan(meanKineticTenths([20, 80])!),
      );
    });
  });

  test('a tampered log is the verdict, whatever the readings say', () {
    final t = trip([50, 50]);
    final edited = Trip.fromJson(
      t.toJson()
        ..['readings'] = [for (final r in t.readings) (r.toJson()..['t'] = 40)],
    );
    expect(run(edited).verdict, Verdict.tampered);
  });
}
