import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/local_db.dart';
import '../../l10n/app_localizations.dart';
import '../../services/chat_client.dart';
import '../../core/protocol/packet.dart';
import '../../state/providers.dart';
import '../error_text.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart';
import 'new_group_screen.dart';
import 'settings_screen.dart';

/// The chat list, as on WhatsApp's main screen.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final chats = ref.watch(chatsProvider).value ?? const <Chat>[];
    final online = ref.watch(onlineProvider).value ?? const <String>{};
    final status = ref.watch(statusProvider).value ?? ConnectionStatus.online;

    ref.listen(eventsProvider, (_, next) {
      final event = next.value;
      if (event == null) return;
      switch (event.kind) {
        case ClientEventKind.loggedInElsewhere:
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => AlertDialog(
              content: Text(l.loggedInElsewhere),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    ref.read(sessionProvider.notifier).logout();
                  },
                  child: Text(l.ok),
                ),
              ],
            ),
          );
        case ClientEventKind.sendFailed:
          final message = event.detail == null ? l.errNetwork : errorText(l, ServerError(event.detail!, ''));
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    });

    final statusText = switch (status) {
      ConnectionStatus.connecting => l.connecting,
      ConnectionStatus.reconnecting => l.reconnecting,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.appName, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (statusText != null) Text(statusText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              final nav = Navigator.of(context);
              switch (value) {
                case 'group':
                  nav.push(MaterialPageRoute<void>(builder: (_) => const NewGroupScreen()));
                case 'settings':
                  nav.push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
                case 'logout':
                  ref.read(sessionProvider.notifier).logout();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'group', child: Text(l.newGroup)),
              PopupMenuItem(value: 'settings', child: Text(l.settings)),
              PopupMenuItem(value: 'logout', child: Text(l.logout)),
            ],
          ),
        ],
      ),
      body: chats.isEmpty
          ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(l.noChats, textAlign: TextAlign.center)))
          : ListView.separated(
              itemCount: chats.length,
              separatorBuilder: (_, _) => const Divider(indent: 76),
              itemBuilder: (_, i) => _ChatTile(chat: chats[i], online: online),
            ),
      floatingActionButton: FloatingActionButton(
        tooltip: l.newChat,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewChatScreen())),
        child: const Icon(Icons.chat),
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({required this.chat, required this.online});

  final Chat chat;
  final Set<String> online;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.chatColors;
    final isBroadcast = chat.kind == ChatKind.broadcast;
    final title = isBroadcast ? l.broadcastTitle : chat.title;
    final preview = chat.lastBody ?? (isBroadcast ? l.broadcastSubtitle : '');

    return ListTile(
      leading: Avatar(
        name: title,
        icon: switch (chat.kind) {
          ChatKind.broadcast => Icons.campaign,
          ChatKind.group => Icons.groups,
          ChatKind.direct => null,
        },
        online: chat.kind == ChatKind.direct && online.contains(chat.title),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: colors.subtle)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (chat.lastTs > 0)
            Text(_timeLabel(context, chat.lastTs),
                style: TextStyle(fontSize: 12, color: chat.unread > 0 ? Theme.of(context).colorScheme.primary : colors.subtle)),
          if (chat.unread > 0) ...[
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              constraints: const BoxConstraints(minWidth: 20),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(10)),
              child: Text('${chat.unread}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ],
        ],
      ),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: chat.id))),
    );
  }

  String _timeLabel(BuildContext context, int ts) {
    final l = AppLocalizations.of(context);
    final time = DateTime.fromMillisecondsSinceEpoch(ts);
    final today = DateUtils.dateOnly(DateTime.now());
    final days = today.difference(DateUtils.dateOnly(time)).inDays;
    if (days == 0) return DateFormat.Hm().format(time);
    if (days == 1) return l.yesterday;
    return DateFormat('dd.MM.yyyy').format(time);
  }
}
