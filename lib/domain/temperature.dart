/// Temperatures are whole tenths of a degree Celsius, held as an `int`.
///
/// A gauge on a reefer or a cold-room door reads to 0.1 °C at best, and the
/// log is hashed, so every value must have exactly one spelling. A binary
/// float would give `-18.5` two possible string forms; an int never does.
library;

/// The plausible range for a reading, in tenths. Anything outside is a typo
/// (a missing minus sign on -180 is the classic), not a temperature.
const int minPlausibleTenths = -1000;
const int maxPlausibleTenths = 1000;

final RegExp _shape = RegExp(r'^([+-]?)(\d{1,3})(?:[.,](\d))?$');

/// Reads what an operator typed off a gauge: `-18`, `-18.5`, `4,5`, `+3`,
/// `−20` (a typographic minus), with or without `°C`.
///
/// Returns null for anything that is not one number with at most one decimal
/// place inside the plausible range. Never guesses.
int? parseTenths(String input) {
  var s = input.trim().replaceAll('−', '-').replaceAll(' ', '');
  for (final suffix in const ['°C', '°c', 'C', 'c', '°']) {
    if (s.endsWith(suffix)) {
      s = s.substring(0, s.length - suffix.length);
      break;
    }
  }
  final m = _shape.firstMatch(s);
  if (m == null) return null;
  final whole = int.parse(m.group(2)!);
  final tenth = m.group(3) == null ? 0 : int.parse(m.group(3)!);
  final magnitude = whole * 10 + tenth;
  final value = m.group(1) == '-' ? -magnitude : magnitude;
  if (value < minPlausibleTenths || value > maxPlausibleTenths) return null;
  return value;
}

/// `-185` -> `-18.5`, `40` -> `4.0`, `-5` -> `-0.5`.
String tenthsToString(int tenths) {
  final sign = tenths < 0 ? '-' : '';
  final a = tenths.abs();
  return '$sign${a ~/ 10}.${a % 10}';
}

/// `-185` -> `-18.5 °C`.
String formatTenths(int tenths) => '${tenthsToString(tenths)} °C';
