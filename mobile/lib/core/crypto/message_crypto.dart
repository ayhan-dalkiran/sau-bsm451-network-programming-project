import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'secure_random.dart';

class EncryptedPayload {
  const EncryptedPayload(this.ciphertext, this.iv, this.wrappedKeys);
  final Uint8List ciphertext;
  final Uint8List iv;
  final Map<String, Uint8List> wrappedKeys;
}

/// Client-side end-to-end encryption, mirroring MessageCrypto.cs. The text is encrypted once with a
/// random AES-256-GCM key, then that key is wrapped with RSA-OAEP-SHA256 for each recipient.
abstract final class MessageCrypto {
  static const keySize = 32;
  static const nonceSize = 12;
  static const tagSize = 16;

  /// [recipients] maps username to public key and must include the sender.
  /// The ciphertext layout is [encrypted bytes][16-byte GCM tag].
  static EncryptedPayload encrypt(String plaintext, Map<String, RSAPublicKey> recipients) {
    final key = randomBytes(keySize);
    final iv = randomBytes(nonceSize);
    final ciphertext = _gcm(true, key, iv, Uint8List.fromList(utf8.encode(plaintext)));

    final wrapped = recipients.map((user, publicKey) {
      final oaep = OAEPEncoding.withSHA256(RSAEngine())
        ..init(true, PublicKeyParameter<RSAPublicKey>(publicKey));
      return MapEntry(user, oaep.process(key));
    });
    return EncryptedPayload(ciphertext, iv, wrapped);
  }

  /// Throws [ArgumentError] or [InvalidCipherTextException] if the key cannot be unwrapped or the data was modified.
  static String decrypt(RSAPrivateKey privateKey, Uint8List wrappedKey, Uint8List ciphertext, Uint8List iv) {
    if (ciphertext.length < tagSize) {
      throw ArgumentError('Ciphertext is shorter than the GCM tag.');
    }
    final oaep = OAEPEncoding.withSHA256(RSAEngine())
      ..init(false, PrivateKeyParameter<RSAPrivateKey>(privateKey));
    final key = oaep.process(wrappedKey);
    return utf8.decode(_gcm(false, key, iv, ciphertext));
  }

  static Uint8List _gcm(bool encrypt, Uint8List key, Uint8List iv, Uint8List input) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(encrypt, AEADParameters(KeyParameter(key), tagSize * 8, iv, Uint8List(0)));
    return cipher.process(input);
  }
}
