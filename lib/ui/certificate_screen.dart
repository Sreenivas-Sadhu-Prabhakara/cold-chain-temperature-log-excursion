import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/analysis.dart';
import '../domain/certificate.dart';
import 'app_scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// The certificate for one trip, ready to copy or share, plus the readings
/// CSV that lets anyone recompute the hash chain.
class CertificateScreen extends StatefulWidget {
  const CertificateScreen({required this.tripId, super.key});
  final String tripId;

  @override
  State<CertificateScreen> createState() => _CertificateScreenState();
}

class _CertificateScreenState extends State<CertificateScreen> {
  late final TextEditingController _issuer;

  @override
  void initState() {
    super.initState();
    _issuer = TextEditingController(text: LogScope.read(context).book.issuer);
  }

  @override
  void dispose() {
    _issuer.dispose();
    super.dispose();
  }

  Future<void> _share(String text, String subject) async {
    try {
      await SharePlus.instance.share(ShareParams(text: text, subject: subject));
    } on Exception {
      await Clipboard.setData(ClipboardData(text: text));
      _say('Sharing is not available here; copied instead.');
    }
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final store = LogScope.of(context);
    final trip = store.book.byId(widget.tripId);
    if (trip == null) {
      return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    }
    final now = store.now();
    final a = analyse(trip, now: now);
    final text = certificate(
      a,
      now: now,
      offset: DateTime.now().timeZoneOffset,
      issuer: store.book.issuer,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Certificate')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                StatusChip(
                  verdictLabel(a.verdict),
                  AppTheme.verdictInk(a.verdict),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trip.isClosed
                        ? 'Final — trip sealed.'
                        : 'Provisional — trip still open.',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _issuer,
              decoration: const InputDecoration(
                labelText: 'Issued by (your business name)',
              ),
              onSubmitted: store.setIssuer,
              onTapOutside: (_) {
                FocusScope.of(context).unfocus();
                if (_issuer.text.trim() != store.book.issuer) {
                  store.setIssuer(_issuer.text);
                }
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      _say('Certificate copied.');
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _share(
                      text,
                      'Cold-chain certificate ${trip.reference}',
                    ),
                    icon: const Icon(Icons.share),
                    label: const Text('Share'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () =>
                  _share(readingsCsv(trip), 'Readings ${trip.reference} (CSV)'),
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('Share readings CSV'),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SelectableText(
                  text,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'The app never sends anything. Sharing hands the text to your '
              'own apps. Photos stay on this phone; their fingerprints are '
              'in the certificate.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
