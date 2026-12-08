import 'dart:convert';

import 'package:coldchain_log/domain/analysis.dart';
import 'package:coldchain_log/domain/certificate.dart';
import 'package:coldchain_log/domain/chain.dart';
import 'package:coldchain_log/domain/trip.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 8, 6);
const ist = Duration(hours: 5, minutes: 30);

Trip reeferTrip({bool close = true}) {
  var t = openTrip(
    id: 'trip-9',
    reference: 'LR-4412',
    unit: 'KA-01-AB-1234',
    origin: 'Bengaluru',
    destination: 'Mysuru',
    product: 'Ice cream, 40 cartons',
    limits: const Limits(maxTenths: -180),
    intervalMinutes: 30,
    toleratedMinutes: 0,
    now: t0,
  );
  final temps = [-210, -200, -150, -190, -205];
  for (var i = 0; i < temps.length; i++) {
    t = appendReading(
      t,
      tenths: temps[i],
      now: t0.add(Duration(minutes: 30 * (i + 1))),
      photoSha256: i == 3 ? null : photoFingerprint(utf8.encode('gauge $i')),
      geo: i == 4
          ? null
          : GeoFix(latE6: 12971599 - i * 10000, lonE6: 77594566, accuracyM: 9),
      note: i == 2 ? 'door opened for unloading at Maddur' : '',
    );
  }
  return close ? closeTrip(t, now: t0.add(const Duration(minutes: 160))) : t;
}

String certFor(Trip t) => certificate(
  analyse(t, now: t0.add(const Duration(hours: 3))),
  now: t0.add(const Duration(hours: 3)),
  offset: ist,
  issuer: 'Sri Lakshmi Cold Logistics',
);

