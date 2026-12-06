import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../error_text.dart';
import '../widgets/avatar.dart';
import 'chat_screen.dart';
import 'new_group_screen.dart';

/// Start a chat by picking someone from every registered user, or by typing a username,
/// which the server checks. Typing also filters the list.
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key});

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  final _username = TextEditingController();
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _username.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _open(String username) async {
    final client = ref.read(sessionProvider);
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (client == null || username.isEmpty || _busy) return;

    setState(() => _busy = true);
    try {
      final chatId = await client.startChat(username);
      navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => ChatScreen(chatId: chatId)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(l, e))));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final me = ref.watch(sessionProvider)?.username;
    final users = ref.watch(usersProvider);
    final query = _username.text.trim().toLowerCase();
    final shown = (users.value ?? const []).where((u) => u != me && u.contains(query));

    return Scaffold(
      appBar: AppBar(title: Text(l.newChat)),
      body: ListView(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primary,
              child: const Icon(Icons.group_add, color: Colors.white),
            ),
            title: Text(l.newGroup),
            onTap: () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const NewGroupScreen())),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _username,
              autocorrect: false,
              enabled: !_busy,
              textInputAction: TextInputAction.go,
              onSubmitted: (v) => _open(v.trim()),
              decoration: InputDecoration(
                hintText: l.enterUsername,
                prefixIcon: const Icon(Icons.person_search),
                suffixIcon: IconButton(
                  tooltip: l.startChat,
                  icon: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_forward),
                  onPressed: _busy ? null : () => _open(_username.text.trim()),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(l.users, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w500)),
          ),
          if (users.isLoading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          for (final user in shown)
            ListTile(
              leading: Avatar(name: user),
              title: Text(user),
              onTap: () => _open(user),
            ),
        ],
      ),
    );
  }
}
