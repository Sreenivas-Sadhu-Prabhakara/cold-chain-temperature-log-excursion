import 'package:flutter/foundation.dart';

import '../domain/chain.dart' as chain;
import '../domain/trip.dart';
import 'evidence.dart';
import 'log_repository.dart';

/// Holds the log the app is showing and writes every change straight to the
/// phone. All the rules live in `lib/domain`; this class decides when to save,
/// where ids come from, and what the clock says.
class LogStore extends ChangeNotifier {
  LogStore(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    final loaded = _repository.load();
    _book = loaded.book;
    _loadWarning = loaded.warning;
  }

  final LogRepository _repository;
  final DateTime Function() _clock;

  late LogBook _book;
  LogBook get book => _book;

  DateTime now() => _clock();

  String? _loadWarning;
  String? get loadWarning => _loadWarning;

  String? _saveError;
  String? get saveError => _saveError;

  bool get isPersistent => _repository.isPersistent;

  int _sequence = 0;
  String _newId() {
    _sequence++;
    return 't-${_clock().microsecondsSinceEpoch.toRadixString(36)}-$_sequence';
  }

  Future<void> _commit(LogBook next) async {
    _book = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  /// Opens a trip. Throws [ArgumentError] on invalid details; the form checks
  /// first, this is the last line.
  Future<Trip> openTrip({
    required String reference,
    required String unit,
    required String origin,
    required String destination,
    required String product,
    required Limits limits,
    required int intervalMinutes,
    required int toleratedMinutes,
  }) async {
    final trip = chain.openTrip(
      id: _newId(),
      reference: reference,
      unit: unit,
      origin: origin,
      destination: destination,
      product: product,
      limits: limits,
      intervalMinutes: intervalMinutes,
      toleratedMinutes: toleratedMinutes,
      now: _clock(),
    );
    await _commit(_book.withTrip(trip));
    return trip;
  }

  /// Appends a reading, stamped with the phone clock now.
  Future<Trip?> logReading(
    String tripId, {
    required int tenths,
    CapturedPhoto? photo,
    GeoFix? geo,
    String note = '',
  }) async {
    final trip = _book.byId(tripId);
    if (trip == null || trip.isClosed) return null;
    final next = chain.appendReading(
      trip,
      tenths: tenths,
      now: _clock(),
      photoSha256: photo?.sha256,
      photoPath: photo?.path,
      geo: geo,
      note: note,
    );
    await _commit(_book.withTrip(next));
    return next;
  }

  /// Seals the trip. No reading can be added afterwards.
  Future<Trip?> closeTrip(String tripId) async {
    final trip = _book.byId(tripId);
    if (trip == null) return null;
    final next = chain.closeTrip(trip, now: _clock());
    await _commit(_book.withTrip(next));
    return next;
  }

  Future<void> setIssuer(String name) => _commit(_book.withIssuer(name));
}
