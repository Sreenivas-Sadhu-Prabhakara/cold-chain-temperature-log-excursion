import 'package:coldchain_log/data/evidence.dart';
import 'package:coldchain_log/data/log_repository.dart';
import 'package:coldchain_log/data/log_store.dart';
import 'package:coldchain_log/domain/trip.dart';
import 'package:coldchain_log/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A phone with location but no camera, so no image needs decoding.
class FakeEvidence implements EvidenceSource {
  @override
  Future<CapturedPhoto?> takeGaugePhoto() async =>
      throw const EvidenceUnavailable('No camera in the test.');
  @override
  Future<GeoFix> locate() async =>
      const GeoFix(latE6: 12971599, lonE6: 77594566, accuracyM: 8);
}

class Clock {
  DateTime t = DateTime.utc(2026, 12, 8, 6);
  DateTime call() => t;
}

Future<(LogStore, Clock)> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final clock = Clock();
  final store = LogStore(LogRepository.memory(), clock: clock.call);
  await tester.pumpWidget(ColdChainApp(store: store, evidence: FakeEvidence()));
  await tester.pumpAndSettle();
  return (store, clock);
}

Finder field(String label) => find.widgetWithText(TextField, label);

Future<void> openPharmaTrip(WidgetTester tester) async {
  await tester.tap(find.text('New trip'));
  await tester.pumpAndSettle();
  await tester.enterText(field('Trip / shipment reference *'), 'INV-77');
  await tester.tap(find.text('Start from'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Pharma refrigerated (2–8 °C)').last);
  await tester.pumpAndSettle();
  final open = find.widgetWithText(FilledButton, 'Open trip');
  await tester.ensureVisible(open);
  await tester.tap(open);
  await tester.pumpAndSettle();
}

Future<void> logReading(WidgetTester tester, String temp) async {
  await tester.tap(find.text('Log temperature'));
  await tester.pumpAndSettle();
  await tester.enterText(field('Temperature on the gauge (°C)'), temp);
  await tester.pumpAndSettle();
  final save = find.widgetWithText(FilledButton, 'Save reading');
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty log invites the first trip', (tester) async {
    await pumpApp(tester);
    expect(find.text('Cold-chain log'), findsOneWidget);
    expect(find.text('No trips yet'), findsOneWidget);
    expect(find.text('New trip'), findsOneWidget);
    expect(
      find.textContaining('This phone gave the app no storage'),
      findsOneWidget,
    );
  });

  testWidgets('a trip cannot open without a reference and a band', (
    tester,
  ) async {
    final (store, _) = await pumpApp(tester);
    await tester.tap(find.text('New trip'));
    await tester.pumpAndSettle();

    final open = find.widgetWithText(FilledButton, 'Open trip');
    expect(tester.widget<FilledButton>(open).onPressed, isNull);
    expect(find.text('Add the trip or shipment reference.'), findsOneWidget);

    await tester.enterText(field('Trip / shipment reference *'), 'LR-1');
    await tester.pumpAndSettle();
    expect(
      find.text('Set at least one limit, or pick a profile.'),
      findsOneWidget,
    );

    await tester.enterText(field('Lowest °C'), '8');
    await tester.enterText(field('Highest °C'), '2');
    await tester.pumpAndSettle();
    expect(
      find.text('The lowest temperature must be below the highest.'),
      findsOneWidget,
    );

    await tester.enterText(field('Lowest °C'), '-180');
    await tester.pumpAndSettle();
    expect(find.text('Write it like -18 or 4.5'), findsOneWidget);
    expect(tester.widget<FilledButton>(open).onPressed, isNull);
    expect(store.book.trips, isEmpty);
  });

  testWidgets('log, flag an excursion, close, and certify', (tester) async {
    final (store, clock) = await pumpApp(tester);
    await openPharmaTrip(tester);

    expect(store.book.trips.single.limits.describe(), '2.0 °C to 8.0 °C');
    expect(find.text('INV-77'), findsOneWidget);
    expect(
      find.text('No readings yet. Log the first one now.'),
      findsOneWidget,
    );

    // An in-range reading.
    clock.t = clock.t.add(const Duration(minutes: 30));
    await logReading(tester, '4.5');
    expect(find.text('4.5 °C'), findsWidgets);
    expect(find.textContaining('EXCURSION —'), findsNothing);
    final first = store.book.trips.single.readings.single;
    expect(first.tenths, 45);
    expect(first.geo!.latE6, 12971599);

    // The reading screen warns before an out-of-range save.
    clock.t = clock.t.add(const Duration(minutes: 30));
    await tester.tap(find.text('Log temperature'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Temperature on the gauge (°C)'), '9.5');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('OUT OF RANGE — this will be logged'),
      findsOneWidget,
    );
    // No camera: the operator is told, and can still save.
    await tester.tap(find.text('Photo of the gauge'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No camera in the test.'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Save reading');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('EXCURSION — the last reading is outside'),
      findsOneWidget,
    );
    expect(find.text('OUT OF RANGE'), findsOneWidget);
    expect(find.text('Too warm, peak 9.5 °C'), findsOneWidget);
    expect(find.text('BREACH'), findsOneWidget);

    // Back in range, then close and seal.
    clock.t = clock.t.add(const Duration(minutes: 30));
    await logReading(tester, '5');
    expect(find.textContaining('EXCURSION —'), findsNothing);

    await tester.tap(find.text('Close trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close and seal'));
    await tester.pumpAndSettle();
    expect(store.book.trips.single.isClosed, isTrue);
    expect(find.text('Log temperature'), findsNothing);
    expect(find.textContaining('Closed and sealed'), findsOneWidget);

    await tester.tap(find.byTooltip('Certificate'));
    await tester.pumpAndSettle();
    expect(find.text('Final — trip sealed.'), findsOneWidget);
    expect(
      find.textContaining('VERDICT             : EXCURSION'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Hash chain          : verified'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Share'), findsOneWidget);
    expect(find.text('Share readings CSV'), findsOneWidget);
  });

  testWidgets('a reading that is due late shows as late on the list', (
    tester,
  ) async {
    final (_, clock) = await pumpApp(tester);
    await openPharmaTrip(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    clock.t = clock.t.add(const Duration(minutes: 50));
    // Nothing was touched; the once-a-minute tick brings the warning up.
    expect(find.textContaining('LATE'), findsNothing);
    await tester.pump(const Duration(minutes: 1));
    expect(find.text('READING 20 min LATE'), findsOneWidget);
  });
}
