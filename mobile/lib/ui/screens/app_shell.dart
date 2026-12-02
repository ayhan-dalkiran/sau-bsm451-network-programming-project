import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/servers.dart';
import '../widgets/server_rail.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'server_settings_screen.dart';

/// The server on screen (its chats when signed in there, otherwise its sign-in form), with the server rail
/// sliding in on its left when [RailToggleButton] is tapped.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final server = ref.watch(serversProvider).active;
    final signedIn = ref.watch(sessionProvider) != null;
    final railVisible = ref.watch(railVisibleProvider);

    final Widget content = switch (server) {
      null => const _NoServers(),
      // Keyed by server so switching servers starts each screen afresh.
      _ when signedIn => HomeScreen(key: ValueKey('home:${server.id}')),
      _ => LoginScreen(key: ValueKey('login:${server.id}'), server: server),
    };

    return Row(
      children: [
        ClipRect(
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.centerRight,
            widthFactor: railVisible ? 1 : 0,
            // Hidden icons stay built (for their unread counts) but out of reach of taps and screen readers.
            child: ExcludeSemantics(
              excluding: !railVisible,
              child: IgnorePointer(ignoring: !railVisible, child: const ServerRail()),
            ),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }
}

class _NoServers extends StatelessWidget {
  const _NoServers();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(leading: const RailToggleButton(), title: Text(l.appName)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.dns_outlined, size: 56, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(l.noServers, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: Text(l.addServer),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ServerSettingsScreen())),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
