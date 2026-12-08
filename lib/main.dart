import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'data/evidence.dart';
import 'data/log_repository.dart';
import 'data/log_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app a folder, the log still opens and
  // still flags excursions — it just cannot be kept, and the home screen says
  // so rather than the app refusing to start.
  LogRepository repository;
  EvidenceSource evidence;
  try {
    final dir = await getApplicationDocumentsDirectory();
    repository = LogRepository(File('${dir.path}/${LogRepository.fileName}'));
    evidence = DeviceEvidence(Directory('${dir.path}/gauge_photos'));
  } on Exception {
    repository = LogRepository.memory();
    evidence = const NoEvidence();
  }

  runApp(ColdChainApp(store: LogStore(repository), evidence: evidence));
}

class ColdChainApp extends StatefulWidget {
  const ColdChainApp({required this.store, required this.evidence, super.key});

  final LogStore store;
  final EvidenceSource evidence;

  @override
  State<ColdChainApp> createState() => _ColdChainAppState();
}

class _ColdChainAppState extends State<ColdChainApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LogScope(
      notifier: widget.store,
      evidence: widget.evidence,
      child: MaterialApp(
        title: 'Cold-chain log',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}
