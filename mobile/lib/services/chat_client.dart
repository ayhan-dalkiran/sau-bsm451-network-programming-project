import 'dart:async';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show RSAPrivateKey;
import 'package:uuid/uuid.dart';

import '../core/crypto/cert_verifier.dart';
import '../core/crypto/key_store.dart';
import '../core/crypto/message_crypto.dart';
import '../core/crypto/message_signing.dart';
import '../core/crypto/rsa_keys.dart';
import '../core/net/chat_connection.dart';
import '../core/protocol/packet.dart';
import '../core/protocol/payloads.dart';
import '../data/local_db.dart';

enum ConnectionStatus { offline, connecting, online, reconnecting }

enum ClientEventKind { loggedInElsewhere, sendFailed }

/// Something the UI should tell the user about. [detail] is a server error code for [sendFailed].
class ClientEvent {
  const ClientEvent(this.kind, [this.detail]);
  final ClientEventKind kind;
  final String? detail;
}

/// This device holds no key for the username, for example because it was registered on another device.
/// [ChatClient.enrollDevice] moves the account to this device.
class NoIdentityException implements Exception {
  const NoIdentityException();
}

/// The client side of the protocol (UML class ChatClient): register, log in, send and receive
/// end-to-end encrypted messages, and keep the local history in [LocalDb].
///
/// [scope] keeps this server's keys and history apart from other servers' (see [KeyStore]).
class ChatClient {
  ChatClient({required this.host, required this.port, required this.caPem, required this.scope, KeyStore? keyStore})
      : _keyStore = keyStore ?? KeyStore(scope: scope),
        _verifier = CertVerifier(caPem);

  final String host;
  final int port;
  final String caPem;
  final String scope;
  final KeyStore _keyStore;
  final CertVerifier _verifier;

  /// Longest text message a user may send, in user-visible characters.
  static const maxMessageLength = 512;

  static const _uuid = Uuid();

  final _statusController = StreamController<ConnectionStatus>.broadcast();
  final _eventController = StreamController<ClientEvent>.broadcast();

  /// Verified certificates by username, with the PEM they came from. An entry goes stale when its owner moves
  /// to a new device: [_verifySender] and [_transmit] notice that and fetch the certificate again.
  final _certs = <String, ({String pem, ParsedCertificate cert})>{};

  ChatConnection? _conn;
  StreamSubscription<Packet>? _pushSub;
  Identity? _identity;
  RSAPrivateKey? _privateKey;
  String? _password;
  LocalDb? _db;
  var _status = ConnectionStatus.offline;
  var _inbox = Future<void>.value();
  var _stopping = false;

  ConnectionStatus get status => _status;
  Stream<ConnectionStatus> get statusChanges => _statusController.stream;
  Stream<ClientEvent> get events => _eventController.stream;

  String get username => _identity!.username;
  LocalDb get db => _db!;

  /// docs/uml/01-registration.puml: key pair on the device, CSR, certificate from the CA.
  Future<void> register(String username, String password) => _issueIdentity(PacketType.register, username, password);

  /// Moves an existing account to this device: a new key pair whose certificate replaces the old one.
  /// The other device is signed out and cannot log in again. Its history stays there, and messages
  /// still waiting for it were encrypted for the old key, so they arrive here as unreadable.
  Future<void> enrollDevice(String username, String password) =>
      _issueIdentity(PacketType.enrollDevice, username, password);

  Future<void> _issueIdentity(PacketType type, String username, String password) async {
    final keys = await generateRsaKeyPair();
    final conn = ChatConnection(host: host, port: port, caPem: caPem);
    await conn.connect();
    try {
      final reply = await conn.request(type, {
        'username': username,
        'password': password,
        'csrPem': createCsr(username, keys),
      });
      final certPem = reply.payload['certificatePem'] as String;
      _verifier.verify(certPem, username);
      await _keyStore.save(Identity(username, certPem, privateKeyToPem(keys.privateKey)), password);
    } finally {
      await conn.close();
    }
  }

