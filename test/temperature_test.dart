import 'package:coldchain_log/domain/dates.dart';
import 'package:coldchain_log/domain/temperature.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseTenths', () {
    const good = <String, int>{
      '4': 40,
      '4.5': 45,
      '4,5': 45,
      '-18': -180,
      '-18.5': -185,
      '−20': -200, // typographic minus, as pasted from a spec sheet
      '+3': 30,
      '-0.5': -5,
      '0': 0,
      ' 8.0 °C ': 80,
      '-25C': -250,
      '2°': 20,
      '100': 1000,
      '-100': -1000,
    };
    good.forEach((input, want) {
      test('"$input" -> $want', () => expect(parseTenths(input), want));
    });

    for (final bad in [
      '',
      'abc',
      '4.25', // gauges read to 0.1; two decimals is a typo
      '1.2.3',
      '--4',
      '100.1',
      '-180', // the classic missing decimal point: -18.0 typed as -180
      '4..5',
      '.5',
      '4.',
    ]) {
      test('rejects "$bad"', () => expect(parseTenths(bad), isNull));
    }
  });

  test('formatting round-trips through parsing', () {
    for (var t = -1000; t <= 1000; t += 7) {
      expect(parseTenths(tenthsToString(t)), t);
    }
    expect(formatTenths(-185), '-18.5 °C');
    expect(formatTenths(-5), '-0.5 °C');
    expect(formatTenths(40), '4.0 °C');
  });

  group('dates', () {
    final t = DateTime.utc(2026, 12, 8, 14, 5, 9, 750);

    test('log instants drop sub-seconds and are UTC', () {
      final i = toLogInstant(t);
      expect(i, DateTime.utc(2026, 12, 8, 14, 5, 9));
      expect(isoUtc(i), '2026-12-08T14:05:09Z');
      expect(parseIsoUtc(isoUtc(i)), i);
    });

    test('a non-UTC stamp is refused', () {
      expect(() => parseIsoUtc('2026-12-08T14:05:09'), throwsFormatException);
    });

    test('display shows the offset it used', () {
      const ist = Duration(hours: 5, minutes: 30);
      const pht = Duration(hours: 8);
      expect(stamp(t, ist), '2026-12-08 19:35 +05:30');
      expect(stamp(t, pht), '2026-12-08 22:05 +08:00');
      expect(stamp(t, const Duration(hours: 10)), '2026-12-09 00:05 +10:00');
      expect(offsetLabel(const Duration(hours: -3)), '-03:00');
      expect(clock(t, ist), '19:35');
    });

    test('durations', () {
      expect(durationLabel(Duration.zero), '0 min');
      expect(durationLabel(const Duration(minutes: 45)), '45 min');
      expect(durationLabel(const Duration(minutes: 125)), '2 h 05 min');
    });
  });
}
