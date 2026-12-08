/// Every instant in the log is stored in UTC to whole seconds, so the string
/// that is hashed is the same on every phone and in every time zone. Display
/// adds the operator's offset and says which offset it used.
library;

/// Drops the sub-second part, so a stored instant round-trips exactly.
DateTime toLogInstant(DateTime t) {
  final u = t.toUtc();
  return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute, u.second);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `2026-12-08T14:05:09Z` — the form that goes into the hash chain.
String isoUtc(DateTime t) {
  final u = t.toUtc();
  return '${u.year.toString().padLeft(4, '0')}-${_two(u.month)}-${_two(u.day)}'
      'T${_two(u.hour)}:${_two(u.minute)}:${_two(u.second)}Z';
}

/// Parses what [isoUtc] wrote. Throws [FormatException] on anything else.
DateTime parseIsoUtc(String s) {
  final t = DateTime.parse(s);
  if (!t.isUtc) throw FormatException('not a UTC instant', s);
  return t;
}

/// `+05:30`, `+08:00`, `-03:00`.
String offsetLabel(Duration offset) {
  final sign = offset.isNegative ? '-' : '+';
  final m = offset.inMinutes.abs();
  return '$sign${_two(m ~/ 60)}:${_two(m % 60)}';
}

/// `2026-12-08 19:35 +05:30` — wall-clock time at [offset], offset shown.
String stamp(DateTime t, Duration offset) {
  final l = t.toUtc().add(offset);
  return '${l.year}-${_two(l.month)}-${_two(l.day)} '
      '${_two(l.hour)}:${_two(l.minute)} ${offsetLabel(offset)}';
}

/// `19:35` at [offset].
String clock(DateTime t, Duration offset) {
  final l = t.toUtc().add(offset);
  return '${_two(l.hour)}:${_two(l.minute)}';
}

/// `45 min`, `2 h 05 min`, `0 min`.
String durationLabel(Duration d) {
  final m = d.inMinutes;
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${_two(m % 60)} min';
}
