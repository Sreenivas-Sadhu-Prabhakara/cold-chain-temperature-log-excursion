import 'dart:math' as math;

import 'chain.dart';
import 'trip.dart';

/// Which side of the band an excursion went.
enum Side { high, low }

/// A run of consecutive out-of-range readings on the same side.
class Excursion {
  const Excursion({
    required this.side,
    required this.firstSeq,
    required this.lastSeq,
    required this.firstOutAt,
    required this.lastOutAt,
    required this.mayHaveStartedAt,
    required this.endedAt,
    required this.endedInRange,
    required this.peakTenths,
    required this.toleratedMinutes,
  });

  final Side side;
  final int firstSeq;
  final int lastSeq;

  /// The first reading that was out of range.
  final DateTime firstOutAt;
  final DateTime lastOutAt;

  /// The last in-range reading before it — the excursion may have begun any
  /// time after this. Equal to [firstOutAt] if the trip started out of range.
  final DateTime mayHaveStartedAt;

  /// The first reading after it that is not on the same side, or null if
  /// the log ends out of range.
  final DateTime? endedAt;

  /// Whether that reading was back in range — false when the load went
  /// straight from too warm to too cold (or the reverse).
  final bool endedInRange;

  /// The worst reading: highest for [Side.high], lowest for [Side.low].
  final int peakTenths;
  final int toleratedMinutes;

  int get readingCount => lastSeq - firstSeq + 1;
  bool get resolved => endedAt != null;

  /// The longest the load can have been out of range, judged from the log:
  /// from the last good reading before to the first reading after (or the
  /// last reading, if it never ended). A log cannot show the shorter
  /// figure, so a certificate must not claim it.
  Duration get worstCaseDuration =>
      (endedAt ?? lastOutAt).difference(mayHaveStartedAt);

  /// From the first bad reading to the first good one (or the last bad one).
  Duration get observedDuration =>
      (endedAt ?? lastOutAt).difference(firstOutAt);

  /// An excursion longer than the tolerance, or one that never ended, is a
  /// breach. (A warm spell that ended by going too cold is judged on its own
  /// length; the cold spell is a separate excursion.) With a tolerance of 0 every excursion is a breach.
  bool get isBreach =>
      !resolved ||
      toleratedMinutes == 0 ||
      worstCaseDuration > Duration(minutes: toleratedMinutes);
}

/// Two consecutive readings further apart than the interval allows.
class LogGap {
  const LogGap({required this.afterSeq, required this.from, required this.to});
  final int afterSeq;
  final DateTime from;
  final DateTime to;
  Duration get length => to.difference(from);
}

/// A reading stamped earlier than the one before it — the phone clock was
/// changed.
class ClockIssue {
  const ClockIssue({required this.seq, required this.at, required this.prevAt});
  final int seq;
  final DateTime at;
  final DateTime prevAt;
}

enum Verdict {
  /// No readings at all.
  noReadings,

  /// Every reading in range, on time, chain intact.
  withinLimits,

  /// No breach, but something a reviewer must look at: a tolerated excursion,
  /// a missed reading, a clock change.
  review,

  /// At least one excursion beyond tolerance.
  excursion,

  /// The stored log no longer matches its own hashes.
  tampered,
}

String verdictLabel(Verdict v) => switch (v) {
  Verdict.noReadings => 'NO READINGS',
  Verdict.withinLimits => 'WITHIN LIMITS',
  Verdict.review => 'REVIEW',
  Verdict.excursion => 'EXCURSION',
  Verdict.tampered => 'LOG DOES NOT VERIFY',
};

/// The activation energy USP uses as a default for mean kinetic temperature,
/// in J/mol. A product-specific value may differ — check current guidance.
const double defaultActivationEnergy = 83144;

/// The gas constant, J/(mol·K).
const double gasConstant = 8.3144;

/// Mean kinetic temperature (ICH Q1A(R2) term) of the readings, in tenths of
/// a degree Celsius, rounded. Null with no readings.
///
/// MKT = (ΔH/R) / −ln( (1/n) Σ e^(−ΔH / (R·Tᵢ)) ), Tᵢ in kelvin.
///
/// The formula weights each reading equally, so it assumes the readings are
/// evenly spaced. Gaps in the log bias it; the certificate lists them.
int? meanKineticTenths(
  List<int> tenths, {
  double activationEnergy = defaultActivationEnergy,
}) {
  if (tenths.isEmpty) return null;
  final k = activationEnergy / gasConstant;
  var sum = 0.0;
  for (final t in tenths) {
    sum += math.exp(-k / (t / 10 + 273.15));
  }
  final kelvin = k / -math.log(sum / tenths.length);
  return ((kelvin - 273.15) * 10).round();
}

/// Everything a certificate or the trip screen says about one trip.
class TripAnalysis {
  const TripAnalysis({
    required this.trip,
    required this.chain,
    required this.excursions,
    required this.gaps,
    required this.clockIssues,
    required this.minTenths,
    required this.maxTenths,
    required this.meanTenths,
    required this.mktTenths,
    required this.withoutPhoto,
    required this.withoutLocation,
    required this.overdueBy,
  });

  final Trip trip;
  final ChainCheck chain;
  final List<Excursion> excursions;
  final List<LogGap> gaps;
  final List<ClockIssue> clockIssues;
  final int? minTenths;
  final int? maxTenths;

