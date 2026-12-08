import 'dart:io';

import 'package:flutter/material.dart';

import '../data/evidence.dart';
import '../domain/temperature.dart';
import '../domain/trip.dart';
import 'app_scope.dart';
import 'theme.dart';

/// Logs one reading: the number off the gauge, a photo of the gauge, and
/// where the phone is. The time is the phone's, stamped on save.
class ReadingScreen extends StatefulWidget {
  const ReadingScreen({required this.tripId, super.key});
  final String tripId;

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  final _temp = TextEditingController();
  final _note = TextEditingController();
  CapturedPhoto? _photo;
  String? _photoProblem;
  GeoFix? _fix;
  String? _fixProblem;
  bool _locating = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _temp.addListener(() => setState(() {}));
    // Start the location fix straight away; it is usually ready by the time
    // the number is typed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void dispose() {
    _temp.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _fixProblem = null;
    });
    try {
      final fix = await LogScope.evidenceOf(context).locate();
      if (mounted) setState(() => _fix = fix);
    } on EvidenceUnavailable catch (e) {
      if (mounted) setState(() => _fixProblem = e.message);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _takePhoto() async {
    setState(() => _photoProblem = null);
    try {
      final photo = await LogScope.evidenceOf(context).takeGaugePhoto();
      if (mounted && photo != null) setState(() => _photo = photo);
    } on EvidenceUnavailable catch (e) {
      if (mounted) setState(() => _photoProblem = e.message);
    }
  }

  Future<void> _save(int tenths) async {
    if (_saving) return;
    setState(() => _saving = true);
    final store = LogScope.read(context);
    await store.logReading(
      widget.tripId,
      tenths: tenths,
      photo: _photo,
      geo: _fix,
      note: _note.text,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final trip = LogScope.of(context).book.byId(widget.tripId);
    final text = Theme.of(context).textTheme;
    if (trip == null || trip.isClosed) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This trip is closed.')),
      );
    }
    final raw = _temp.text.trim();
    final tenths = parseTenths(raw);
    final out = tenths != null && !trip.limits.contains(tenths);

    return Scaffold(
      appBar: AppBar(title: Text('Reading · ${trip.reference}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Band: ${trip.limits.describe()}', style: text.bodyLarge),
            const SizedBox(height: 14),
            TextField(
              controller: _temp,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              style: text.headlineMedium,
              decoration: InputDecoration(
                labelText: 'Temperature on the gauge (°C)',
                hintText: '-18.5',
                errorText: raw.isNotEmpty && tenths == null
                    ? 'Write it like -18.5 or 4 (one decimal at most)'
                    : null,
              ),
            ),
            if (out)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(12),
                color: Theme.of(context).colorScheme.errorContainer,
                child: Text(
                  'OUT OF RANGE — this will be logged as an excursion. '
                  'Check the gauge, act on the load, and log again after.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: _takePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(
                _photo == null ? 'Photo of the gauge' : 'Retake photo',
              ),
            ),
            if (_photo != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: Image.file(File(_photo!.path), fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Photo kept · fingerprint '
                        '${_photo!.sha256.substring(0, 12)}…',
                      ),
                    ),
                  ],
                ),
              ),
            if (_photoProblem != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '$_photoProblem The reading can still be saved; the '
                  'certificate will show it has no photo.',
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  _fix != null ? Icons.location_on : Icons.location_off,
                  color: _fix != null ? AppTheme.okInk : AppTheme.warnInk,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _locating
                        ? 'Getting location…'
                        : _fix != null
                        ? 'Location ${_fix!.describe()}'
                        : _fixProblem ?? 'No location yet.',
                  ),
                ),
                if (!_locating && _fix == null)
                  TextButton(onPressed: _locate, child: const Text('Retry')),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLength: 140,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'Door opened for unloading, defrost cycle…',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: tenths == null || _saving ? null : () => _save(tenths),
              icon: const Icon(Icons.check),
              label: const Text('Save reading'),
            ),
            const SizedBox(height: 10),
            Text(
              'The phone stamps the time when you save. A saved reading '
              'cannot be edited or deleted — log a new one with a note.',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
