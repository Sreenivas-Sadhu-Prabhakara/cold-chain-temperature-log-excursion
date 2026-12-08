import 'dart:convert';

import 'package:coldchain_log/domain/chain.dart';
import 'package:coldchain_log/domain/trip.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 8, 6);

Trip sampleTrip() => openTrip(
  id: 'trip-1',
  reference: 'LR-4412',
  unit: 'KA-01-AB-1234',
  origin: 'Bengaluru',
  destination: 'Mysuru',
  product: 'Ice cream',
  limits: const Limits(maxTenths: -180),
  intervalMinutes: 30,
  toleratedMinutes: 0,
  now: t0,
);

Trip withReadings(List<int> temps, {int stepMinutes = 30}) {
  var trip = sampleTrip();
  for (var i = 0; i < temps.length; i++) {
    trip = appendReading(
      trip,
      tenths: temps[i],
      now: t0.add(Duration(minutes: stepMinutes * (i + 1))),
      photoSha256: photoFingerprint(utf8.encode('photo $i')),
      geo: const GeoFix(latE6: 12971599, lonE6: 77594566, accuracyM: 8),
      note: i == 0 ? 'door | sealed' : '',
    );
  }
  return trip;
}

/// Simulates someone editing the stored file: round-trip through JSON and
/// change one field.
Trip tamper(Trip trip, void Function(Map<String, Object?> json) edit) {
  final json = jsonDecode(jsonEncode(trip.toJson())) as Map<String, Object?>;
  edit(json);
  return Trip.fromJson(json);
}