  /// Arithmetic mean, rounded half away from zero to a tenth.
  final int? meanTenths;
  final int? mktTenths;
  final int withoutPhoto;
  final int withoutLocation;

  /// On an open trip: how late the next reading is, or null if not late.
  final Duration? overdueBy;

  int get readingCount => trip.readings.length;
  List<Excursion> get breaches => [
    for (final e in excursions)
      if (e.isBreach) e,
  ];

  /// Sum of worst-case excursion durations.
  Duration get worstCaseOutOfRange =>
      excursions.fold(Duration.zero, (sum, e) => sum + e.worstCaseDuration);

  /// True if the latest reading is out of range — the operator must act now.
  bool get currentlyOut =>
      trip.readings.isNotEmpty &&
      !trip.limits.contains(trip.readings.last.tenths);

  Verdict get verdict {
    if (!chain.intact) return Verdict.tampered;
    if (trip.readings.isEmpty) return Verdict.noReadings;
    if (breaches.isNotEmpty) return Verdict.excursion;
    if (excursions.isNotEmpty || gaps.isNotEmpty || clockIssues.isNotEmpty) {
      return Verdict.review;
    }
    return Verdict.withinLimits;
  }
}

/// A missed reading is one that arrives more than half an interval late
/// (never less than one minute), so a 30-minute log tolerates 45 minutes
/// between readings.
Duration allowedSpacing(int intervalMinutes) =>
    Duration(minutes: intervalMinutes + math.max(1, intervalMinutes ~/ 2));

/// Analyses a trip. [now] is used only for an open trip's "reading overdue".
TripAnalysis analyse(Trip trip, {required DateTime now}) {
  final rs = trip.readings;
  final limits = trip.limits;

  final excursions = <Excursion>[];
  int? runStart;
  Side? runSide;

  void endRun(int endExclusive) {
    final first = rs[runStart!];
    final last = rs[endExclusive - 1];
    final run = rs.sublist(runStart!, endExclusive).map((r) => r.tenths);
    excursions.add(
      Excursion(
        side: runSide!,
        firstSeq: first.seq,
        lastSeq: last.seq,
        firstOutAt: first.at,
        lastOutAt: last.at,
        mayHaveStartedAt: runStart! == 0 ? first.at : rs[runStart! - 1].at,
        endedAt: endExclusive < rs.length ? rs[endExclusive].at : null,
        endedInRange:
            endExclusive < rs.length &&
            limits.contains(rs[endExclusive].tenths),
        peakTenths: runSide == Side.high
            ? run.reduce(math.max)
            : run.reduce(math.min),
        toleratedMinutes: trip.toleratedMinutes,
      ),
    );
    runStart = null;
    runSide = null;
  }

  for (var i = 0; i < rs.length; i++) {
    final t = rs[i].tenths;
    final side = limits.isHigh(t)
        ? Side.high
        : limits.isLow(t)
        ? Side.low
        : null;
    if (runStart != null && side != runSide) {
      // A jump straight from too hot to too cold is two excursions, and the
      // second one began right after the last hot reading.
      endRun(i);
    }
    if (side != null && runStart == null) {
      runStart = i;
      runSide = side;
    }
  }
  if (runStart != null) endRun(rs.length);

  final spacing = allowedSpacing(trip.intervalMinutes);
  final gaps = <LogGap>[];
  final clock = <ClockIssue>[];
  for (var i = 1; i < rs.length; i++) {
    final d = rs[i].at.difference(rs[i - 1].at);
    if (d.isNegative) {
      clock.add(ClockIssue(seq: rs[i].seq, at: rs[i].at, prevAt: rs[i - 1].at));
    } else if (d > spacing) {
      gaps.add(
        LogGap(afterSeq: rs[i - 1].seq, from: rs[i - 1].at, to: rs[i].at),
      );
    }
  }
  // A closed trip whose last reading came long before closing also missed
  // readings at the end.
  if (trip.isClosed && rs.isNotEmpty) {
    final tail = trip.closedAt!.difference(rs.last.at);
    if (tail > spacing) {
      gaps.add(
        LogGap(afterSeq: rs.last.seq, from: rs.last.at, to: trip.closedAt!),
      );
    }
  }

  Duration? overdueBy;
  if (!trip.isClosed) {
    final since = rs.isEmpty ? trip.createdAt : rs.last.at;
    final late =
        now.toUtc().difference(since) - Duration(minutes: trip.intervalMinutes);
    if (late > Duration.zero) overdueBy = late;
  }

  final temps = [for (final r in rs) r.tenths];
  int? mean;
  if (temps.isNotEmpty) {
    final sum = temps.fold<int>(0, (a, b) => a + b);
    // Integer rounding half away from zero, so -18.25 → -18.3 like 18.25 → 18.3.
    final n = temps.length;
    mean = sum >= 0 ? (2 * sum + n) ~/ (2 * n) : -((-2 * sum + n) ~/ (2 * n));
  }

  return TripAnalysis(
    trip: trip,
    chain: verifyTrip(trip),
    excursions: excursions,
    gaps: gaps,
    clockIssues: clock,
    minTenths: temps.isEmpty ? null : temps.reduce(math.min),
    maxTenths: temps.isEmpty ? null : temps.reduce(math.max),
    meanTenths: mean,
    mktTenths: meanKineticTenths(temps),
    withoutPhoto: rs.where((r) => r.photoSha256 == null).length,
    withoutLocation: rs.where((r) => r.geo == null).length,
    overdueBy: overdueBy,
  );
}
