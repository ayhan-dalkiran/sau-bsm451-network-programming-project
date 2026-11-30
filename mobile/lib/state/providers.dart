import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/crypto/key_store.dart';
import '../core/protocol/packet.dart';
import '../core/protocol/payloads.dart';
import '../data/local_db.dart';
import '../services/chat_client.dart';
import 'remember_store.dart';
import 'settings.dart';

/// The logged-in client, or null while signed out.
class SessionController extends Notifier<ChatClient?> {
  final _remember = RememberStore();

  @override
  ChatClient? build() => null;

  Future<ChatClient> _newClient() async {
    final settings = ref.read(settingsProvider);
    return ChatClient(host: settings.host, port: settings.port, caPem: await settings.loadCaPem());
  }

  /// With [remember] the credentials are kept for 30 days so the next start signs in by itself.
  Future<void> login(String username, String password, {bool remember = false}) async {
    final client = await _newClient();
    await client.login(username, password);
    await _applyRemember(remember, username, password);
    state = client;
  }

  Future<void> register(String username, String password, {bool remember = false}) async {
    final client = await _newClient();
    await client.register(username, password);
    await client.login(username, password);
    await _applyRemember(remember, username, password);
    state = client;
  }

  Future<void> _applyRemember(bool remember, String username, String password) =>
      remember ? _remember.save(username, password) : _remember.clear();

  /// Signs in again with the remembered credentials, if they exist and are younger than 30 days.
  /// A failure for a network reason keeps them for the next try; a refusal (changed password, missing key) deletes them.
  Future<void> restore() async {
    final saved = await _remember.load();
    if (saved == null) return;
    try {
      final client = await _newClient();
      await client.login(saved.username, saved.password);
      state = client;
    } on Object catch (e) {
      final refused = e is WrongPasswordException ||
          e is NoIdentityException ||
          (e is ServerError && e.code == ErrorCodes.authFailed);
      if (refused) await _remember.clear();
    }
  }

  Future<void> logout() async {
    final client = state;
    state = null;
    await _remember.clear();
    await client?.logout();
  }
}

final sessionProvider = NotifierProvider<SessionController, ChatClient?>(SessionController.new);

/// Runs once at start-up; the app shows a splash screen until it is done.
final restoreProvider = FutureProvider<void>((ref) => ref.read(sessionProvider.notifier).restore());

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
