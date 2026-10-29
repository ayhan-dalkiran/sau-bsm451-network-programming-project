import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_db.dart';
import '../services/chat_client.dart';
import 'settings.dart';

/// The logged-in client, or null while signed out.
class SessionController extends Notifier<ChatClient?> {
  @override
  ChatClient? build() => null;

  Future<ChatClient> _newClient() async {
    final settings = ref.read(settingsProvider);
    return ChatClient(host: settings.host, port: settings.port, caPem: await settings.loadCaPem());
  }

  Future<void> login(String username, String password) async {
    final client = await _newClient();
    await client.login(username, password);
    state = client;
  }

  Future<void> register(String username, String password) async {
    final client = await _newClient();
    await client.register(username, password);
    await client.login(username, password);
    state = client;
  }

  Future<void> logout() async {
    final client = state;
    state = null;
    await client?.logout();
  }
}

final sessionProvider = NotifierProvider<SessionController, ChatClient?>(SessionController.new);

final chatsProvider = StreamProvider.autoDispose<List<Chat>>((ref) async* {
  final client = ref.watch(sessionProvider);
  if (client == null) return;
  yield await client.db.chats();
  await for (final _ in client.db.changes) {
    yield await client.db.chats();
  }
});

final messagesProvider = StreamProvider.autoDispose.family<List<StoredMessage>, String>((ref, chatId) async* {
  final client = ref.watch(sessionProvider);
  if (client == null) return;
  yield await client.db.messages(chatId);
  await for (final _ in client.db.changes) {
    yield await client.db.messages(chatId);
  }
});

final onlineProvider = StreamProvider.autoDispose<Set<String>>((ref) async* {
  final client = ref.watch(sessionProvider);
  if (client == null) return;
  yield client.onlineUsers;
  yield* client.onlineChanges;
});

final statusProvider = StreamProvider.autoDispose<ConnectionStatus>((ref) async* {
  final client = ref.watch(sessionProvider);
  if (client == null) return;
  yield client.status;
  yield* client.statusChanges;
});

final eventsProvider = StreamProvider.autoDispose<ClientEvent>((ref) {
  final client = ref.watch(sessionProvider);
  return client == null ? const Stream.empty() : client.events;
});