  /// docs/uml/02-login.puml. Throws [WrongPasswordException], [NoIdentityException] or [ServerError].
  Future<void> login(String username, String password) async {
    final identity = await _keyStore.unlock(username, password);
    if (identity == null) throw const NoIdentityException();

    _identity = identity;
    _privateKey = identity.privateKey;
    _password = password;
    _stopping = false;
    _db = await LocalDb.open(username, scope: scope);
    _trust(username, identity.certificatePem);
    await _db!.upsertChat(Chat.broadcastId, ChatKind.broadcast, '*');

    try {
      _setStatus(ConnectionStatus.connecting);
      await _connectAndLogin();
    } catch (_) {
      await _teardown();
      rethrow;
    }
  }

  Future<void> logout() async {
    _stopping = true;
    try {
      _conn?.send(PacketType.logout);
    } catch (_) {
      // Already disconnected; nothing to tell the server.
    }
    await _teardown();
  }

  Future<void> _teardown() async {
    await _pushSub?.cancel();
    await _conn?.close();
    _conn = null;
    await _db?.close();
    _db = null;
    _certs.clear();
    _password = null;
    _setStatus(ConnectionStatus.offline);
  }

  Future<void> _connectAndLogin() async {
    final identity = _identity!;
    final conn = ChatConnection(host: host, port: port, caPem: caPem);
    await conn.connect(certificatePem: identity.certificatePem, privateKeyPem: identity.privateKeyPem);

    // Subscribe first: PENDING and the stored messages follow LOGIN_OK immediately.
    await _pushSub?.cancel();
    _pushSub = conn.pushes.listen(_onPush);
    try {
      await conn.request(PacketType.login, {'username': identity.username, 'password': _password});
    } catch (_) {
      await conn.close();
      rethrow;
    }

    _conn = conn;
    _setStatus(ConnectionStatus.online);
    unawaited(conn.closed.then((_) => _onConnectionLost(conn)));
    unawaited(refreshGroups().catchError((_) {}));
  }

  Future<void> _onConnectionLost(ChatConnection lost) async {
    if (_stopping || !identical(lost, _conn)) return;
    _setStatus(ConnectionStatus.reconnecting);

    var delay = const Duration(seconds: 2);
    while (!_stopping) {
      await Future<void>.delayed(delay);
      if (_stopping) return;
      try {
        await _connectAndLogin();
        return;
      } on ServerError catch (e) {
        if (e.code == ErrorCodes.authFailed) {
          _setStatus(ConnectionStatus.offline);
          return;
        }
        if (e.code == ErrorCodes.deviceReplaced) {
          // The account moved to another device while this one was offline.
          _stopping = true;
          _setStatus(ConnectionStatus.offline);
          _eventController.add(const ClientEvent(ClientEventKind.loggedInElsewhere));
          return;
        }
      } catch (_) {
        // Network still down; try again.
      }
      delay = Duration(seconds: (delay.inSeconds * 2).clamp(2, 30));
    }
  }

  void _setStatus(ConnectionStatus value) {
    _status = value;
    _statusController.add(value);
  }

  // ---- Receiving ----

  void _onPush(Packet packet) {
    switch (packet.type) {
      case PacketType.deliver:
        // One at a time and in order: each message may need a certificate lookup first.
        final message = DeliverMessage.fromJson(packet.payload);
        _inbox = _inbox.then((_) => _handleDeliver(message)).catchError((_) {});
      case PacketType.error:
        if (packet.payload['code'] == ErrorCodes.loggedInElsewhere) {
          _stopping = true;
          _eventController.add(const ClientEvent(ClientEventKind.loggedInElsewhere));
        }
      default:
        break;
    }
  }

  /// docs/uml/06-offline-delivery.puml: verify, decrypt, store, then ACK.
  Future<void> _handleDeliver(DeliverMessage m) async {
    final chatId = switch (m.type) {
      MessageType.direct => Chat.directId(m.from),
      MessageType.group => 'g:${m.target}',
      MessageType.broadcast => Chat.broadcastId,
    };

    var body = '';
    var status = MessageStatus.sent;
    try {
      if (MessageSigning.contentHash(m.ciphertext, m.iv) != m.contentHash) {
        throw const CertificateException('Content hash mismatch.');
      }
      final signedData = MessageSigning.buildSignedData(m.type, m.target, m.ciphertext, m.iv, m.timestamp);
      if (!await _verifySender(m.from, signedData, m.signature)) {
        throw const CertificateException('Bad signature.');
      }
      body = MessageCrypto.decrypt(_privateKey!, m.wrappedKey, m.ciphertext, m.iv);
    } catch (_) {
      // Keep a visible placeholder and ACK anyway, otherwise the server resends it at every login.
      status = MessageStatus.unreadable;
    }

    await _ensureChat(chatId, m);
    await _db!.insertMessage(
      StoredMessage(
        id: m.messageId,
        chatId: chatId,
        sender: m.from,
        body: body,
        ts: m.timestamp,
        outgoing: false,
        status: status,
      ),
      countUnread: true,
    );
    try {
      _conn?.send(PacketType.ack, {'messageId': m.messageId});
    } catch (_) {
      // Connection dropped; the server resends the message at the next login and we deduplicate it.
    }
  }

