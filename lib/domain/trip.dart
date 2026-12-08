import 'dates.dart';
import 'temperature.dart';

/// The temperature band a load must stay inside. Either side may be open:
/// frozen goods usually have only a ceiling.
class Limits {
  const Limits({this.minTenths, this.maxTenths})
    : assert(minTenths != null || maxTenths != null);

  final int? minTenths;
  final int? maxTenths;

  bool get isValid =>
      (minTenths != null || maxTenths != null) &&
      (minTenths == null || maxTenths == null || minTenths! < maxTenths!);

  /// Inclusive at both ends: a reading of exactly 8.0 °C on a 2–8 °C load is
  /// in range.
  bool contains(int tenths) =>
      (minTenths == null || tenths >= minTenths!) &&
      (maxTenths == null || tenths <= maxTenths!);

  bool isHigh(int tenths) => maxTenths != null && tenths > maxTenths!;
  bool isLow(int tenths) => minTenths != null && tenths < minTenths!;

  /// `2.0 °C to 8.0 °C`, `at or below -18.0 °C`, `at or above 15.0 °C`.
  String describe() {
    if (minTenths != null && maxTenths != null) {
      return '${tenthsToString(minTenths!)} °C to ${formatTenths(maxTenths!)}';
    }
    if (maxTenths != null) return 'at or below ${formatTenths(maxTenths!)}';
    return 'at or above ${formatTenths(minTenths!)}';
  }

  /// The form used in the hash chain: `min=20;max=80`, `min=-;max=-180`.
  String get canonical => 'min=${minTenths ?? '-'};max=${maxTenths ?? '-'}';

  Map<String, Object?> toJson() => {'min': minTenths, 'max': maxTenths};

  factory Limits.fromJson(Map<String, Object?> j) =>
      Limits(minTenths: j['min'] as int?, maxTenths: j['max'] as int?);
}

/// A starting point for the limits of a load. Every one of these is a common
/// working figure, not a quotation of any regulation: the product label, the
/// customer's contract and current rules decide, and the operator can change
/// every number on the trip form.
class Profile {
  const Profile(this.name, this.limits, this.note);
  final String name;
  final Limits limits;
  final String note;
}

const List<Profile> profiles = [
  Profile(
    'Frozen (ice cream, frozen food)',
    Limits(maxTenths: -180),
    'Common frozen-food working limit. Check the product label and current rules.',
  ),
  Profile(
    'Chilled food (dairy, meat, fish)',
    Limits(minTenths: 0, maxTenths: 50),
    'Common chilled working band. Check the product label and current rules.',
  ),
  Profile(
    'Pharma refrigerated (2–8 °C)',
    Limits(minTenths: 20, maxTenths: 80),
    'Usual label storage for vaccines and biologics. Check the product label.',
  ),
  Profile(
    'Pharma controlled room (15–25 °C)',
    Limits(minTenths: 150, maxTenths: 250),
    'Usual label storage for controlled-room products. Check the product label.',
  ),
];

/// A location fix, in millionths of a degree so it hashes the same way on
/// every phone. About 11 cm at the equator — far finer than any phone GPS.
class GeoFix {
  const GeoFix({
    required this.latE6,
    required this.lonE6,
    required this.accuracyM,
  });

  factory GeoFix.fromDegrees(double lat, double lon, double accuracy) => GeoFix(
    latE6: (lat * 1e6).round(),
    lonE6: (lon * 1e6).round(),
    accuracyM: accuracy.round(),
  );

  final int latE6;
  final int lonE6;
  final int accuracyM;

  static String _deg(int e6) {
    final sign = e6 < 0 ? '-' : '';
    final a = e6.abs();
    return '$sign${a ~/ 1000000}.${(a % 1000000).toString().padLeft(6, '0')}';
  }

  String get lat => _deg(latE6);
  String get lon => _deg(lonE6);

  /// `12.971599,77.594566 ±8 m`.
  String describe() => '$lat,$lon ±$accuracyM m';

  String get canonical => '$latE6,$lonE6,$accuracyM';

  Map<String, Object?> toJson() => {
    'lat_e6': latE6,
    'lon_e6': lonE6,
    'acc_m': accuracyM,
  };

  factory GeoFix.fromJson(Map<String, Object?> j) => GeoFix(
    latE6: j['lat_e6']! as int,
    lonE6: j['lon_e6']! as int,
    accuracyM: j['acc_m']! as int,
  );
}

/// One line of the log. Append-only: there is no way to edit or remove a
/// reading, only to add a later one with a note.
class Reading {
  const Reading({
    required this.seq,
    required this.at,
    required this.tenths,
    required this.hash,
    this.photoSha256,
    this.photoPath,
    this.geo,
    this.note = '',
  });

  /// 1, 2, 3 … with no gaps.
  final int seq;

  /// When the reading was saved, from the phone clock, UTC, whole seconds.
  /// The operator cannot type it, so it cannot be back-dated in the app.
  final DateTime at;
  final int tenths;

  /// SHA-256 of the gauge photo's bytes. This, not the file, is in the chain:
  /// the photo can be checked against it later, wherever it was copied.
  final String? photoSha256;

  /// Where the photo sits on this phone. Not hashed — paths differ per phone.
  final String? photoPath;
  final GeoFix? geo;
  final String note;

  /// SHA-256 of this reading's canonical line, which includes the previous
  /// hash. See `chain.dart`.
  final String hash;

  Map<String, Object?> toJson() => {
    'seq': seq,
    'at': isoUtc(at),
    't': tenths,
    if (photoSha256 != null) 'photo_sha256': photoSha256,
    if (photoPath != null) 'photo_path': photoPath,
    if (geo != null) 'geo': geo!.toJson(),
    if (note.isNotEmpty) 'note': note,
    'hash': hash,
  };

