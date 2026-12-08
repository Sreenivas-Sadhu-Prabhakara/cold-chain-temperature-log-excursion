import 'package:flutter/material.dart';

import '../domain/analysis.dart';
import '../domain/dates.dart';
import '../domain/trip.dart';
import 'app_scope.dart';
import 'new_trip_screen.dart';
import 'trip_screen.dart';
import 'widgets.dart';

/// Every trip on this phone: open ones first, each with its status.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with MinuteTicker {
  @override
  Widget build(BuildContext context) {
    final store = LogScope.of(context);
    final now = store.now();
    final trips = [
      ...store.book.trips.where((t) => !t.isClosed),
      ...store.book.trips.where((t) => t.isClosed),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Cold-chain log')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const NewTripScreen())),
        icon: const Icon(Icons.add),
        label: const Text('New trip'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!store.isPersistent)
              const WarningStrip(
                'This phone gave the app no storage. Readings will be lost '
                'when the app closes — keep a paper log too.',
              ),
            if (store.loadWarning != null) WarningStrip(store.loadWarning!),
            if (store.saveError != null)
              WarningStrip('${store.saveError} Write it on paper for now.'),
            Expanded(
              child: trips.isEmpty
                  ? const _Empty()
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 96),
                      itemCount: trips.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) =>
                          _TripTile(analyse(trips[i], now: now)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripTile extends StatelessWidget {
  const _TripTile(this.a);
  final TripAnalysis a;

  @override
  Widget build(BuildContext context) {
    final Trip t = a.trip;
    final offset = DateTime.now().timeZoneOffset;
    final last = t.readings.isEmpty ? null : t.readings.last;
    final parts = <String>[
      if (t.unit.isNotEmpty) t.unit,
      t.limits.describe(),
      '${t.readings.length} reading${t.readings.length == 1 ? '' : 's'}',
      if (t.isClosed) 'closed ${stamp(t.closedAt!, offset)}',
      if (!t.isClosed && last != null) 'last ${clock(last.at, offset)}',
    ];
    return ListTile(
      minVerticalPadding: 14,
      title: Text(t.reference, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(parts.join(' · ')),
      ),
      trailing: StatusChip.forAnalysis(a),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => TripScreen(tripId: t.id))),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.ac_unit, size: 56),
            const SizedBox(height: 16),
            Text('No trips yet', style: text.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Open a trip for each truck run, shipment or cold-room batch. '
              'Log the gauge at every interval; excursions are flagged as you '
              'go, and the trip ends with a tamper-evident certificate.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
