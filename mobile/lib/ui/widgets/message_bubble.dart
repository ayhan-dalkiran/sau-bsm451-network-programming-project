import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../data/local_db.dart';
import '../../l10n/app_localizations.dart';
import '../theme.dart';
import 'avatar.dart';

/// One chat bubble: green on the right for our messages, white or dark grey on the left for others.
class MessageBubble extends StatelessWidget {
  const MessageBubble({super.key, required this.message, this.showSender = false, this.onRetry});

  final StoredMessage message;

  /// Group and broadcast chats show who wrote an incoming message.
  final bool showSender;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.chatColors;
    final l = AppLocalizations.of(context);
    final out = message.outgoing;
    final unreadable = message.status == MessageStatus.unreadable;
    final textColor = Theme.of(context).colorScheme.onSurface;

    final time = DateFormat.Hm().format(DateTime.fromMillisecondsSinceEpoch(message.ts));
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
      decoration: BoxDecoration(
        color: out ? colors.outgoing : colors.incoming,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(10),
          topRight: const Radius.circular(10),
          bottomLeft: Radius.circular(out ? 10 : 2),
          bottomRight: Radius.circular(out ? 2 : 10),
        ),
      ),
      // IntrinsicWidth shrinks the bubble to its text, as on WhatsApp, instead of always taking the max width.
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showSender && !out)
              Text(message.sender,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _senderColor(message.sender))),
            Text(
              unreadable ? l.messageUnreadable : message.body,
              style: TextStyle(
                fontSize: 15.5,
                color: unreadable ? colors.subtle : textColor,
                fontStyle: unreadable ? FontStyle.italic : FontStyle.normal,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(time, style: TextStyle(fontSize: 11, color: colors.subtle)),
                if (out) ...[const SizedBox(width: 3), _StatusIcon(message.status, colors)],
              ],
            ),
            if (message.status == MessageStatus.failed)
              Text(l.sendFailedTap, textAlign: TextAlign.end, style: const TextStyle(fontSize: 11, color: Colors.redAccent)),
          ],
        ),
      ),
    );

    return Align(
      alignment: out ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: message.status == MessageStatus.failed ? GestureDetector(onTap: onRetry, child: bubble) : bubble,
      ),
    );
  }

  Color _senderColor(String name) => Avatar.palette[name.codeUnits.fold(0, (a, b) => a + b) % Avatar.palette.length];
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon(this.status, this.colors);

  final MessageStatus status;
  final ChatColors colors;

  @override
  Widget build(BuildContext context) => switch (status) {
        MessageStatus.sending => Icon(Icons.schedule, size: 14, color: colors.subtle),
        MessageStatus.sent => Icon(Icons.done, size: 15, color: colors.subtle),
        MessageStatus.failed => const Icon(Icons.error_outline, size: 15, color: Colors.redAccent),
        MessageStatus.unreadable => const SizedBox.shrink(),
      };
}
