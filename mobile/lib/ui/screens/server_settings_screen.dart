import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  void _save() {
    final port = int.tryParse(_port.text.trim());
    if (_host.text.trim().isEmpty || port == null || port < 1 || port > 65535) return;
    ref.read(settingsProvider.notifier).setServer(host: _host.text.trim(), port: port, caPem: _ca.text.trim());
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
