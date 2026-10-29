import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/local_db.dart';
import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/message_bubble.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chatId});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _markRead();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _markRead() => ref.read(sessionProvider)?.db.markRead(widget.chatId);

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    ref.read(sessionProvider)?.sendText(widget.chatId, text);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.chatColors;
    final chat = ref.watch(chatsProvider).value?.where((c) => c.id == widget.chatId).firstOrNull;
    final online = ref.watch(onlineProvider).value ?? const <String>{};
    final messages = ref.watch(messagesProvider(widget.chatId)).value ?? const <StoredMessage>[];

    // New messages arrive while the chat is open; they count as read.
    ref.listen(messagesProvider(widget.chatId), (_, _) => _markRead());

    final isBroadcast = chat?.kind == ChatKind.broadcast;
    final title = isBroadcast ? l.broadcastTitle : (chat?.title ?? '');
    final subtitle = switch (chat?.kind) {
      ChatKind.direct => online.contains(chat!.title) ? l.online : null,
      ChatKind.group => chat!.members.isEmpty ? null : chat.members.join(', '),
      ChatKind.broadcast => l.broadcastSubtitle,
      null => null,
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Avatar(
              name: title,
              radius: 18,
              icon: switch (chat?.kind) {
                ChatKind.broadcast => Icons.campaign,
                ChatKind.group => Icons.groups,
                _ => null,
              },
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17)),
                  if (subtitle != null)
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
                ],
              ),
            ),
          ],
        ),
      ),
      body: ColoredBox(
        color: colors.wallpaper,
        child: Column(
          children: [
            Expanded(child: _MessageList(messages: messages, chat: chat, onRetry: (m) => ref.read(sessionProvider)?.resend(m))),
            _InputBar(controller: _input, hint: l.typeMessage, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({required this.messages, required this.chat, required this.onRetry});

  final List<StoredMessage> messages;
  final Chat? chat;
  final void Function(StoredMessage) onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.chatColors;
    final showSender = chat != null && chat!.kind != ChatKind.direct;

    // Oldest first, with a date chip before the first message of each day, then reversed for the list.
    final rows = <Widget>[Center(child: _Chip(text: l.e2eNotice, color: colors.incoming, textColor: colors.subtle))];
    DateTime? day;
    for (final m in messages) {
      final date = DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(m.ts));
      if (date != day) {
        day = date;
        rows.add(Center(child: _Chip(text: _dayLabel(context, date), color: colors.incoming, textColor: colors.subtle)));
      }
      rows.add(MessageBubble(message: m, showSender: showSender, onRetry: () => onRetry(m)));
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[rows.length - 1 - i],
    );
  }

  String _dayLabel(BuildContext context, DateTime date) {
    final l = AppLocalizations.of(context);
    final days = DateUtils.dateOnly(DateTime.now()).difference(date).inDays;
    if (days == 0) return l.today;
    if (days == 1) return l.yesterday;
    return DateFormat.yMMMd().format(date);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color, required this.textColor});

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: textColor)),
      );
}

class _InputBar extends StatelessWidget {
  const _InputBar({required this.controller, required this.hint, required this.onSend});

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.chatColors;
    final primary = Theme.of(context).colorScheme.primary;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(color: colors.incoming, borderRadius: BorderRadius.circular(24)),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: hint, border: InputBorder.none, filled: false),
                ),
              ),
            ),
            const SizedBox(width: 6),
            CircleAvatar(
              radius: 24,
              backgroundColor: primary,
              child: IconButton(icon: const Icon(Icons.send, color: Colors.white), onPressed: onSend),
            ),
          ],
        ),
      ),
    );
  }
}
