import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` is the whole of the cold-chain logic and must stay runnable
/// without a device, so this test fails the build if a Flutter or platform
/// import ever creeps into it.
void main() {
  final domain = Directory('lib/domain');

  test('the domain directory holds the rules', () {
    final files = domain
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(5));
  });

  test('no file in lib/domain imports Flutter or a plugin', () {
    const banned = <String>[
      'package:flutter/',
      'dart:ui',
      'dart:io',
      'package:image_picker/',
      'package:geolocator/',
      'package:path_provider/',
      'package:share_plus/',
    ];
    final offences = <String>[];
    for (final file in domain.listSync().whereType<File>()) {
      for (final line in file.readAsLinesSync()) {
        final l = line.trim();
        if (!l.startsWith('import ') && !l.startsWith('export ')) continue;
        for (final needle in banned) {
          if (l.contains(needle)) offences.add('${file.path}: $l');
        }
      }
    }
    expect(offences, isEmpty);
  });

  test('nothing in lib makes a network call', () {
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
    ];
    final offences = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final src = e.readAsStringSync();
      for (final needle in banned) {
        if (src.contains(needle)) offences.add('${e.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });
}
