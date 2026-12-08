import 'package:flutter/material.dart';

import '../domain/temperature.dart';
import '../domain/trip.dart';
import 'app_scope.dart';
import 'trip_screen.dart';

/// Opens a trip: what is carried, where, and the band it must stay in.
class NewTripScreen extends StatefulWidget {
  const NewTripScreen({super.key});

  @override
  State<NewTripScreen> createState() => _NewTripScreenState();
}

class _NewTripScreenState extends State<NewTripScreen> {
  final _reference = TextEditingController();
  final _unit = TextEditingController();
  final _origin = TextEditingController();
  final _destination = TextEditingController();
  final _product = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();
  final _interval = TextEditingController(text: '30');
  final _tolerated = TextEditingController(text: '0');
  int? _profile;
  bool _saving = false;

  List<TextEditingController> get _all => [
    _reference,
    _unit,
    _origin,
    _destination,
    _product,
    _min,
    _max,
    _interval,
    _tolerated,
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyProfile(int? i) {
    setState(() => _profile = i);
    if (i == null) return;
    final l = profiles[i].limits;
    _min.text = l.minTenths == null ? '' : tenthsToString(l.minTenths!);
    _max.text = l.maxTenths == null ? '' : tenthsToString(l.maxTenths!);
  }

  /// Null when a field is empty, `false`-like error text when it is wrong.
  String? _tempError(TextEditingController c) =>
      c.text.trim().isEmpty || parseTenths(c.text) != null
      ? null
      : 'Write it like -18 or 4.5';

  ({Limits? limits, int? interval, int? tolerated, String? problem}) _check() {
    final min = _min.text.trim().isEmpty ? null : parseTenths(_min.text);
    final max = _max.text.trim().isEmpty ? null : parseTenths(_max.text);
    final interval = int.tryParse(_interval.text.trim());
    final tolerated = int.tryParse(_tolerated.text.trim());
    String? problem;
    Limits? limits;
    if (_reference.text.trim().isEmpty) {
      problem = 'Add the trip or shipment reference.';
    } else if (_tempError(_min) != null || _tempError(_max) != null) {
      problem = 'Fix the temperature limits.';
    } else if (min == null && max == null) {
      problem = 'Set at least one limit, or pick a profile.';
    } else if (min != null && max != null && min >= max) {
      problem = 'The lowest temperature must be below the highest.';
    } else if (interval == null || interval < 1 || interval > 1440) {
      problem = 'Reading interval: 1 to 1440 minutes.';
    } else if (tolerated == null || tolerated < 0 || tolerated > 10080) {
      problem = 'Tolerated excursion: 0 to 10080 minutes.';
    } else {
      limits = Limits(minTenths: min, maxTenths: max);
    }
    return (
      limits: limits,
      interval: interval,
      tolerated: tolerated,
      problem: problem,
    );
  }

  Future<void> _open() async {
    final c = _check();
    if (c.problem != null || _saving) return;
    setState(() => _saving = true);
    final store = LogScope.read(context);
    final trip = await store.openTrip(
      reference: _reference.text,
      unit: _unit.text,
      origin: _origin.text,
      destination: _destination.text,
      product: _product.text,
      limits: c.limits!,
      intervalMinutes: c.interval!,
      toleratedMinutes: c.tolerated!,
    );
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => TripScreen(tripId: trip.id)),
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    String? hint,
    String? helper,
    String? error,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
      keyboardType: keyboard,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        errorText: error,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final check = _check();
    const signed = TextInputType.numberWithOptions(signed: true, decimal: true);
    return Scaffold(
      appBar: AppBar(title: const Text('New trip')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _field(
              _reference,
              'Trip / shipment reference *',
              hint: 'LR, consignment, invoice or batch number',
            ),
            _field(_unit, 'Vehicle or cold room', hint: 'KA-01-AB-1234'),
            Row(
              children: [
                Expanded(child: _field(_origin, 'From')),
                const SizedBox(width: 12),
                Expanded(child: _field(_destination, 'To')),
              ],
            ),
            _field(_product, 'Product', hint: 'Ice cream, 40 cartons'),
            const SizedBox(height: 4),
            Text(
              'Temperature band',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _profile,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Start from'),
              items: [
                for (var i = 0; i < profiles.length; i++)
                  DropdownMenuItem(value: i, child: Text(profiles[i].name)),
              ],
              onChanged: _applyProfile,
            ),
            if (_profile != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  profiles[_profile!].note,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _field(
                    _min,
                    'Lowest °C',
                    hint: 'blank = none',
                    error: _tempError(_min),
                    keyboard: signed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _field(
                    _max,
                    'Highest °C',
                    hint: 'blank = none',
                    error: _tempError(_max),
                    keyboard: signed,
                  ),
                ),
              ],
            ),
            _field(
              _interval,
              'Reading every (minutes)',
              keyboard: TextInputType.number,
              helper:
                  'A reading more than half an interval late is flagged '
                  'as missed.',
            ),
            _field(
              _tolerated,
              'Tolerated excursion (minutes)',
              keyboard: TextInputType.number,
              helper:
                  '0 = any excursion is a breach. Use the figure from '
                  'your customer’s SOP or product label — check current rules.',
            ),
            const SizedBox(height: 8),
            if (check.problem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(check.problem!),
              ),
            FilledButton.icon(
              onPressed: check.problem == null && !_saving ? _open : null,
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Open trip'),
            ),
            const SizedBox(height: 10),
            Text(
              'The band, interval and tolerance are sealed into the trip when '
              'it opens and cannot be changed afterwards.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
