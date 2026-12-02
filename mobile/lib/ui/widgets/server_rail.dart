import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/servers.dart';
import '../screens/server_settings_screen.dart';
import 'avatar.dart';

/// Whether the server rail is shown. Hidden at start; only [RailToggleButton] changes it.
class RailVisibility extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final railVisibleProvider = NotifierProvider<RailVisibility, bool>(RailVisibility.new);

/// The button left of the title on the main screens that shows and hides the server rail. While the rail is
/// hidden, a dot on it means another server has unread messages.
class RailToggleButton extends ConsumerWidget {
  const RailToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final visible = ref.watch(railVisibleProvider);
    final servers = ref.watch(serversProvider);
    final unreadCounts = [
      for (final s in servers.servers)
        if (s.id != servers.activeId) ref.watch(serverUnreadProvider(s.id)).value ?? 0,
    ];

    return IconButton(
      tooltip: l.servers,
      isSelected: visible,
      icon: Badge(
        isLabelVisible: !visible && unreadCounts.any((n) => n > 0),
        smallSize: 8,
        child: Icon(visible ? Icons.menu_open : Icons.menu),
      ),
      onPressed: () => ref.read(railVisibleProvider.notifier).toggle(),
    );
  }
}

/// The column of server icons on the left, as in Discord. Tap to switch servers (each keeps its own
/// session), long-press to edit one, and "+" to add one. Shown and hidden with [RailToggleButton].
class ServerRail extends ConsumerWidget {
  const ServerRail({super.key});

  static const width = 72.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final servers = ref.watch(serversProvider);

    return Material(
      color: colors.surfaceContainerHighest,
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: width,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final server in servers.servers)
                _ServerIcon(server: server, selected: server.id == servers.activeId),
              if (servers.servers.isNotEmpty)
                const Padding(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 4), child: Divider(height: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Center(
                  child: Tooltip(
                    message: l.addServer,
                    child: Material(
                      color: colors.surface,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const ServerSettingsScreen())),
                        child: SizedBox.square(dimension: 48, child: Icon(Icons.add, color: colors.primary)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerIcon extends ConsumerWidget {
  const _ServerIcon({required this.server, required this.selected});

  final ServerProfile server;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final signedIn = ref.watch(sessionsProvider.select((s) => s.clients.containsKey(server.id)));
    final unread = ref.watch(serverUnreadProvider(server.id)).value ?? 0;
    final label = server.label;
    final initials = label.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    final color = Avatar.palette[label.codeUnits.fold(0, (a, b) => a + b) % Avatar.palette.length];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          // The pill on the left marks the server on screen.
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 4,
            height: selected ? 40 : 0,
            decoration: BoxDecoration(
              color: colors.onSurface,
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
            ),
          ),
          const SizedBox(width: 8),
          Tooltip(
            message: '$label\n${server.host}:${server.port}',
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  color: signedIn || selected ? color : color.withValues(alpha: 0.45),
                  // A circle that turns into a rounded square when selected, as in Discord.
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(selected ? 16 : 24)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => ref.read(serversProvider.notifier).select(server.id),
                    onLongPress: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => ServerSettingsScreen(server: server))),
                    child: SizedBox.square(
                      dimension: 48,
                      child: Center(
                        child: Text(
                          (initials.isEmpty ? label : initials).characters.take(2).toString().toUpperCase(),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                        ),
                      ),
                    ),
                  ),
                ),
                if (unread > 0)
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 20),
                      decoration: BoxDecoration(
                        color: colors.error,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.surfaceContainerHighest, width: 2),
                      ),
                      child: Text(
                        unread > 99 ? '99+' : '$unread',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onError, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
