import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

import 'rsa_keys.dart';
import 'secure_random.dart';

/// A user's long-term identity: the CA-issued certificate and the matching private key.
class Identity {
  const Identity(this.username, this.certificatePem, this.privateKeyPem);
  final String username;
  final String certificatePem;
  final String privateKeyPem;

  RSAPrivateKey get privateKey => privateKeyFromPem(privateKeyPem);
}

class WrongPasswordException implements Exception {
  const WrongPasswordException();
}

/// Keeps the private key on the device only, encrypted with a key derived from the user's password
/// (PBKDF2-HMAC-SHA256 -> AES-256-GCM) inside the platform's secure storage. See docs/uml/09-deployment.puml.
///
/// Each server has its own CA and accounts, so identities are kept per [scope] (the server's id).
/// The empty scope is the server configured before the app supported several, and keeps its old key names.
class KeyStore {
  KeyStore({this.scope = '', FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const pbkdf2Iterations = 100000;

  final String scope;
  final FlutterSecureStorage _storage;

  // '/' cannot appear in a username, so scoped keys never collide with the old 'identity.<username>' ones.
  String _key(String username) => scope.isEmpty ? 'identity.$username' : 'identity/$scope/$username';

  Future<bool> exists(String username) async => await _storage.containsKey(key: _key(username));

  Future<void> save(Identity identity, String password) async {
    final salt = randomBytes(16);
    final iv = randomBytes(12);
    final pem = utf8.encode(identity.privateKeyPem);
    final ciphertext = await Isolate.run(() => _seal(pem, password, salt, iv));
    await _storage.write(
      key: _key(identity.username),
      value: jsonEncode({
        'salt': base64Encode(salt),
        'iv': base64Encode(iv),
        'ct': base64Encode(ciphertext),
        'cert': identity.certificatePem,
      }),
    );
  }

  /// Returns null when this device has no identity for [username].
  /// Throws [WrongPasswordException] when [password] does not open the stored key.
  Future<Identity?> unlock(String username, String password) async {
    final raw = await _storage.read(key: _key(username));
    if (raw == null) return null;

    final json = jsonDecode(raw) as Map<String, dynamic>;
    final sealed = base64Decode(json['ct'] as String);
    final salt = base64Decode(json['salt'] as String);
    final iv = base64Decode(json['iv'] as String);
    final plain = await Isolate.run(() => _open(sealed, password, salt, iv));
    return Identity(username, json['cert'] as String, utf8.decode(plain));
  }

  Future<void> delete(String username) => _storage.delete(key: _key(username));

  static Uint8List _deriveKey(String password, Uint8List salt) {
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, pbkdf2Iterations, 32));
    return kdf.process(Uint8List.fromList(utf8.encode(password)));
  }

  static Uint8List _seal(List<int> plain, String password, Uint8List salt, Uint8List iv) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(true, AEADParameters(KeyParameter(_deriveKey(password, salt)), 128, iv, Uint8List(0)));
    return cipher.process(Uint8List.fromList(plain));
  }

  static Uint8List _open(Uint8List sealed, String password, Uint8List salt, Uint8List iv) {
    final cipher = GCMBlockCipher(AESEngine())
      ..init(false, AEADParameters(KeyParameter(_deriveKey(password, salt)), 128, iv, Uint8List(0)));
    try {
      return cipher.process(sealed);
    } on InvalidCipherTextException {
      throw const WrongPasswordException();
    }
  }

  /// Exposed for tests: seal and open without the platform storage.
  static Uint8List sealForTest(List<int> plain, String password, Uint8List salt, Uint8List iv) =>
      _seal(plain, password, salt, iv);
  static Uint8List openForTest(Uint8List sealed, String password, Uint8List salt, Uint8List iv) =>
      _open(sealed, password, salt, iv);
}
