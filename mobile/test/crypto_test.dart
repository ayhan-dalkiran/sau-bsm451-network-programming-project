import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:securechat_mobile/core/crypto/key_store.dart';
import 'package:securechat_mobile/core/crypto/message_crypto.dart';
import 'package:securechat_mobile/core/crypto/message_signing.dart';
import 'package:securechat_mobile/core/crypto/rsa_keys.dart';
import 'package:securechat_mobile/core/protocol/packet.dart';

void main() {
  late RsaKeyPair alice;
  late RsaKeyPair bob;

  setUpAll(() async {
    alice = await generateRsaKeyPair();
    bob = await generateRsaKeyPair();
  });

  test('every recipient can decrypt, including the sender', () {
    final payload = MessageCrypto.encrypt('merhaba 👋', {'alice': alice.publicKey, 'bob': bob.publicKey});

    expect(payload.iv.length, MessageCrypto.nonceSize);
    expect(payload.wrappedKeys.keys, unorderedEquals(['alice', 'bob']));
    for (final (name, keys) in [('alice', alice), ('bob', bob)]) {
      expect(
        MessageCrypto.decrypt(keys.privateKey, payload.wrappedKeys[name]!, payload.ciphertext, payload.iv),
        'merhaba 👋',
      );
    }
  });

  test('a modified ciphertext is rejected', () {
    final payload = MessageCrypto.encrypt('secret', {'bob': bob.publicKey});
    payload.ciphertext[0] ^= 1;
    expect(
      () => MessageCrypto.decrypt(bob.privateKey, payload.wrappedKeys['bob']!, payload.ciphertext, payload.iv),
      throwsA(anything),
    );
  });

  test('signed data layout matches the server', () {
    final data = MessageSigning.buildSignedData(
        MessageType.direct, 'bob', Uint8List.fromList([1, 2]), Uint8List.fromList([3]), 0x0102030405060708);

    final expectedPrefix = [0, 0, 0, 21, ...'SecureChat/v1/message'.codeUnits, 0, 0, 0, 6, ...'Direct'.codeUnits];
    expect(data.sublist(0, expectedPrefix.length), expectedPrefix);
    // ... "bob", ciphertext, iv, then the timestamp as 8 big-endian bytes.
    expect(data.sublist(data.length - 8), [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(data.length, 4 + 21 + 4 + 6 + 4 + 3 + 4 + 2 + 4 + 1 + 8);
  });

  test('PSS signature verifies only with the signer\'s key and untouched data', () {
    final data = Uint8List.fromList(List.generate(64, (i) => i));
    final signature = MessageSigning.sign(alice.privateKey, data);

    expect(MessageSigning.verify(alice.publicKey, data, signature), isTrue);
    expect(MessageSigning.verify(bob.publicKey, data, signature), isFalse);
    expect(MessageSigning.verify(alice.publicKey, Uint8List.fromList([...data, 0]), signature), isFalse);
  });

  test('content hash is SHA-256(ciphertext || iv) as lowercase hex', () {
    // SHA-256("abc") with ciphertext "ab" and iv "c".
    final hash = MessageSigning.contentHash(Uint8List.fromList('ab'.codeUnits), Uint8List.fromList('c'.codeUnits));
    expect(hash, 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });

  test('CSR is a PEM certificate request', () {
    expect(createCsr('alice', alice), contains('BEGIN CERTIFICATE REQUEST'));
  });

  test('private key seal needs the right password', () {
    final salt = Uint8List(16), iv = Uint8List(12);
    final sealed = KeyStore.sealForTest('key-pem'.codeUnits, 'correct-horse', salt, iv);

    expect(String.fromCharCodes(KeyStore.openForTest(sealed, 'correct-horse', salt, iv)), 'key-pem');
    expect(() => KeyStore.openForTest(sealed, 'wrong-password', salt, iv), throwsA(isA<WrongPasswordException>()));
  });
}
