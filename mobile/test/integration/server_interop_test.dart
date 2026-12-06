// Talks to a real SecureChat server. Skipped unless SECURECHAT_CONFIG points at the server's
// securechat-server.json (address, port and CA, read like the app's "Import from file"):
//   $env:SECURECHAT_CONFIG="..\server\data\securechat-server.json"; flutter test test/integration
// or SECURECHAT_CA points at its ca.crt; then SECURECHAT_HOST and SECURECHAT_PORT override 127.0.0.1:9000.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' show RSAPrivateKey;
import 'package:securechat_mobile/core/crypto/cert_verifier.dart';
import 'package:securechat_mobile/core/crypto/message_crypto.dart';
import 'package:securechat_mobile/core/crypto/message_signing.dart';
import 'package:securechat_mobile/core/crypto/rsa_keys.dart';
import 'package:securechat_mobile/core/net/chat_connection.dart';
import 'package:securechat_mobile/core/protocol/packet.dart';
import 'package:securechat_mobile/core/protocol/payloads.dart';
import 'package:securechat_mobile/state/servers.dart';
import 'package:uuid/uuid.dart';

final _configPath = Platform.environment['SECURECHAT_CONFIG'];
final _config = _configPath == null ? null : ServerConfigFile.tryParse(File(_configPath!).readAsStringSync());
final _caPath = Platform.environment['SECURECHAT_CA'];
final _configured = _config != null || _caPath != null;
final _host = _config?.host ?? Platform.environment['SECURECHAT_HOST'] ?? '127.0.0.1';
final _port = _config?.port ?? int.parse(Platform.environment['SECURECHAT_PORT'] ?? '9000');

final _sendTo = Platform.environment['SECURECHAT_SEND_TO'];

class _User {
  _User(this.name, RsaKeyPair this.keys, this.certPem);

  /// Someone we only know by certificate (a recipient); we hold no private key for them.
  _User.recipient(this.name, this.certPem) : keys = null;

  final String name;
  final RsaKeyPair? keys;
  final String certPem;
  late ChatConnection conn;
  final inbox = <DeliverMessage>[];

  RSAPrivateKey get key => keys!.privateKey;
}

