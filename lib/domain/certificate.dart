import 'analysis.dart';
import 'chain.dart';
import 'dates.dart';
import 'temperature.dart';
import 'trip.dart';

/// The cold-chain certificate for one trip, as plain text: something a
/// driver can share on WhatsApp, a consignee can print, and an auditor can
/// check line by line against the CSV and the photos.
///
/// The last line is the SHA-256 of everything above it, so a copy that has
/// been edited no longer matches its own digest.
String certificate(
  TripAnalysis a, {
  required DateTime now,
  required Duration offset,
  String issuer = '',
}) {
  final t = a.trip;
  final b = StringBuffer();
  void row(String label, String value) =>
      b.writeln('${label.padRight(20)}: $value');

  b.writeln('COLD-CHAIN TEMPERATURE CERTIFICATE');
  if (!t.isClosed) {
    b.writeln(
      '*** PROVISIONAL — trip still open, more readings may follow ***',
    );
  }
  b.writeln(
    'Self-issued from an on-device log (Open MSME cold-chain log). '
    'Not issued or endorsed by any authority.',
  );
  b.writeln();
  if (issuer.trim().isNotEmpty) row('Issued by', issuer.trim());
  row('Trip / shipment', t.reference);
  if (t.unit.isNotEmpty) row('Vehicle / cold room', t.unit);
  if (t.origin.isNotEmpty || t.destination.isNotEmpty) {
    row(
      'Route',
      '${t.origin.isEmpty ? '?' : t.origin} → '
          '${t.destination.isEmpty ? '?' : t.destination}',
    );
  }
  if (t.product.isNotEmpty) row('Product', t.product);
  row('Required range', t.limits.describe());
  row('Reading interval', 'every ${t.intervalMinutes} min');
  row(
    'Tolerated excursion',
    t.toleratedMinutes == 0
        ? 'none (any excursion is a breach)'
        : '${t.toleratedMinutes} min',
  );
  row('Opened', stamp(t.createdAt, offset));
  row('Closed', t.isClosed ? stamp(t.closedAt!, offset) : 'not yet');
  b.writeln();

  row('VERDICT', verdictLabel(a.verdict));
  row('Readings', '${a.readingCount}');
  if (a.readingCount > 0) {
    final rs = t.readings;
    row(
      'First / last',
      '${stamp(rs.first.at, offset)} / ${stamp(rs.last.at, offset)}',
    );
    row(
      'Min / mean / max',
      '${formatTenths(a.minTenths!)} / ${formatTenths(a.meanTenths!)} / '
          '${formatTenths(a.maxTenths!)}',
    );
    row(
      'Mean kinetic temp.',
      '${formatTenths(a.mktTenths!)} '
          '(ΔH ${(defaultActivationEnergy / 1000).toStringAsFixed(3)} kJ/mol)',
    );
    row(
      'Gauge photos',
      '${a.readingCount - a.withoutPhoto} of ${a.readingCount}',
    );
    row(
      'Location fixes',
      '${a.readingCount - a.withoutLocation} of ${a.readingCount}',
    );
    row('Out of range (max)', durationLabel(a.worstCaseOutOfRange));
  }
  b.writeln();

  b.writeln('EXCURSIONS (${a.excursions.length})');
  if (a.excursions.isEmpty) b.writeln('  none');
  for (var i = 0; i < a.excursions.length; i++) {
    final e = a.excursions[i];
    b.writeln(
      '  ${i + 1}. ${e.side == Side.high ? 'TOO WARM' : 'TOO COLD'}, '
      'readings #${e.firstSeq}–#${e.lastSeq}, peak ${formatTenths(e.peakTenths)}',
    );
    b.writeln(
      '     first out ${stamp(e.firstOutAt, offset)}, '
      '${!e.resolved
          ? 'NOT back in range by the last reading'
          : e.endedInRange
          ? 'back in range ${stamp(e.endedAt!, offset)}'
          : 'went past the other limit ${stamp(e.endedAt!, offset)}'}',
    );
    b.writeln(
      '     up to ${durationLabel(e.worstCaseDuration)} out of range'
      ' (observed ${durationLabel(e.observedDuration)})'
      ' — ${e.isBreach ? 'BREACH' : 'within tolerance'}',
    );
  }
  b.writeln();

  if (a.gaps.isNotEmpty) {
    b.writeln('MISSED READINGS (${a.gaps.length})');
    for (final g in a.gaps) {
      b.writeln(
        '  after #${g.afterSeq}: ${durationLabel(g.length)} with no reading '
        '(${stamp(g.from, offset)} → ${stamp(g.to, offset)})',
      );
    }
    b.writeln();
  }
  if (a.clockIssues.isNotEmpty) {
    b.writeln('CLOCK CHANGES (${a.clockIssues.length})');
    for (final c in a.clockIssues) {
      b.writeln(
        '  #${c.seq} stamped ${stamp(c.at, offset)}, earlier than the reading '
        'before it (${stamp(c.prevAt, offset)})',
      );
    }
    b.writeln();
  }

  b.writeln('READINGS (times ${offsetLabel(offset)})');
  for (final r in t.readings) {
    final flag = t.limits.contains(r.tenths) ? '  ' : '!!';
    b.writeln(
      '  $flag #${r.seq.toString().padLeft(3)}  ${stamp(r.at, offset)}  '
      '${formatTenths(r.tenths).padLeft(9)}  '
      'photo ${r.photoSha256 == null ? '—' : r.photoSha256!.substring(0, 12)}  '
      '${r.geo?.describe() ?? 'no location'}'
      '${r.note.isEmpty ? '' : '  “${r.note}”'}',
    );
  }
  b.writeln();

  b.writeln('INTEGRITY');
  row('Hash chain', a.chain.intact ? 'verified on this device' : 'FAILED');
  for (final p in a.chain.problems) {
    b.writeln('  - $p');
  }
  row('Trip header hash', t.headerHash);
  row('Last reading hash', t.headHash);
  row('Seal hash', t.sealHash ?? 'not sealed (trip open)');
  row('Generated', stamp(now, offset));
  b.writeln(
    'Each hash is SHA-256 of a documented line of text; anyone can recompute '
    'them from the CSV export (format: $chainVersion).',
  );

  final body = b.toString();
  return '${body}Certificate digest  : ${sha256Hex(body)}\n';
}

