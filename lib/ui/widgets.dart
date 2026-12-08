import 'dart:async';

import 'package:flutter/material.dart';

import '../domain/analysis.dart';
import '../domain/dates.dart';
import 'theme.dart';

/// Rebuilds a screen once a minute, so "reading overdue" appears on time
/// without anyone touching the phone.
mixin MinuteTicker<T extends StatefulWidget> on State<T> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// A coloured word. The colour helps, the word carries the meaning.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, this.ink, {super.key});

  factory StatusChip.forAnalysis(TripAnalysis a) {
    if (!a.trip.isClosed && a.currentlyOut) {
      return const StatusChip('OUT OF RANGE', AppTheme.badInk);
    }
    if (a.overdueBy != null) {
      return StatusChip(
        'READING ${durationLabel(a.overdueBy!)} LATE',
        AppTheme.warnInk,
      );
    }
    return StatusChip(verdictLabel(a.verdict), AppTheme.verdictInk(a.verdict));
  }

  final String label;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        border: Border.all(color: ink, width: 1.5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: ink,
          fontWeight: FontWeight.w700,
          fontSize: 13,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// A full-width warning strip.
class WarningStrip extends StatelessWidget {
  const WarningStrip(this.message, {this.error = true, super.key});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = error ? scheme.errorContainer : scheme.secondaryContainer;
    final fg = error ? scheme.onErrorContainer : scheme.onSecondaryContainer;
    return Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: fg, fontSize: 15)),
          ),
        ],
      ),
    );
  }
}
