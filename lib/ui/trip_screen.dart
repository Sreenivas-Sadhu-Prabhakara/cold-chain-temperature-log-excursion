import 'dart:io';

import 'package:flutter/material.dart';

import '../domain/analysis.dart';
import '../domain/chain.dart';
import '../domain/dates.dart';
import '../domain/temperature.dart';
import '../domain/trip.dart';
import 'app_scope.dart';
import 'certificate_screen.dart';
import 'reading_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// One trip: where the temperature is now, what is due, what went wrong, and
/// every reading so far.
class TripScreen extends StatefulWidget {
  const TripScreen({required this.tripId, super.key});
  final String tripId;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> with MinuteTicker {
  Future<void> _close(Trip trip) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close and seal this trip?'),
        content: const Text(
          'No more readings can be added. The certificate becomes final.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close and seal'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await LogScope.read(context).closeTrip(trip.id);
  }

  @override
  Widget build(BuildContext context) {
    final store = LogScope.of(context);
    final trip = store.book.byId(widget.tripId);
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This trip is not on this phone.')),
      );
    }
    final a = analyse(trip, now: store.now());
    final offset = DateTime.now().timeZoneOffset;

    return Scaffold(
      appBar: AppBar(
        title: Text(trip.reference),
        actions: [
          IconButton(
            tooltip: 'Certificate',
            icon: const Icon(Icons.verified_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CertificateScreen(tripId: trip.id),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            if (!a.chain.intact)
              const WarningStrip(
                'This log does not match its own hashes — it was changed '
                'outside the app. See the certificate for details.',
              ),
            if (!trip.isClosed && a.currentlyOut)
              WarningStrip(
                'EXCURSION — the last reading is outside '
                '${trip.limits.describe()}. Act on the load now, then log '
                'again.',
              ),
            _StatusCard(a: a, offset: offset),
            if (!trip.isClosed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Column(
                  children: [
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ReadingScreen(tripId: trip.id),
                        ),
                      ),
                      icon: const Icon(Icons.thermostat),
                      label: const Text('Log temperature'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _close(trip),
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('Close trip'),
                    ),
                  ],
                ),
              ),
            if (a.excursions.isNotEmpty) ...[
              const _Heading('Excursions'),
              for (final e in a.excursions) _ExcursionTile(e, offset),
            ],
            if (a.gaps.isNotEmpty) ...[
              const _Heading('Missed readings'),
              for (final g in a.gaps)
                ListTile(
                  leading: const Icon(Icons.schedule, color: AppTheme.warnInk),
                  title: Text('${durationLabel(g.length)} with no reading'),
                  subtitle: Text(
                    'after #${g.afterSeq}, ${stamp(g.from, offset)} → '
                    '${clock(g.to, offset)}',
                  ),
                ),
            ],
            _Heading('Readings (${trip.readings.length})'),
            if (trip.readings.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('No readings yet. Log the first one now.'),
              ),
            for (final r in trip.readings.reversed)
              _ReadingTile(r, trip.limits, offset),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.a, required this.offset});
  final TripAnalysis a;
  final Duration offset;

  @override
  Widget build(BuildContext context) {
    final t = a.trip;
    final text = Theme.of(context).textTheme;
    final last = t.readings.isEmpty ? null : t.readings.last;
    final ink = last == null
        ? null
        : t.limits.contains(last.tenths)
        ? AppTheme.okInk
        : AppTheme.badInk;
    final since = last?.at ?? t.createdAt;
    final due = since.add(Duration(minutes: t.intervalMinutes));
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    last == null ? '— °C' : formatTenths(last.tenths),
                    style: text.headlineMedium?.copyWith(color: ink),
                  ),
                ),
                StatusChip.forAnalysis(a),
              ],
            ),
            const SizedBox(height: 6),
            Text('Band: ${t.limits.describe()}', style: text.bodyLarge),
            const SizedBox(height: 4),
            Text(
              t.isClosed
                  ? 'Closed and sealed ${stamp(t.closedAt!, offset)}'
                  : a.overdueBy != null
                  ? 'Reading overdue by ${durationLabel(a.overdueBy!)}'
                  : 'Next reading due by ${clock(due, offset)} '
                        '(every ${t.intervalMinutes} min)',
            ),
            if ([
              t.unit,
              t.origin,
              t.destination,
              t.product,
            ].any((s) => s.isNotEmpty)) ...[
              const SizedBox(height: 4),
              Text(
                [
                  if (t.unit.isNotEmpty) t.unit,
                  if (t.origin.isNotEmpty || t.destination.isNotEmpty)
                    '${t.origin} → ${t.destination}',
                  if (t.product.isNotEmpty) t.product,
                ].join(' · '),
              ),
            ],
            if (a.readingCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Min ${formatTenths(a.minTenths!)} · '
                'max ${formatTenths(a.maxTenths!)} · '
                'MKT ${formatTenths(a.mktTenths!)}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ExcursionTile extends StatelessWidget {
  const _ExcursionTile(this.e, this.offset);
  final Excursion e;
  final Duration offset;

  @override
  Widget build(BuildContext context) {
    final ink = e.isBreach ? AppTheme.badInk : AppTheme.warnInk;
    return ListTile(
      leading: Icon(
        e.side == Side.high ? Icons.arrow_upward : Icons.arrow_downward,
        color: ink,
      ),
      title: Text(
        '${e.side == Side.high ? 'Too warm' : 'Too cold'}, peak '
        '${formatTenths(e.peakTenths)}',
      ),
      subtitle: Text(
        'from ${clock(e.firstOutAt, offset)} · '
        '${e.resolved ? 'up to ${durationLabel(e.worstCaseDuration)}' : 'not back in range yet'}',
      ),
      trailing: StatusChip(e.isBreach ? 'BREACH' : 'TOLERATED', ink),
    );
  }
}

class _ReadingTile extends StatelessWidget {
  const _ReadingTile(this.r, this.limits, this.offset);
  final Reading r;
  final Limits limits;
  final Duration offset;

  @override
  Widget build(BuildContext context) {
    final inRange = limits.contains(r.tenths);
    return ListTile(
      leading: CircleAvatar(child: Text('${r.seq}')),
      title: Text(
        '${formatTenths(r.tenths)}${inRange ? '' : '  · OUT OF RANGE'}',
        style: TextStyle(
          color: inRange ? null : AppTheme.badInk,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        [
          stamp(r.at, offset),
          r.photoSha256 == null ? 'no photo' : 'photo',
          r.geo == null ? 'no location' : r.geo!.describe(),
          if (r.note.isNotEmpty) '“${r.note}”',
        ].join(' · '),
      ),
      trailing: r.photoPath == null
          ? null
          : const Icon(Icons.photo_camera_outlined),
      onTap: r.photoPath == null ? null : () => _showPhoto(context, r),
    );
  }

  /// Shows the stored photo and checks it still matches its fingerprint in
  /// the chain.
  Future<void> _showPhoto(BuildContext context, Reading r) async {
    final file = File(r.photoPath!);
    String verdict;
    try {
      verdict = photoMatches(await file.readAsBytes(), r.photoSha256!)
          ? 'Photo matches the fingerprint in the log.'
          : 'PHOTO CHANGED — it no longer matches the log.';
    } on FileSystemException {
      verdict = 'The photo file is missing from this phone.';
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reading #${r.seq} · ${formatTenths(r.tenths)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (file.existsSync())
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Image.file(file),
              ),
            const SizedBox(height: 10),
            Text(verdict),
            const SizedBox(height: 6),
            SelectableText(
              'SHA-256 ${r.photoSha256}',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