void main() {
  test('a closed trip certificate states the verdict and the excursion', () {
    final text = certFor(reeferTrip());
    expect(text, startsWith('COLD-CHAIN TEMPERATURE CERTIFICATE\n'));
    expect(text, isNot(contains('PROVISIONAL')));
    expect(text, contains('Not issued or endorsed by any authority.'));
    expect(text, contains('Issued by           : Sri Lakshmi Cold Logistics'));
    expect(text, contains('Route               : Bengaluru → Mysuru'));
    expect(text, contains('Required range      : at or below -18.0 °C'));
    expect(text, contains('VERDICT             : EXCURSION'));
    expect(text, contains('Readings            : 5'));
    expect(
      text,
      contains('Min / mean / max    : -21.0 °C / -19.1 °C / -15.0 °C'),
    );
    expect(text, contains('Gauge photos        : 4 of 5'));
    expect(text, contains('Location fixes      : 4 of 5'));
    expect(text, contains('EXCURSIONS (1)'));
    expect(text, contains('TOO WARM, readings #3–#3, peak -15.0 °C'));
    expect(text, contains('back in range 2026-12-08 13:30 +05:30'));
    expect(
      text,
      contains('up to 1 h 00 min out of range (observed 30 min) — BREACH'),
    );
    expect(text, contains('!! #  3  2026-12-08 13:00 +05:30'));
    expect(text, contains('“door opened for unloading at Maddur”'));
    expect(text, contains('Hash chain          : verified on this device'));
    expect(text, contains(reeferTrip().sealHash!));
  });

  test('an open trip certificate is marked provisional', () {
    final text = certFor(reeferTrip(close: false));
    expect(text, contains('PROVISIONAL'));
    expect(text, contains('Seal hash           : not sealed (trip open)'));
    expect(text, contains('Closed              : not yet'));
  });

  test('the certificate carries a digest of itself', () {
    final text = certFor(reeferTrip());
    expect(certificateDigestMatches(text), isTrue);
    final edited = text.replaceFirst(
      'VERDICT             : EXCURSION',
      'VERDICT             : WITHIN LIMITS',
    );
    expect(edited, isNot(text));
    expect(certificateDigestMatches(edited), isFalse);
    expect(certificateDigestMatches('no digest here'), isFalse);
  });

  test('the certificate is deterministic for the same log and clock', () {
    expect(certFor(reeferTrip()), certFor(reeferTrip()));
  });

  test('a tampered log says so on the certificate', () {
    final t = reeferTrip();
    final json = t.toJson();
    (json['readings']! as List<Map<String, Object?>>)[2]['t'] = -190;
    final text = certFor(Trip.fromJson(json));
    expect(text, contains('VERDICT             : LOG DOES NOT VERIFY'));
    expect(text, contains('Hash chain          : FAILED'));
    expect(text, contains('  - Reading 3 does not match its hash.'));
  });

  test('missed readings and tolerated excursions are listed', () {
    var t = openTrip(
      id: 'cr',
      reference: 'Batch 12',
      unit: 'Cold room A',
      origin: '',
      destination: '',
      product: '',
      limits: const Limits(minTenths: 20, maxTenths: 80),
      intervalMinutes: 60,
      toleratedMinutes: 120,
      now: t0,
    );
    for (final (m, temp) in [(60, 50), (120, 85), (180, 50), (360, 60)]) {
      t = appendReading(
        t,
        tenths: temp,
        now: t0.add(Duration(minutes: m)),
      );
    }
    final text = certFor(t);
    expect(text, contains('VERDICT             : REVIEW'));
    expect(text, contains('— within tolerance'));
    expect(text, contains('MISSED READINGS (1)'));
    expect(text, contains('after #3: 3 h 00 min with no reading'));
    expect(text, isNot(contains('Route')));
  });

  group('CSV', () {
    test('one row per reading with every hashed field', () {
      final csv = readingsCsv(reeferTrip()).trim().split('\n');
      expect(csv, hasLength(6));
      expect(
        csv.first,
        'trip_id,reference,seq,at_utc,temp_c,temp_tenths,in_range,'
        'photo_sha256,lat_e6,lon_e6,accuracy_m,note,hash',
      );
      final third = csv[3].split(',');
      expect(third.sublist(0, 7), [
        'trip-9',
        'LR-4412',
        '3',
        '2026-12-08T07:30:00Z',
        '-15.0',
        '-150',
        'no',
      ]);
      expect(third[8], '12951599');
      expect(third.last, reeferTrip().readings[2].hash);
      expect(csv[5].split(',')[8], '', reason: 'no location on reading 5');
    });

    test('the CSV is enough to recompute the chain', () {
      final t = reeferTrip();
      final rows = readingsCsv(t).trim().split('\n').skip(1);
      var prev = t.headerHash;
      for (final row in rows) {
        final c = row.split(',');
        final line = readingLine(
          tripId: c[0],
          seq: int.parse(c[2]),
          at: DateTime.parse(c[3]),
          tenths: int.parse(c[5]),
          photoSha256: c[7].isEmpty ? null : c[7],
          geo: c[8].isEmpty
              ? null
              : GeoFix(
                  latE6: int.parse(c[8]),
                  lonE6: int.parse(c[9]),
                  accuracyM: int.parse(c[10]),
                ),
          note: c[11],
          prev: prev,
        );
        expect(sha256Hex(line), c[12]);
        prev = c[12];
      }
      expect(prev, t.headHash);
    });

    test('notes are quoted and cannot become spreadsheet formulas', () {
      var t = openTrip(
        id: 'x',
        reference: 'R',
        unit: '',
        origin: '',
        destination: '',
        product: '',
        limits: const Limits(maxTenths: 80),
        intervalMinutes: 30,
        toleratedMinutes: 0,
        now: t0,
      );
      t = appendReading(t, tenths: 40, now: t0, note: '=HYPERLINK("x")');
      t = appendReading(t, tenths: 40, now: t0, note: 'ok, "fine"');
      final rows = readingsCsv(t).trim().split('\n');
      expect(rows[1], contains('"\'=HYPERLINK(""x"")"'));
      expect(rows[2], contains('"ok, ""fine"""'));
    });
  });
}