  factory Reading.fromJson(Map<String, Object?> j) => Reading(
    seq: j['seq']! as int,
    at: parseIsoUtc(j['at']! as String),
    tenths: j['t']! as int,
    photoSha256: j['photo_sha256'] as String?,
    photoPath: j['photo_path'] as String?,
    geo: j['geo'] == null
        ? null
        : GeoFix.fromJson((j['geo']! as Map).cast<String, Object?>()),
    note: (j['note'] as String?) ?? '',
    hash: j['hash']! as String,
  );
}

/// One trip of a reefer truck, or one shipment or storage period in a cold
/// room: the unit a certificate is issued for.
class Trip {
  const Trip({
    required this.id,
    required this.reference,
    required this.unit,
    required this.origin,
    required this.destination,
    required this.product,
    required this.limits,
    required this.intervalMinutes,
    required this.toleratedMinutes,
    required this.createdAt,
    required this.headerHash,
    this.readings = const [],
    this.closedAt,
    this.sealHash,
  });

  final String id;

  /// The operator's own reference: LR / consignment number, invoice, batch.
  final String reference;

  /// Truck registration or cold-room name.
  final String unit;
  final String origin;
  final String destination;
  final String product;
  final Limits limits;

  /// How often a reading is due.
  final int intervalMinutes;

  /// How long out of range is accepted before it counts as a breach.
  /// 0 means any excursion is a breach.
  final int toleratedMinutes;
  final DateTime createdAt;

  /// Hash of the trip's own details; the first reading chains from it, so the
  /// limits cannot be loosened later without breaking the chain.
  final String headerHash;
  final List<Reading> readings;
  final DateTime? closedAt;

  /// Hash of the closing record; present once the trip is closed.
  final String? sealHash;

  bool get isClosed => closedAt != null;

  /// The hash the next record must chain from.
  String get headHash => readings.isEmpty ? headerHash : readings.last.hash;

  Trip copyWith({
    List<Reading>? readings,
    DateTime? closedAt,
    String? sealHash,
  }) => Trip(
    id: id,
    reference: reference,
    unit: unit,
    origin: origin,
    destination: destination,
    product: product,
    limits: limits,
    intervalMinutes: intervalMinutes,
    toleratedMinutes: toleratedMinutes,
    createdAt: createdAt,
    headerHash: headerHash,
    readings: readings ?? this.readings,
    closedAt: closedAt ?? this.closedAt,
    sealHash: sealHash ?? this.sealHash,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'reference': reference,
    'unit': unit,
    'origin': origin,
    'destination': destination,
    'product': product,
    'limits': limits.toJson(),
    'interval_min': intervalMinutes,
    'tolerated_min': toleratedMinutes,
    'created_at': isoUtc(createdAt),
    'header_hash': headerHash,
    'readings': [for (final r in readings) r.toJson()],
    if (closedAt != null) 'closed_at': isoUtc(closedAt!),
    if (sealHash != null) 'seal_hash': sealHash,
  };

  factory Trip.fromJson(Map<String, Object?> j) => Trip(
    id: j['id']! as String,
    reference: j['reference']! as String,
    unit: (j['unit'] as String?) ?? '',
    origin: (j['origin'] as String?) ?? '',
    destination: (j['destination'] as String?) ?? '',
    product: (j['product'] as String?) ?? '',
    limits: Limits.fromJson((j['limits']! as Map).cast<String, Object?>()),
    intervalMinutes: j['interval_min']! as int,
    toleratedMinutes: j['tolerated_min']! as int,
    createdAt: parseIsoUtc(j['created_at']! as String),
    headerHash: j['header_hash']! as String,
    readings: [
      for (final r in (j['readings'] as List?) ?? const [])
        Reading.fromJson((r as Map).cast<String, Object?>()),
    ],
    closedAt: j['closed_at'] == null
        ? null
        : parseIsoUtc(j['closed_at']! as String),
    sealHash: j['seal_hash'] as String?,
  );
}

/// Every trip on this phone, as stored, and the name printed on
/// certificates as their issuer. The issuer is not part of any hash chain:
/// it is who prints the certificate, not what was logged.
class LogBook {
  const LogBook(this.trips, {this.issuer = ''});
  static const LogBook empty = LogBook([]);

  final List<Trip> trips;
  final String issuer;

  static const int formatVersion = 1;

  Trip? byId(String id) {
    for (final t in trips) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Replaces the trip with the same id, or adds it at the front.
  LogBook withTrip(Trip trip) {
    final i = trips.indexWhere((t) => t.id == trip.id);
    if (i < 0) return LogBook([trip, ...trips], issuer: issuer);
    return LogBook([...trips]..[i] = trip, issuer: issuer);
  }

  LogBook withIssuer(String name) => LogBook(trips, issuer: name.trim());

  Map<String, Object?> toJson() => {
    'format': formatVersion,
    'issuer': issuer,
    'trips': [for (final t in trips) t.toJson()],
  };

  /// Throws [FormatException] on anything that is not a log this app wrote.
  factory LogBook.fromJson(Object? json) {
    if (json is! Map || json['format'] != formatVersion) {
      throw const FormatException('not a cold-chain log, or a newer format');
    }
    try {
      return LogBook([
        for (final t in (json['trips'] as List?) ?? const [])
          Trip.fromJson((t as Map).cast<String, Object?>()),
      ], issuer: (json['issuer'] as String?) ?? '');
    } on TypeError catch (e) {
      throw FormatException('malformed log: $e');
    }
  }
}