void main() {
  late String caPem;
  late CertVerifier verifier;

  setUpAll(() {
    if (!_configured) return;
    caPem = _config?.caPem ?? File(_caPath!).readAsStringSync();
    verifier = CertVerifier(caPem);
  });

  /// REGISTER, or with [newDevice] ENROLL_DEVICE: a fresh key for an existing account.
  Future<_User> register(String name, {bool newDevice = false}) async {
    final keys = await generateRsaKeyPair();
    final conn = ChatConnection(host: _host, port: _port, caPem: caPem);
    await conn.connect();
    try {
      final reply = await conn.request(newDevice ? PacketType.enrollDevice : PacketType.register, {
        'username': name,
        'password': 'correct-horse',
        'csrPem': createCsr(name, keys),
      });
      final certPem = reply.payload['certificatePem'] as String;
      verifier.verify(certPem, name); // our verifier accepts the CA's signature
      return _User(name, keys, certPem);
    } finally {
      await conn.close();
    }
  }

  Future<void> login(_User u) async {
    u.conn = ChatConnection(host: _host, port: _port, caPem: caPem);
    await u.conn.connect(certificatePem: u.certPem, privateKeyPem: privateKeyToPem(u.key));
    u.conn.pushes.listen((p) {
      if (p.type == PacketType.deliver) u.inbox.add(DeliverMessage.fromJson(p.payload));
    });
    final reply = await u.conn.request(PacketType.login, {'username': u.name, 'password': 'correct-horse'});
    expect(reply.type, PacketType.loginOk);
  }

  Future<DeliverMessage> received(_User u, int count) async {
    for (var i = 0; i < 100 && u.inbox.length < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(u.inbox.length, greaterThanOrEqualTo(count), reason: '${u.name} never received message #$count');
    return u.inbox[count - 1];
  }

  /// Verifies the signature and content hash like ChatClient does, then decrypts.
  String open(_User receiver, DeliverMessage m, String senderCertPem) {
    expect(MessageSigning.contentHash(m.ciphertext, m.iv), m.contentHash);
    final sender = verifier.verify(senderCertPem, m.from);
    final signed = MessageSigning.buildSignedData(m.type, m.target, m.ciphertext, m.iv, m.timestamp);
    expect(MessageSigning.verify(sender.publicKey, signed, m.signature), isTrue, reason: 'signature');
    return MessageCrypto.decrypt(receiver.key, m.wrappedKey, m.ciphertext, m.iv);
  }

  SendMessageRequest build(_User sender, MessageType type, String target, String text, List<_User> recipients) {
    final certs = {for (final u in recipients) u.name: verifier.verify(u.certPem, u.name)};
    final enc = MessageCrypto.encrypt(text, certs.map((name, c) => MapEntry(name, c.publicKey)));
    final ts = DateTime.now().millisecondsSinceEpoch;
    final sig = MessageSigning.sign(sender.key, MessageSigning.buildSignedData(type, target, enc.ciphertext, enc.iv, ts));
    return SendMessageRequest(
      messageId: const Uuid().v4(),
      target: target,
      ciphertext: enc.ciphertext,
      iv: enc.iv,
      wrappedKeys: enc.wrappedKeys,
      certFingerprints: certs.map((name, c) => MapEntry(name, c.fingerprint)),
      signature: sig,
      timestamp: ts,
    );
  }

  group('against a real server', skip: _configured ? null : 'set SECURECHAT_CONFIG or SECURECHAT_CA to run', () {
    final suffix = Random().nextInt(1 << 20).toRadixString(36);
    late _User alice;
    late _User bob;

    test('register issues a certificate our verifier accepts', () async {
      alice = await register('alice_$suffix');
      bob = await register('bob_$suffix');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('mutual TLS login with a PEM key written by basic_utils', () async {
      await login(alice);
      await login(bob);
    });

    test('direct message: server accepts our OAEP/PSS and the receiver can open it', () async {
      final request = build(alice, MessageType.direct, bob.name, 'merhaba bob 👋', [alice, bob]);
      final sent = await alice.conn.request(PacketType.sendDirect, request.toJson());
      expect(sent.type, PacketType.sent);

      final m = await received(bob, 1);
      expect(open(bob, m, alice.certPem), 'merhaba bob 👋');
      bob.conn.send(PacketType.ack, {'messageId': m.messageId});
    });

    test('group message reaches the other member', () async {
      final created = await alice.conn.request(PacketType.createGroup, {'name': 'proje', 'members': [bob.name]});
      final groupId = created.payload['groupId'] as int;

      final request = build(alice, MessageType.group, '$groupId', 'toplantı 15:00', [alice, bob]);
      await alice.conn.request(PacketType.sendGroup, request.toJson());

      final m = await received(bob, 2);
      expect(m.type, MessageType.group);
      expect(open(bob, m, alice.certPem), 'toplantı 15:00');
    });

    test('broadcast reaches online users', () async {
      // GET_CERTS lists every registered user; the server keeps the ones who are online.
      final certs = await alice.conn.request(PacketType.getCerts);
      final names = (certs.payload['users'] as List).map((u) => (u as Map)['username']);
      expect(names, containsAll([alice.name, bob.name]));

      final request = build(alice, MessageType.broadcast, '*', 'herkese duyuru', [alice, bob]);
      await alice.conn.request(PacketType.sendBroadcast, request.toJson());

      final m = await received(bob, 3);
      expect(m.type, MessageType.broadcast);
      expect(open(bob, m, alice.certPem), 'herkese duyuru');
    });

    test('a message to an offline user is delivered at the next login', () async {
      await bob.conn.close();
      bob.inbox.clear();

      final request = build(alice, MessageType.direct, bob.name, 'çevrimdışıyken yazdım', [alice, bob]);
      await alice.conn.request(PacketType.sendDirect, request.toJson());

      await login(bob);

      // Bob never ACKed the group and broadcast messages, so the server resends them first (oldest first),
      // then the one written while he was offline.
      final m = await received(bob, 3);
      expect(bob.inbox.map((x) => x.type), [MessageType.group, MessageType.broadcast, MessageType.direct]);
      expect(open(bob, m, alice.certPem), 'çevrimdışıyken yazdım');
    });

    test('a wrong password is refused', () async {
      final conn = ChatConnection(host: _host, port: _port, caPem: caPem);
      await conn.connect(certificatePem: alice.certPem, privateKeyPem: privateKeyToPem(alice.key));
      await expectLater(
        conn.request(PacketType.login, {'username': alice.name, 'password': 'wrong-password'}),
        throwsA(isA<ServerError>().having((e) => e.code, 'code', ErrorCodes.authFailed)),
      );
      await conn.close();
    });

    test('GET_USERS lists users who are offline too', () async {
      final carol = await register('carol_$suffix');
      final reply = await alice.conn.request(PacketType.getUsers);
      expect(reply.payload['users'] as List, containsAll([alice.name, bob.name, carol.name]));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a new device takes over the account and the old one is signed out', () async {
      final oldBob = bob;
      final kicked = oldBob.conn.pushes
          .firstWhere((p) => p.type == PacketType.error)
          .then((p) => p.payload['code'] as String);

      bob = await register(oldBob.name, newDevice: true);
      expect(await kicked, ErrorCodes.loggedInElsewhere);
      await login(bob);

      final conn = ChatConnection(host: _host, port: _port, caPem: caPem);
      await conn.connect(certificatePem: oldBob.certPem, privateKeyPem: privateKeyToPem(oldBob.key));
      await expectLater(
        conn.request(PacketType.login, {'username': oldBob.name, 'password': 'correct-horse'}),
        throwsA(isA<ServerError>().having((e) => e.code, 'code', ErrorCodes.deviceReplaced)),
      );
      await conn.close();

      // A message encrypted for the old phone's key is refused, so it never reaches the new phone unreadable.
      await expectLater(
        alice.conn.request(PacketType.sendDirect, build(alice, MessageType.direct, bob.name, 'eski anahtar', [alice, oldBob]).toJson()),
        throwsA(isA<ServerError>().having((e) => e.code, 'code', ErrorCodes.certChanged)),
      );

      // Alice now gets the new certificate and can write to the new device.
      final cert = await alice.conn.request(PacketType.getCert, {'username': bob.name});
      expect(cert.payload['certificatePem'], bob.certPem);
      final request = build(alice, MessageType.direct, bob.name, 'yeni telefon?', [alice, bob]);
      await alice.conn.request(PacketType.sendDirect, request.toJson());
      // Messages the old device never ACKed arrive first, encrypted for the old key; find ours.
      for (var i = 0; i < 100 && !bob.inbox.any((m) => m.messageId == request.messageId); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final m = bob.inbox.firstWhere((m) => m.messageId == request.messageId);
      expect(open(bob, m, alice.certPem), 'yeni telefon?');
    }, timeout: const Timeout(Duration(minutes: 2)));

    tearDownAll(() async {
      await alice.conn.close();
      await bob.conn.close();
    });
  });

  // Demo helper: a second person writes to an account that is logged in on the emulator or a phone.
  //   $env:SECURECHAT_SEND_TO="emu_ali"; flutter test test/integration --plain-name "peer"
  group('peer for a manual demo', skip: !_configured || _sendTo == null ? 'set SECURECHAT_SEND_TO to run' : null, () {
    test('sends a direct and a group message to $_sendTo', () async {
      final peer = await register('peer_${Random().nextInt(1 << 20).toRadixString(36)}');
      await login(peer);

      final cert = await peer.conn.request(PacketType.getCert, {'username': _sendTo});
      final target = _User.recipient(_sendTo!, cert.payload['certificatePem'] as String);

      final direct = build(peer, MessageType.direct, target.name, 'Selam, ben ${peer.name}. Bu mesaj sunucudan geldi.', [peer, target]);
      await peer.conn.request(PacketType.sendDirect, direct.toJson());

      final created = await peer.conn.request(PacketType.createGroup, {'name': 'Ağ Programlama', 'members': [target.name]});
      final groupId = created.payload['groupId'] as int;
      final group = build(peer, MessageType.group, '$groupId', 'Gruba hoş geldin! Proje teslimi 18 Aralık.', [peer, target]);
      await peer.conn.request(PacketType.sendGroup, group.toJson());

      await Future<void>.delayed(const Duration(seconds: 2));
      await peer.conn.close();
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
