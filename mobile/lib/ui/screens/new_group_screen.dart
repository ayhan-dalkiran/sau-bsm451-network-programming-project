import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../error_text.dart';
import '../widgets/avatar.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart' show sortUsers;

/// Name a group and tick its members in the list of every registered user, or add one by username.
/// The creator is added by the server.
class NewGroupScreen extends ConsumerStatefulWidget {
  const NewGroupScreen({super.key});

  @override
  ConsumerState<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends ConsumerState<NewGroupScreen> {
  final _name = TextEditingController();
  final _member = TextEditingController();
  final _members = <String>[];
  var _busy = false;
  var _checking = false;

  @override
  void initState() {
    super.initState();
    _member.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _member.dispose();
    super.dispose();
  }

  /// Adds a member once the server confirms the user exists, so a typo cannot end up in the group.
  /// People picked from the user list are known to exist and skip the check.
  Future<void> _add(String username, {bool known = false}) async {
    final user = username.trim();
    final client = ref.read(sessionProvider);
    if (client == null || user.isEmpty || user == client.username || _members.contains(user) || _checking) return;

    if (!known) {
      final l = AppLocalizations.of(context);
      final messenger = ScaffoldMessenger.of(context);
      setState(() => _checking = true);
      try {
        await client.verifyUser(user);
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(errorText(l, e))));
        return;
      } finally {
        if (mounted) setState(() => _checking = false);
      }
      if (!mounted) return;
    }
    setState(() => _members.add(user));
    _member.clear();
  }

  Future<void> _create() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final client = ref.read(sessionProvider);
    if (client == null || _busy) return;
    if (_name.text.trim().isEmpty || _members.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.groupNeedsMembers)));
      return;
    }

    setState(() => _busy = true);
    try {
      final chatId = await client.createGroup(_name.text, _members);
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
    final online = ref.watch(onlineProvider).value ?? const <String>{};
    final users = ref.watch(usersProvider);
    final query = _member.text.trim().toLowerCase();
    final shown = sortUsers((users.value ?? const []).where((u) => u != me && u.contains(query)), online);

    return Scaffold(
      appBar: AppBar(title: Text(l.newGroup)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(controller: _name, maxLength: 64, decoration: InputDecoration(labelText: l.groupName)),
          const SizedBox(height: 8),
          TextField(
            controller: _member,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: _add,
            decoration: InputDecoration(
              hintText: l.addMemberHint,
              prefixIcon: const Icon(Icons.person_add_alt),
              suffixIcon: _checking
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(icon: const Icon(Icons.add), onPressed: () => _add(_member.text)),
            ),
          ),
          const SizedBox(height: 16),
          Text('${l.members} (${_members.length})', style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: [
              for (final u in _members)
                InputChip(label: Text(u), onDeleted: () => setState(() => _members.remove(u))),
            ],
          ),
          const SizedBox(height: 16),
          Text(l.users, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          if (users.isLoading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          for (final u in shown)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Avatar(name: u, online: online.contains(u)),
              title: Text(u),
              value: _members.contains(u),
              onChanged: (checked) => checked == true
                  ? _add(u, known: true)
                  : setState(() => _members.remove(u)),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _busy ? null : _create,
        child: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
            : const Icon(Icons.check),
      ),
    );
  }
}
