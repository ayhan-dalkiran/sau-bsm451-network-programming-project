import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../error_text.dart';
import 'chat_screen.dart';

/// Name a group and add members by username. The creator is added by the server.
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

  @override
  void dispose() {
    _name.dispose();
    _member.dispose();
    super.dispose();
  }

  void _add(String username) {
    final user = username.trim();
    final me = ref.read(sessionProvider)?.username;
    if (user.isEmpty || user == me || _members.contains(user)) return;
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
    final suggestions = (ref.watch(onlineProvider).value ?? const <String>{})
        .where((u) => u != me && !_members.contains(u))
        .toList()
      ..sort();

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
              suffixIcon: IconButton(icon: const Icon(Icons.add), onPressed: () => _add(_member.text)),
            ),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(l.onlineNow, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
            Wrap(
              spacing: 8,
              children: [for (final u in suggestions) ActionChip(label: Text(u), onPressed: () => _add(u))],
            ),
          ],
          const SizedBox(height: 16),
          Text('${l.members} (${_members.length})', style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: [
              for (final u in _members)
                InputChip(label: Text(u), onDeleted: () => setState(() => _members.remove(u))),
            ],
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
