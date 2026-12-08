import 'dart:convert';
import 'dart:io';

import '../domain/trip.dart';

/// What [LogRepository.load] found.
class LoadResult {
  const LoadResult(this.book, {this.warning});
  final LogBook book;

  /// Set when a stored file could not be read and was set aside.
  final String? warning;
}

/// Reads and writes the whole log as one JSON file in the app's private
/// folder. A few hundred trips of a few dozen readings each is well under a
/// megabyte, so one readable file beats a database engine.
///
/// There is no server and no sync. Nothing here opens a socket.
class LogRepository {
  LogRepository(File file) : _file = file;

  /// For a phone that would not give the app a folder, and for tests. The app
  /// still runs and still flags excursions; it just cannot keep anything.
  LogRepository.memory() : _file = null;

  static const String fileName = 'cold_chain_log.v1.json';

  final File? _file;

  bool get isPersistent => _file != null;

  /// Opens the stored log. A file that does not parse is never overwritten:
  /// it is renamed aside, so a bug or a bad edit cannot destroy the only copy
  /// of a trip's evidence.
  LoadResult load() {
    final file = _file;
    if (file == null || !file.existsSync()) {
      return const LoadResult(LogBook.empty);
    }
    try {
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return const LoadResult(LogBook.empty);
      return LoadResult(LogBook.fromJson(jsonDecode(raw)));
    } on FormatException catch (e) {
      final aside =
          '${file.path}.unreadable-'
          '${DateTime.now().toUtc().millisecondsSinceEpoch}';
      try {
        file.renameSync(aside);
      } on FileSystemException {
        // Leave it where it is; save() will then fail loudly instead.
      }
      return LoadResult(
        LogBook.empty,
        warning:
            'The stored log could not be read (${e.message}) and was '
            'kept aside as ${aside.split('/').last}.',
      );
    } on FileSystemException catch (e) {
      return LoadResult(
        LogBook.empty,
        warning: 'The stored log could not be opened: ${e.message}.',
      );
    }
  }

  /// Writes to a temporary file and renames it over the old one, so a crash
  /// mid-write leaves the previous log intact. Returns false on failure.
  Future<bool> save(LogBook book) async {
    final file = _file;
    if (file == null) return false;
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(book.toJson()), flush: true);
      await tmp.rename(file.path);
      return true;
    } on FileSystemException {
      return false;
    }
  }
}
