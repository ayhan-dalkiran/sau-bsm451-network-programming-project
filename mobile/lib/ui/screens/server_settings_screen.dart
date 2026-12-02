import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/crypto/cert_verifier.dart';
import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/servers.dart';

/// Where a server is and which CA to trust. Adds a server when [server] is null, otherwise edits it.
/// Reachable before login because nothing works without it.
class ServerSettingsScreen extends ConsumerStatefulWidget {
  const ServerSettingsScreen({super.key, this.server});

  final ServerProfile? server;

  @override
  ConsumerState<ServerSettingsScreen> createState() => _ServerSettingsScreenState();
}

class _ServerSettingsScreenState extends ConsumerState<ServerSettingsScreen> {
  late final _name = TextEditingController(text: widget.server?.name ?? '');
  // 10.0.2.2 is how the Android emulator reaches the host machine.
  late final _host = TextEditingController(text: widget.server?.host ?? '10.0.2.2');
  late final _port = TextEditingController(text: '${widget.server?.port ?? 9000}');
  late final _ca = TextEditingController(text: widget.server?.caPem ?? '');

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _ca.dispose();
    super.dispose();
  }

  /// Fills in the form from a file: the server's securechat-server.json fills in everything; a ca.crt,
  /// or any text or Markdown file that contains the certificate, fills in only the certificate.
  Future<void> _importFile() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final file = await FilePicker.pickFile();
    if (file == null) return;
    final text = utf8.decode(await file.readAsBytes(), allowMalformed: true);

    final ServerConfigFile? config;
    try {
      config = ServerConfigFile.tryParse(text);
    } on FormatException {
      messenger.showSnackBar(SnackBar(content: Text(l.errConfigFile)));
      return;
    }
    if (config != null) {
      setState(() {
        if (config!.name != null) _name.text = config.name!;
        _host.text = config.host;
        _port.text = '${config.port}';
        _ca.text = config.caPem;
      });
      messenger.showSnackBar(SnackBar(content: Text(l.configImported)));
      return;
    }

    final pem = extractCertificatePem(text);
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

    final servers = ref.read(serversProvider.notifier);
    final sessions = ref.read(sessionsProvider.notifier);
    final existing = widget.server;
    // Close first: ending a session below pops every route above the root (see main.dart).
    Navigator.of(context).pop();
    if (existing == null) {
      servers.add(name: _name.text.trim(), host: _host.text.trim(), port: port, caPem: ca);
    } else {
      final updated = existing.copyWith(name: _name.text.trim(), host: _host.text.trim(), port: port, caPem: ca);
      servers.update(updated);
      // A signed-in session is still connected to the old address; move it over.
      if (!updated.sameConnection(existing)) sessions.reconnect(existing.id);
    }
  }

  Future<void> _remove() async {
    final l = AppLocalizations.of(context);
    final server = widget.server!;
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.removeServerConfirm(server.label)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l.remove)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final servers = ref.read(serversProvider.notifier);
    final sessions = ref.read(sessionsProvider.notifier);
    // Close first: ending the session pops every route above the root (see main.dart).
    navigator.pop();
    servers.remove(server.id);
    await sessions.logout(server.id);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.server == null ? l.addServer : l.editServer),
        actions: [
          if (widget.server != null)
            IconButton(tooltip: l.removeServer, icon: const Icon(Icons.delete_outline), onPressed: _remove),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OutlinedButton.icon(
            onPressed: _importFile,
            icon: const Icon(Icons.upload_file),
            label: Text(l.importFromFile),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 16),
            child: Text(l.importFromFileHelp, style: Theme.of(context).textTheme.bodySmall),
          ),
          TextField(controller: _name, maxLength: 32, decoration: InputDecoration(labelText: l.serverName)),
          const SizedBox(height: 4),
          TextField(controller: _host, autocorrect: false, decoration: InputDecoration(labelText: l.serverAddress)),
          const SizedBox(height: 12),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l.port),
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
