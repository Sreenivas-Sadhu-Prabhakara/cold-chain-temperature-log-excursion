import 'dart:convert';
import 'dart:io';

import 'package:coldchain_log/data/evidence.dart';
import 'package:coldchain_log/data/log_repository.dart';
import 'package:coldchain_log/data/log_store.dart';
import 'package:coldchain_log/domain/analysis.dart';
import 'package:coldchain_log/domain/chain.dart';
import 'package:coldchain_log/domain/trip.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scratch files go in the project's own .tmp/, never a shared temp dir.
Directory scratch(String name) {
  final d = Directory(
    '.tmp/test-$name-${DateTime.now().microsecondsSinceEpoch}',
  )..createSync(recursive: true);
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

class Clock {
  DateTime t = DateTime.utc(2026, 12, 8, 6);
  DateTime call() => t;
  void advance(int minutes) => t = t.add(Duration(minutes: minutes));
}

Future<Trip> openPharma(LogStore s) => s.openTrip(
  reference: 'INV-77',
  unit: 'Cold room 2',
  origin: '',
  destination: '',
  product: 'Vaccines',
  limits: const Limits(minTenths: 20, maxTenths: 80),
  intervalMinutes: 30,
  toleratedMinutes: 0,
);

void main() {
  group('LogRepository', () {
    test('saves and loads the same log', () async {
      final dir = scratch('roundtrip');
      final file = File('${dir.path}/${LogRepository.fileName}');
      final clock = Clock();
      final store = LogStore(LogRepository(file), clock: clock.call);
      final trip = await openPharma(store);
      clock.advance(30);
      await store.logReading(
        trip.id,
        tenths: 45,
        photo: CapturedPhoto(sha256: 'ab' * 32, path: '/x/ab.jpg'),
        geo: const GeoFix(latE6: 14599512, lonE6: 120984222, accuracyM: 6),
        note: 'first',
      );
      await store.setIssuer('  Mabuhay Cold Storage  ');
      expect(store.saveError, isNull);
      expect(file.existsSync(), isTrue);
      expect(File('${file.path}.tmp').existsSync(), isFalse);

      final reopened = LogStore(LogRepository(file));
      expect(reopened.loadWarning, isNull);
      expect(reopened.book.issuer, 'Mabuhay Cold Storage');
      final back = reopened.book.byId(trip.id)!;
      expect(back.readings.single.note, 'first');
      expect(back.readings.single.photoPath, '/x/ab.jpg');
      expect(verifyTrip(back).intact, isTrue);
    });

    test('a missing file is an empty log, not an error', () {
      final dir = scratch('missing');
      final r = LogRepository(File('${dir.path}/nope.json')).load();
      expect(r.book.trips, isEmpty);
      expect(r.warning, isNull);
    });

    test('an unreadable file is kept aside, never overwritten', () async {
      final dir = scratch('corrupt');
      final file = File('${dir.path}/${LogRepository.fileName}')
        ..writeAsStringSync('{"format": 1, "trips": [{"id": ');
      final store = LogStore(LogRepository(file));
      expect(store.book.trips, isEmpty);
      expect(store.loadWarning, contains('kept aside'));
      final aside = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.contains('.unreadable-'))
          .single;
      expect(aside.readAsStringSync(), '{"format": 1, "trips": [{"id": ');
      // A new save starts a fresh file and leaves the old one alone.
      await openPharma(store);
      expect(aside.existsSync(), isTrue);
      expect(jsonDecode(file.readAsStringSync()), containsPair('format', 1));
    });

    test('memory-only storage reports that it keeps nothing', () async {
      final store = LogStore(LogRepository.memory());
      expect(store.isPersistent, isFalse);
      await openPharma(store);
      expect(store.saveError, contains('would not store'));
    });
  });

  group('LogStore', () {
    test('stamps readings with its clock and refuses after closing', () async {
      final clock = Clock();
      final store = LogStore(LogRepository.memory(), clock: clock.call);
      final trip = await openPharma(store);
      clock.advance(30);
      await store.logReading(trip.id, tenths: 50);
      clock.advance(30);
      await store.logReading(trip.id, tenths: 95);
      var t = store.book.byId(trip.id)!;
      expect(t.readings.map((r) => r.at.minute), [30, 0]);
      expect(analyse(t, now: clock()).currentlyOut, isTrue);

      clock.advance(10);
      await store.closeTrip(trip.id);
      t = store.book.byId(trip.id)!;
      expect(t.isClosed, isTrue);
      expect(await store.logReading(trip.id, tenths: 50), isNull);
      expect(store.book.byId(trip.id)!.readings, hasLength(2));
      expect(await store.logReading('no-such-trip', tenths: 50), isNull);
    });

    test('overdue follows the clock', () async {
      final clock = Clock();
      final store = LogStore(LogRepository.memory(), clock: clock.call);
      final trip = await openPharma(store);
      clock.advance(45);
      final a = analyse(store.book.byId(trip.id)!, now: store.now());
      expect(a.overdueBy, const Duration(minutes: 15));
    });

    test('new trips get distinct ids and appear first', () async {
      final store = LogStore(LogRepository.memory());
      final a = await openPharma(store);
      final b = await openPharma(store);
      expect(a.id, isNot(b.id));
      expect(store.book.trips.first.id, b.id);
    });
  });

  test('NoEvidence explains itself', () async {
    const e = NoEvidence();
    expect(e.locate(), throwsA(isA<EvidenceUnavailable>()));
    expect(e.takeGaugePhoto(), throwsA(isA<EvidenceUnavailable>()));
  });
}