/// True if a certificate's final digest line matches the text above it.
bool certificateDigestMatches(String text) {
  const marker = 'Certificate digest  : ';
  final i = text.lastIndexOf(marker);
  if (i < 0) return false;
  final body = text.substring(0, i);
  final digest = text.substring(i + marker.length).trim();
  return sha256Hex(body) == digest;
}

String _csvCell(String s) {
  // A leading = + - @ makes spreadsheets run the cell as a formula; a quote
  // in front keeps it text. Plain numbers like "-18.5" are left alone.
  final numeric = RegExp(r'^-?\d+(\.\d+)?$').hasMatch(s);
  final guarded = !numeric && RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s;
  if (guarded.contains(RegExp('[",\n\r]'))) {
    return '"${guarded.replaceAll('"', '""')}"';
  }
  return guarded;
}

/// One row per reading with every field that went into its hash, so a third
/// party can recompute the chain without this app.
String readingsCsv(Trip t) {
  final b = StringBuffer()
    ..writeln(
      'trip_id,reference,seq,at_utc,temp_c,temp_tenths,in_range,'
      'photo_sha256,lat_e6,lon_e6,accuracy_m,note,hash',
    );
  for (final r in t.readings) {
    b.writeln(
      [
        t.id,
        t.reference,
        '${r.seq}',
        isoUtc(r.at),
        tenthsToString(r.tenths),
        '${r.tenths}',
        t.limits.contains(r.tenths) ? 'yes' : 'no',
        r.photoSha256 ?? '',
        r.geo == null ? '' : '${r.geo!.latE6}',
        r.geo == null ? '' : '${r.geo!.lonE6}',
        r.geo == null ? '' : '${r.geo!.accuracyM}',
        r.note,
        r.hash,
      ].map(_csvCell).join(','),
    );
  }
  return b.toString();
}