  Future<void> _ensureChat(String chatId, DeliverMessage m) async {
    if (await _db!.chat(chatId) != null) return;
    switch (m.type) {
      case MessageType.direct:
        await _db!.upsertChat(chatId, ChatKind.direct, m.from);
      case MessageType.group:
        try {
          await refreshGroups();
        } catch (_) {}
        if (await _db!.chat(chatId) == null) {
          await _db!.upsertChat(chatId, ChatKind.group, 'Group ${m.target}');
        }
      case MessageType.broadcast:
        await _db!.upsertChat(chatId, ChatKind.broadcast, '*');
    }
  }

  /// Checks [signature] with [user]'s certificate. When a cached certificate does not verify it, [user] may
  /// have moved to a new device since it was cached, so the certificate is fetched once more and tried again.
  Future<bool> _verifySender(String user, Uint8List signedData, Uint8List signature) async {
    final wasCached = _certs.containsKey(user);
    if (MessageSigning.verify((await _certFor(user)).publicKey, signedData, signature)) return true;
    if (!wasCached || user == username) return false;
    _certs.remove(user);
    return MessageSigning.verify((await _certFor(user)).publicKey, signedData, signature);
  }

  // ---- Directory ----

  Future<ParsedCertificate> _certFor(String user) async {
    final cached = _certs[user];
    if (cached != null) return cached.cert;
    final reply = await _conn!.request(PacketType.getCert, {'username': user});
    return _trust(user, reply.payload['certificatePem'] as String);
  }

  /// Verifies [pem] for [user] and caches it. A certificate that differs from the cached one (the user
  /// moved to another device) replaces it.
  ParsedCertificate _trust(String user, String pem) {
    final cached = _certs[user];
    if (cached != null && cached.pem == pem) return cached.cert;
    final cert = _verifier.verify(pem, user);
    _certs[user] = (pem: pem, cert: cert);
    return cert;
  }

  /// Verifies the certificates the server sent with a member list.
  Map<String, ParsedCertificate> _verified(Object? users) => {
        for (final u in (users as List).cast<Map<String, dynamic>>().map(UserCertificate.fromJson))
          u.username: _trust(u.username, u.certificatePem),
      };

  /// Every registered username on the server, online or not, the caller included.
  Future<List<String>> listUsers() async {
    final reply = await _conn!.request(PacketType.getUsers);
    return (reply.payload['users'] as List).cast<String>();
  }

  Future<void> refreshGroups() async {
    final reply = await _conn!.request(PacketType.getGroups);
    for (final g in (reply.payload['groups'] as List).cast<Map<String, dynamic>>().map(GroupInfo.fromJson)) {
      await _db!.upsertChat(Chat.groupId(g.groupId), ChatKind.group, g.name, members: g.members);
    }
  }

  /// Checks that [user] exists (GET_CERT) without opening a chat. Throws [ServerError] USER_NOT_FOUND.
  Future<void> verifyUser(String user) async {
    await _certFor(user);
  }

  /// Checks that [user] exists (GET_CERT) and opens a chat with them. Throws [ServerError] USER_NOT_FOUND.
  Future<String> startChat(String user) async {
    await _certFor(user);
    final id = Chat.directId(user);
    await _db!.upsertChat(id, ChatKind.direct, user);
    return id;
  }

  Future<String> createGroup(String name, List<String> members) async {
    final reply = await _conn!.request(PacketType.createGroup, {'name': name, 'members': members});
    final groupId = reply.payload['groupId'] as int;
    await _db!.upsertChat(Chat.groupId(groupId), ChatKind.group, name.trim(), members: {...members, username}.toList());
    return Chat.groupId(groupId);
  }

