import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/servers.dart';
import '../../state/settings.dart';
import '../widgets/avatar.dart';
import 'server_settings_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final username = ref.watch(sessionProvider)?.username ?? '';
    final server = ref.watch(serversProvider).active;

    return Scaffold(
      appBar: AppBar(title: Text(l.settings)),
      body: ListView(
        children: [
          ListTile(
            leading: Avatar(name: username, radius: 28),
            title: Text(username, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text(l.e2eNotice),
            isThreeLine: true,
          ),
          const Divider(),
          ListTile(title: Text(l.theme)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: ThemeMode.system, label: Text(l.themeSystem)),
                ButtonSegment(value: ThemeMode.light, label: Text(l.themeLight)),
                ButtonSegment(value: ThemeMode.dark, label: Text(l.themeDark)),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) => notifier.setThemeMode(s.first),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(title: Text(l.language)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: '', label: Text(l.languageSystem)),
                const ButtonSegment(value: 'tr', label: Text('Türkçe')),
                const ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {settings.localeCode ?? ''},
              onSelectionChanged: (s) => notifier.setLocale(s.first.isEmpty ? null : s.first),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(),
          if (server != null) ...[
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(server.label),
              subtitle: Text('${server.host}:${server.port}'),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => ServerSettingsScreen(server: server))),
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.redAccent),
              title: Text(l.logout, style: const TextStyle(color: Colors.redAccent)),
              onTap: () => ref.read(sessionsProvider.notifier).logout(server.id),
            ),
          ],
        ],
      ),
    );
  }
}
