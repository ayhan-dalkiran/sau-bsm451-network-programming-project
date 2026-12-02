import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/crypto/key_store.dart';
import '../core/protocol/packet.dart';
import '../core/protocol/payloads.dart';
import '../data/local_db.dart';
import '../services/chat_client.dart';
import 'remember_store.dart';
import 'servers.dart';

/// Signed-in clients by server id. Each keeps its own connection, so switching servers signs nobody out.
class Sessions {
  const Sessions([this.clients = const {}, this.signedOutElsewhere = const {}]);

  final Map<String, ChatClient> clients;

  /// Servers whose session ended because the account signed in on another device; the sign-in screen says so.
  final Set<String> signedOutElsewhere;
}

class SessionsController extends Notifier<Sessions> {
  final _eventSubs = <String, StreamSubscription<ClientEvent>>{};

  @override
  Sessions build() => const Sessions();

  ServerProfile _server(String serverId) =>
      ref.read(serversProvider).byId(serverId) ?? (throw StateError('Unknown server $serverId'));

  Future<ChatClient> _newClient(String serverId) async {
    final server = _server(serverId);
    return ChatClient(host: server.host, port: server.port, caPem: await server.loadCaPem(), scope: server.id);
  }

  /// With [remember] the credentials are kept for 30 days so the next start signs in by itself.
  /// With [newDevice] the account is first moved to this device ([ChatClient.enrollDevice]); the
  /// screen asks for that after [NoIdentityException] or [ErrorCodes.deviceReplaced].
  Future<void> login(String serverId, String username, String password,
      {bool remember = false, bool newDevice = false}) async {
    final client = await _newClient(serverId);
    if (newDevice) await client.enrollDevice(username, password);
    await client.login(username, password);
    await _applyRemember(serverId, remember, username, password);
    _add(serverId, client);
  }

  Future<void> register(String serverId, String username, String password, {bool remember = false}) async {
    final client = await _newClient(serverId);
    await client.register(username, password);
    await client.login(username, password);
    await _applyRemember(serverId, remember, username, password);
    _add(serverId, client);
  }

  Future<void> _applyRemember(String serverId, bool remember, String username, String password) {
    final store = RememberStore(scope: serverId);
    return remember ? store.save(username, password) : store.clear();
  }

  /// Signs in again on every server with remembered credentials. Waits only for the server on screen;
  /// the others connect in the background.
  Future<void> restoreAll() async {
    final servers = ref.read(serversProvider);
    for (final server in servers.servers) {
      if (server.id != servers.activeId) unawaited(restore(server.id));
    }
    if (servers.activeId != null) await restore(servers.activeId!);
  }

  /// Signs in again with the remembered credentials, if they exist and are younger than 30 days.
  /// A failure for a network reason keeps them for the next try; a refusal (changed password, missing key,
  /// account moved to another device) deletes them.
  Future<void> restore(String serverId) async {
    final store = RememberStore(scope: serverId);
    final saved = await store.load();
    if (saved == null || state.clients.containsKey(serverId)) return;
    try {
      final client = await _newClient(serverId);
      await client.login(saved.username, saved.password);
      _add(serverId, client);
    } on Object catch (e) {
      final replaced = e is ServerError && e.code == ErrorCodes.deviceReplaced;
      final refused = replaced ||
          e is WrongPasswordException ||
          e is NoIdentityException ||
          (e is ServerError && e.code == ErrorCodes.authFailed);
      if (refused) await store.clear();
      if (replaced) state = Sessions(state.clients, {...state.signedOutElsewhere, serverId});
    }
  }

  void _add(String serverId, ChatClient client) {
    final previous = state.clients[serverId];
    _eventSubs.remove(serverId)?.cancel();
    _eventSubs[serverId] = client.events
        .where((e) => e.kind == ClientEventKind.loggedInElsewhere)
        .listen((_) => _onSignedOutElsewhere(serverId, client));
    state = Sessions({...state.clients, serverId: client}, state.signedOutElsewhere.difference({serverId}));
    if (previous != null && !identical(previous, client)) unawaited(previous.logout());
  }

  Future<void> _onSignedOutElsewhere(String serverId, ChatClient client) async {
    if (!identical(state.clients[serverId], client)) return;
    await logout(serverId);
    state = Sessions(state.clients, {...state.signedOutElsewhere, serverId});
  }

  /// Signs out of one server. With [forget] false the remembered credentials stay, for [restore].
  Future<void> logout(String serverId, {bool forget = true}) async {
    final client = state.clients[serverId];
    _eventSubs.remove(serverId)?.cancel();
    state = Sessions(
      {...state.clients}..remove(serverId),
      state.signedOutElsewhere,
    );
    if (forget) await RememberStore(scope: serverId).clear();
    await client?.logout();
  }

  /// After a server's address or CA changed: reconnect with the remembered credentials, if any.
  Future<void> reconnect(String serverId) async {
    if (!state.clients.containsKey(serverId)) return;
    await logout(serverId, forget: false);
    await restore(serverId);
  }
}

final sessionsProvider = NotifierProvider<SessionsController, Sessions>(SessionsController.new);

/// The signed-in client of the server on screen, or null while signed out there.
final sessionProvider = Provider<ChatClient?>((ref) {
  final activeId = ref.watch(serversProvider.select((s) => s.activeId));
  return ref.watch(sessionsProvider.select((s) => s.clients[activeId]));
});

/// Runs once at start-up; the app shows a splash screen until the server on screen is done.
final restoreProvider = FutureProvider<void>((ref) => ref.read(sessionsProvider.notifier).restoreAll());

/// Unread messages on one server, for the badge in the server rail. Zero while signed out there.
final serverUnreadProvider = StreamProvider.autoDispose.family<int, String>((ref, serverId) async* {
  final client = ref.watch(sessionsProvider.select((s) => s.clients[serverId]));
  if (client == null) {
    yield 0;
    return;
  }
  yield await client.db.unreadTotal();
  await for (final _ in client.db.changes) {
    yield await client.db.unreadTotal();
  }
});

/// Every registered user on the server on screen, for starting chats and groups.
final usersProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  final client = ref.watch(sessionProvider);
  if (client == null) return const [];
  return client.listUsers();
});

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