  // ---- Sending ----

  /// Stores the message locally first, then sends it. A failure is recorded on the message
  /// and reported through [events]; call [resend] to try again.
  Future<void> sendText(String chatId, String text) async {
    final message = StoredMessage(
      id: _uuid.v4(),
      chatId: chatId,
      sender: username,
      body: text,
      ts: DateTime.now().millisecondsSinceEpoch,
      outgoing: true,
      status: MessageStatus.sending,
    );
    await _db!.insertMessage(message, countUnread: false);
    await _deliver(message);
  }

  Future<void> resend(StoredMessage message) async {
    await _db!.setStatus(message.id, MessageStatus.sending);
    await _deliver(message);
  }

  Future<void> _deliver(StoredMessage message) async {
    try {
      await _transmit(message);
      await _db!.setStatus(message.id, MessageStatus.sent);
    } catch (e) {
      await _db!.setStatus(message.id, MessageStatus.failed);
      _eventController.add(ClientEvent(ClientEventKind.sendFailed, e is ServerError ? e.code : null));
    }
  }

  /// The server rejects keys that no longer fit the recipients: MEMBERS_CHANGED when someone joined or left
  /// the group, CERT_CHANGED when someone moved to a new device after we cached their certificate. Either way
  /// the certificates are fetched again and the message is encrypted once more, once.
  Future<void> _transmit(StoredMessage m) async {
    for (var attempt = 0;; attempt++) {
      try {
        await _transmitOnce(m);
        return;
      } on ServerError catch (e) {
        if (attempt > 0 || (e.code != ErrorCodes.certChanged && e.code != ErrorCodes.membersChanged)) rethrow;
        if (e.code == ErrorCodes.certChanged) _certs.removeWhere((user, _) => user != username);
      }
    }
  }

  Future<void> _transmitOnce(StoredMessage m) async {
    final chat = (await _db!.chat(m.chatId))!;
    final mine = _certs[username]!.cert;

    switch (chat.kind) {
      case ChatKind.direct:
        final peer = m.chatId.substring(2);
        final recipients = {username: mine, peer: await _certFor(peer)};
        await _encryptAndSend(PacketType.sendDirect, MessageType.direct, peer, m, recipients);
      case ChatKind.group:
        final groupId = m.chatId.substring(2);
        final members = await _conn!.request(PacketType.getGroupMembers, {'groupId': int.parse(groupId)});
        await _encryptAndSend(PacketType.sendGroup, MessageType.group, groupId, m, _verified(members.payload['members']));
      case ChatKind.broadcast:
        // Encrypted for every registered user; the server keeps only those connected now (docs/uml/05).
        // A certificate that does not verify, such as an expired one, belongs to someone who cannot log in,
        // so that user is left out instead of failing the whole broadcast.
        final reply = await _conn!.request(PacketType.getCerts);
        final recipients = <String, ParsedCertificate>{};
        for (final u in (reply.payload['users'] as List).cast<Map<String, dynamic>>().map(UserCertificate.fromJson)) {
          try {
            recipients[u.username] = _trust(u.username, u.certificatePem);
          } on CertificateException {
            // Not a recipient.
          }
        }
        recipients[username] = mine;
        await _encryptAndSend(PacketType.sendBroadcast, MessageType.broadcast, '*', m, recipients);
    }
  }

  Future<void> _encryptAndSend(PacketType packetType, MessageType type, String target, StoredMessage m,
      Map<String, ParsedCertificate> recipients) async {
    final encrypted = MessageCrypto.encrypt(m.body, recipients.map((user, cert) => MapEntry(user, cert.publicKey)));
    final signature = MessageSigning.sign(
      _privateKey!,
      MessageSigning.buildSignedData(type, target, encrypted.ciphertext, encrypted.iv, m.ts),
    );
    await _conn!.request(
      packetType,
      SendMessageRequest(
        messageId: m.id,
        target: target,
        ciphertext: encrypted.ciphertext,
        iv: encrypted.iv,
        wrappedKeys: encrypted.wrappedKeys,
        certFingerprints: recipients.map((user, cert) => MapEntry(user, cert.fingerprint)),
        signature: signature,
        timestamp: m.ts,
      ).toJson(),
    );
  }
}
