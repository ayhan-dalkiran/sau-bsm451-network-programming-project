import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/local_db.dart';
import '../../l10n/app_localizations.dart';
import '../../services/chat_client.dart';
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
  /// How far from the newest message the list must be scrolled before the jump button shows.
  static const _jumpButtonOffset = 300.0;

  final _input = TextEditingController();
  final _scroll = ScrollController();
  var _showJump = false;

  /// Messages that arrived from others while the list was scrolled up; shown on the jump button.
  var _missed = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _markRead();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _markRead() => ref.read(sessionProvider)?.db.markRead(widget.chatId);

  /// The list is reversed, so offset 0 is the newest message at the bottom.
  void _onScroll() {
    final away = _scroll.offset > _jumpButtonOffset;
    if (away != _showJump || (!away && _missed != 0)) {
      setState(() {
        _showJump = away;
        if (!away) _missed = 0;
      });
    }
  }

  void _jumpToLatest() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _onNewMessages(List<StoredMessage>? before, List<StoredMessage>? after) {
    _markRead();
    final added = (after?.length ?? 0) - (before?.length ?? 0);
    if (_showJump && added > 0 && after!.last.outgoing == false) {
      setState(() => _missed += added);
    }
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    ref.read(sessionProvider)?.sendText(widget.chatId, text);
    _jumpToLatest();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.chatColors;
    final chat = ref.watch(chatsProvider).value?.where((c) => c.id == widget.chatId).firstOrNull;
    final online = ref.watch(onlineProvider).value ?? const <String>{};
    final messages = ref.watch(messagesProvider(widget.chatId)).value ?? const <StoredMessage>[];

    // New messages arrive while the chat is open; they count as read.
    ref.listen(messagesProvider(widget.chatId), (before, after) => _onNewMessages(before?.value, after.value));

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
            Expanded(
              child: Stack(
                children: [
                  _MessageList(
                    controller: _scroll,
                    messages: messages,
                    chat: chat,
                    onRetry: (m) => ref.read(sessionProvider)?.resend(m),
                  ),
                  if (_showJump)
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Badge(
                        isLabelVisible: _missed > 0,
                        label: Text('$_missed'),
                        backgroundColor: Theme.of(context).colorScheme.primary,
                        child: FloatingActionButton.small(
                          heroTag: null,
                          tooltip: l.jumpToLatest,
                          backgroundColor: colors.incoming,
                          foregroundColor: colors.subtle,
                          onPressed: _jumpToLatest,
                          child: const Icon(Icons.keyboard_arrow_down, size: 28),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _InputBar(controller: _input, hint: l.typeMessage, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _MessageList extends StatelessWidget {
  const _MessageList({required this.controller, required this.messages, required this.chat, required this.onRetry});

  final ScrollController controller;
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
      controller: controller,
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
    return DateFormat('dd.MM.yyyy').format(date);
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
                  maxLength: ChatClient.maxMessageLength,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: hint, border: InputBorder.none, filled: false),
                  // Show the counter only when the user is close to the limit.
                  buildCounter: (context, {required currentLength, required isFocused, maxLength}) =>
                      currentLength < ChatClient.maxMessageLength - 50
                          ? null
                          : Text('$currentLength/$maxLength', style: Theme.of(context).textTheme.labelSmall),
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
