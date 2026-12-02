import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/crypto/cert_verifier.dart';
import '../../l10n/app_localizations.dart';
import '../../state/settings.dart';

/// Where the server is and which CA to trust. Reachable before login because nothing works without it.
class ServerSettingsScreen extends ConsumerStatefulWidget {
  const ServerSettingsScreen({super.key});

  @override
  ConsumerState<ServerSettingsScreen> createState() => _ServerSettingsScreenState();
}

class _ServerSettingsScreenState extends ConsumerState<ServerSettingsScreen> {
  late final _host = TextEditingController(text: ref.read(settingsProvider).host);
  late final _port = TextEditingController(text: '${ref.read(settingsProvider).port}');
  late final _ca = TextEditingController(text: ref.read(settingsProvider).caPem);

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _ca.dispose();
    super.dispose();
  }

  /// Reads the certificate from a file: ca.crt, or any text or Markdown file that contains it.
  Future<void> _pickFile() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final file = await FilePicker.pickFile();
    if (file == null) return;

    final pem = extractCertificatePem(utf8.decode(await file.readAsBytes(), allowMalformed: true));
    if (pem == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.errCaFile)));
      return;
    }
    setState(() => _ca.text = pem);
  }

  void _save() {
    final l = AppLocalizations.of(context);
    final port = int.tryParse(_port.text.trim());
    if (_host.text.trim().isEmpty || port == null || port < 1 || port > 65535) return;

    // Pasted text may carry more than the certificate (a Markdown note, comments); keep only the certificate.
    var ca = _ca.text.trim();
    if (ca.isNotEmpty) {
      final pem = extractCertificatePem(ca);
      try {
        if (pem == null) throw const CertificateException('No certificate in the text.');
        ParsedCertificate.fromPem(pem);
        ca = pem;
      } on CertificateException {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.errCaFile)));
        return;
      }
    }

    ref.read(settingsProvider.notifier).setServer(host: _host.text.trim(), port: port, caPem: ca);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.serverSettings)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _host, autocorrect: false, decoration: InputDecoration(labelText: l.serverAddress)),
          const SizedBox(height: 12),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l.port),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.upload_file),
            label: Text(l.caFromFile),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ca,
            minLines: 4,
            maxLines: 8,
            autocorrect: false,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(labelText: l.caCertificate, helperText: l.caCertificateHelp, helperMaxLines: 3),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _save, child: Text(l.save)),
        ],
      ),
    );
  }
}
