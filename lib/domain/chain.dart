/// The hash chain that makes the log tamper-evident.
///
/// Every record is one line of text in a fixed, documented format (see the
/// README, "Hash chain format"). Its SHA-256 is stored, and the next record
/// includes that hash. Change any past reading, photo fingerprint, location,
/// limit or timestamp in the stored file and the recomputed hashes stop
/// matching from that record on; recompute them all and the head hash no
/// longer matches the one already printed on a certificate.
///
/// This detects editing after the fact. It does not prove the reading was
/// true when it was entered — that is what the photo and location are for.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'dates.dart';
import 'trip.dart';

const String chainVersion = 'cc1';

String sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

/// Escapes the field separator so a note containing `|` cannot forge a field.
String esc(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll('|', r'\|')
    .replaceAll('\n', r'\n')
    .replaceAll('\r', r'\r');

String headerLine({
  required String id,
  required String reference,
  required String unit,
  required String origin,
  required String destination,
  required String product,
  required Limits limits,
  required int intervalMinutes,
  required int toleratedMinutes,
  required DateTime createdAt,
}) => [
  '$chainVersion:trip',
  'id=${esc(id)}',
  'ref=${esc(reference)}',
  'unit=${esc(unit)}',
  'from=${esc(origin)}',
  'to=${esc(destination)}',
  'product=${esc(product)}',
  limits.canonical,
  'interval=$intervalMinutes',
  'tolerated=$toleratedMinutes',
  'created=${isoUtc(createdAt)}',
].join('|');

String readingLine({
  required String tripId,
  required int seq,
  required DateTime at,
  required int tenths,
  required String? photoSha256,
  required GeoFix? geo,
  required String note,
  required String prev,
}) => [
  '$chainVersion:reading',
  'trip=${esc(tripId)}',
  'seq=$seq',
  'at=${isoUtc(at)}',
  't=$tenths',
  'photo=${photoSha256 ?? '-'}',
  'geo=${geo?.canonical ?? '-'}',
  'note=${esc(note)}',
  'prev=$prev',
].join('|');

String sealLine({
  required String tripId,
  required DateTime closedAt,
  required int count,
  required String prev,
}) => [
  '$chainVersion:close',
  'trip=${esc(tripId)}',
  'at=${isoUtc(closedAt)}',
  'count=$count',
  'prev=$prev',
].join('|');

/// Opens a new trip with its header hash in place.
Trip openTrip({
  required String id,
  required String reference,
  required String unit,
  required String origin,
  required String destination,
  required String product,
  required Limits limits,
  required int intervalMinutes,
  required int toleratedMinutes,
  required DateTime now,
}) {
  if (reference.trim().isEmpty) {
    throw ArgumentError.value(reference, 'reference', 'is required');
  }
  if (!limits.isValid) throw ArgumentError.value(limits, 'limits', 'min ≥ max');
  if (intervalMinutes < 1 || intervalMinutes > 24 * 60) {
    throw ArgumentError.value(intervalMinutes, 'intervalMinutes');
  }
  if (toleratedMinutes < 0 || toleratedMinutes > 7 * 24 * 60) {
    throw ArgumentError.value(toleratedMinutes, 'toleratedMinutes');
  }
  final createdAt = toLogInstant(now);
  final fields = (
    reference: reference.trim(),
    unit: unit.trim(),
    origin: origin.trim(),
    destination: destination.trim(),
    product: product.trim(),
  );
  return Trip(
    id: id,
    reference: fields.reference,
    unit: fields.unit,
    origin: fields.origin,
    destination: fields.destination,
    product: fields.product,
    limits: limits,
    intervalMinutes: intervalMinutes,
    toleratedMinutes: toleratedMinutes,
    createdAt: createdAt,
    headerHash: sha256Hex(
      headerLine(
        id: id,
        reference: fields.reference,
        unit: fields.unit,
        origin: fields.origin,
        destination: fields.destination,
        product: fields.product,
        limits: limits,
        intervalMinutes: intervalMinutes,
        toleratedMinutes: toleratedMinutes,
        createdAt: createdAt,
      ),
    ),
  );
}

/// Appends one reading, stamped with [now]. Refuses a closed trip — a sealed
/// certificate must not change underneath its reader.
Trip appendReading(
  Trip trip, {
  required int tenths,
  required DateTime now,
  String? photoSha256,
  String? photoPath,
  GeoFix? geo,
  String note = '',
}) {
  if (trip.isClosed) throw StateError('trip ${trip.reference} is closed');
  final at = toLogInstant(now);
  final seq = trip.readings.length + 1;
  final cleanNote = note.trim();
  final hash = sha256Hex(
    readingLine(
      tripId: trip.id,
      seq: seq,
      at: at,
      tenths: tenths,
      photoSha256: photoSha256,
      geo: geo,
      note: cleanNote,
      prev: trip.headHash,
    ),
  );
  return trip.copyWith(
    readings: [
      ...trip.readings,
      Reading(
        seq: seq,
        at: at,
        tenths: tenths,
        photoSha256: photoSha256,
        photoPath: photoPath,
        geo: geo,
        note: cleanNote,
        hash: hash,
      ),
    ],
  );
}

/// Closes and seals the trip. After this no reading can be added.
Trip closeTrip(Trip trip, {required DateTime now}) {
  if (trip.isClosed) return trip;
  final at = toLogInstant(now);
  return trip.copyWith(
    closedAt: at,
    sealHash: sha256Hex(
      sealLine(
        tripId: trip.id,
        closedAt: at,
        count: trip.readings.length,
        prev: trip.headHash,
      ),
    ),
  );
}

/// The outcome of recomputing a trip's chain from its stored contents.
class ChainCheck {
  const ChainCheck(this.problems);
  final List<String> problems;
  bool get intact => problems.isEmpty;
}

/// Recomputes every hash from the stored fields and compares.
ChainCheck verifyTrip(Trip trip) {
  final problems = <String>[];
  final header = sha256Hex(
    headerLine(
      id: trip.id,
      reference: trip.reference,
      unit: trip.unit,
      origin: trip.origin,
      destination: trip.destination,
      product: trip.product,
      limits: trip.limits,
      intervalMinutes: trip.intervalMinutes,
      toleratedMinutes: trip.toleratedMinutes,
      createdAt: trip.createdAt,
    ),
  );
  if (header != trip.headerHash) {
    problems.add('Trip details (limits, route or times) were changed.');
  }
  var prev = trip.headerHash;
  for (var i = 0; i < trip.readings.length; i++) {
    final r = trip.readings[i];
    if (r.seq != i + 1) {
      problems.add('Reading ${i + 1} is missing or out of order.');
    }
    final expected = sha256Hex(
      readingLine(
        tripId: trip.id,
        seq: r.seq,
        at: r.at,
        tenths: r.tenths,
        photoSha256: r.photoSha256,
        geo: r.geo,
        note: r.note,
        prev: prev,
      ),
    );
    if (expected != r.hash) {
      problems.add('Reading ${r.seq} does not match its hash.');
    }
    prev = r.hash;
  }
  if (trip.isClosed) {
    final expected = sha256Hex(
      sealLine(
        tripId: trip.id,
        closedAt: trip.closedAt!,
        count: trip.readings.length,
        prev: prev,
      ),
    );
    if (expected != trip.sealHash) {
      problems.add('The closing seal does not match the readings.');
    }
  } else if (trip.sealHash != null) {
    problems.add('A seal is present on an open trip.');
  }
  return ChainCheck(problems);
}

/// Checks a gauge photo file against the fingerprint in the log.
bool photoMatches(List<int> bytes, String sha256Hex) =>
    sha256.convert(bytes).toString() == sha256Hex;

/// Fingerprint of a photo's bytes.
String photoFingerprint(List<int> bytes) => sha256.convert(bytes).toString();