void main() {
  test('the canonical line format is fixed (documented in the README)', () {
    final line = readingLine(
      tripId: 'trip-1',
      seq: 3,
      at: DateTime.utc(2026, 12, 8, 7, 30),
      tenths: -185,
      photoSha256: null,
      geo: const GeoFix(latE6: 14599512, lonE6: 120984222, accuracyM: 12),
      note: 'a|b',
      prev: 'abc',
    );
    expect(
      line,
      r'cc1:reading|trip=trip-1|seq=3|at=2026-12-08T07:30:00Z|t=-185'
      r'|photo=-|geo=14599512,120984222,12|note=a\|b|prev=abc',
    );
  });

  test('sha256Hex matches the standard test vector', () {
    expect(
      sha256Hex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });

  test('a fresh log verifies, open and closed', () {
    final trip = withReadings([-200, -195, -190]);
    expect(trip.readings.map((r) => r.seq), [1, 2, 3]);
    expect(trip.readings[1].hash, isNot(trip.readings[0].hash));
    expect(verifyTrip(trip).intact, isTrue);

    final closed = closeTrip(trip, now: t0.add(const Duration(hours: 2)));
    expect(closed.isClosed, isTrue);
    expect(closed.sealHash, hasLength(64));
    expect(verifyTrip(closed).intact, isTrue);
    expect(closeTrip(closed, now: t0), same(closed));
  });

  test('a closed trip refuses new readings', () {
    final closed = closeTrip(withReadings([-200]), now: t0);
    expect(
      () => appendReading(closed, tenths: -190, now: t0),
      throwsStateError,
    );
  });

  test('the stored log survives a JSON round trip unchanged', () {
    final trip = closeTrip(withReadings([-200, -150]), now: t0);
    final back = Trip.fromJson(
      jsonDecode(jsonEncode(trip.toJson())) as Map<String, Object?>,
    );
    expect(jsonEncode(back.toJson()), jsonEncode(trip.toJson()));
    expect(verifyTrip(back).intact, isTrue);
  });

  group('tampering is detected', () {
    final trip = closeTrip(
      withReadings([-200, -150, -190]),
      now: t0.add(const Duration(hours: 2)),
    );

    test('a warm reading rewritten as cold', () {
      final edited = tamper(trip, (j) {
        ((j['readings']! as List)[1] as Map)['t'] = -200;
      });
      final check = verifyTrip(edited);
      expect(check.intact, isFalse);
      expect(check.problems, contains('Reading 2 does not match its hash.'));
    });

    test('a reading removed', () {
      final edited = tamper(trip, (j) => (j['readings']! as List).removeAt(1));
      final check = verifyTrip(edited);
      expect(check.intact, isFalse);
      expect(check.problems.first, 'Reading 2 is missing or out of order.');
    });

    test('limits loosened after the fact', () {
      final edited = tamper(
        trip,
        (j) => j['limits'] = {'min': null, 'max': -100},
      );
      expect(
        verifyTrip(edited).problems,
        contains('Trip details (limits, route or times) were changed.'),
      );
    });

    test('a timestamp moved', () {
      final edited = tamper(trip, (j) {
        ((j['readings']! as List)[0] as Map)['at'] = '2026-12-08T06:31:00Z';
      });
      expect(verifyTrip(edited).intact, isFalse);
    });

    test('a photo swapped', () {
      final edited = tamper(trip, (j) {
        ((j['readings']! as List)[2] as Map)['photo_sha256'] = photoFingerprint(
          utf8.encode('another photo'),
        );
      });
      expect(verifyTrip(edited).intact, isFalse);
    });

    test('a reading appended after sealing', () {
      final edited = tamper(trip, (j) {
        final rs = j['readings']! as List;
        final copy = Map<String, Object?>.from(rs.last as Map)..['seq'] = 4;
        rs.add(copy);
      });
      expect(
        verifyTrip(edited).problems,
        contains('The closing seal does not match the readings.'),
      );
    });

    test('rehashing everything changes the head a certificate printed', () {
      // An editor who recomputes every hash produces a log that verifies on
      // its own, but its last hash no longer matches the one on the
      // certificate already handed over.
      var forged = sampleTrip();
      for (final (i, r) in trip.readings.indexed) {
        forged = appendReading(
          forged,
          tenths: i == 1 ? -200 : r.tenths,
          now: r.at,
          photoSha256: r.photoSha256,
          geo: r.geo,
          note: r.note,
        );
      }
      expect(verifyTrip(forged).intact, isTrue);
      expect(forged.headHash, isNot(trip.headHash));
    });
  });

  test('a note cannot forge another field', () {
    final a = appendReading(
      sampleTrip(),
      tenths: -200,
      now: t0,
      note: 'x|t=-250',
    );
    final line = readingLine(
      tripId: a.id,
      seq: 1,
      at: a.readings.single.at,
      tenths: -200,
      photoSha256: null,
      geo: null,
      note: 'x|t=-250',
      prev: a.headerHash,
    );
    expect(line, contains(r'note=x\|t=-250'));
    expect('|'.allMatches(line.replaceAll(r'\|', '')).length, 8);
  });

  test('photo fingerprints check the bytes', () {
    final bytes = utf8.encode('jpeg bytes');
    final fp = photoFingerprint(bytes);
    expect(photoMatches(bytes, fp), isTrue);
    expect(photoMatches(utf8.encode('jpeg bytez'), fp), isFalse);
  });

  group('openTrip validates', () {
    Trip open({
      String reference = 'R',
      Limits limits = const Limits(maxTenths: 80),
      int interval = 30,
      int tolerated = 0,
    }) => openTrip(
      id: 'x',
      reference: reference,
      unit: '',
      origin: '',
      destination: '',
      product: '',
      limits: limits,
      intervalMinutes: interval,
      toleratedMinutes: tolerated,
      now: t0,
    );

    test(
      'reference required',
      () => expect(() => open(reference: ' '), throwsArgumentError),
    );
    test('min below max', () {
      expect(
        () => open(limits: const Limits(minTenths: 80, maxTenths: 20)),
        throwsArgumentError,
      );
    });
    test('interval in range', () {
      expect(() => open(interval: 0), throwsArgumentError);
      expect(() => open(interval: 24 * 60 + 1), throwsArgumentError);
    });
    test(
      'tolerance not negative',
      () => expect(() => open(tolerated: -1), throwsArgumentError),
    );
  });

  group('LogBook', () {
    test('rejects foreign or future formats', () {
      expect(() => LogBook.fromJson({'format': 2}), throwsFormatException);
      expect(() => LogBook.fromJson('nope'), throwsFormatException);
      expect(
        () => LogBook.fromJson({
          'format': 1,
          'trips': [
            {'id': 3},
          ],
        }),
        throwsFormatException,
      );
    });

    test('withTrip replaces by id and adds new trips first', () {
      final a = sampleTrip();
      final book = LogBook.empty.withTrip(a);
      final updated = book.withTrip(appendReading(a, tenths: -200, now: t0));
      expect(updated.trips, hasLength(1));
      expect(updated.byId('trip-1')!.readings, hasLength(1));
      final b = openTrip(
        id: 'trip-2',
        reference: 'R2',
        unit: '',
        origin: '',
        destination: '',
        product: '',
        limits: const Limits(maxTenths: 80),
        intervalMinutes: 15,
        toleratedMinutes: 0,
        now: t0,
      );
      expect(updated.withTrip(b).trips.first.id, 'trip-2');
    });
  });

  test('limits describe themselves and are inclusive', () {
    const pharma = Limits(minTenths: 20, maxTenths: 80);
    expect(pharma.describe(), '2.0 °C to 8.0 °C');
    expect(pharma.contains(20), isTrue);
    expect(pharma.contains(80), isTrue);
    expect(pharma.contains(81), isFalse);
    expect(pharma.contains(19), isFalse);
    expect(const Limits(maxTenths: -180).describe(), 'at or below -18.0 °C');
    expect(const Limits(minTenths: 150).describe(), 'at or above 15.0 °C');
    expect(
      const GeoFix(latE6: -1234567, lonE6: 120000001, accuracyM: 5).describe(),
      '-1.234567,120.000001 ±5 m',
    );
    expect(
      GeoFix.fromDegrees(14.5995124, 120.9842195, 7.6).canonical,
      '14599512,120984220,8',
    );
  });
}
