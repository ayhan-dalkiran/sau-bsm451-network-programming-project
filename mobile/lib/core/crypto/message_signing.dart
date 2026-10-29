import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../protocol/packet.dart';
import 'secure_random.dart';

/// The exact bytes a sender signs and every receiver (and the server) verifies.
/// Mirrors MessageSigning.cs: each field is length-prefixed with 4 bytes big-endian.
abstract final class MessageSigning {
  static final _domain = utf8.encode('SecureChat/v1/message');

  /// [type] is written as the C# enum name ("Direct"), not the JSON form ("DIRECT").
  static Uint8List buildSignedData(
      MessageType type, String target, Uint8List ciphertext, Uint8List iv, int timestamp) {
    final out = BytesBuilder(copy: false);
    void field(List<int> value) {
      out.add((ByteData(4)..setInt32(0, value.length, Endian.big)).buffer.asUint8List());
      out.add(value);
    }

    field(_domain);
    field(utf8.encode(type.signedName));
    field(utf8.encode(target));
    field(ciphertext);
    field(iv);
    out.add((ByteData(8)..setInt64(0, timestamp, Endian.big)).buffer.asUint8List());
    return out.toBytes();
  }

  /// RSA-PSS with SHA-256 and a 32-byte salt, as .NET's RSASignaturePadding.Pss does.
  static Uint8List sign(RSAPrivateKey key, Uint8List data) {
    final signer = PSSSigner(RSAEngine(), SHA256Digest(), SHA256Digest())
      ..init(true, ParametersWithSaltConfiguration(PrivateKeyParameter<RSAPrivateKey>(key), newSecureRandom(), 32));
    return signer.generateSignature(data).bytes;
  }

  static bool verify(RSAPublicKey key, Uint8List data, Uint8List signature) {
    final signer = PSSSigner(RSAEngine(), SHA256Digest(), SHA256Digest())
      ..init(false, ParametersWithSaltConfiguration(PublicKeyParameter<RSAPublicKey>(key), newSecureRandom(), 32));
    try {
      return signer.verifySignature(data, PSSSignature(signature));
    } on ArgumentError {
      return false;
    }
  }

  /// SHA-256(ciphertext || iv) as lowercase hex. The server stores this as content_hash.
  static String contentHash(Uint8List ciphertext, Uint8List iv) {
    final digest = SHA256Digest().process(Uint8List.fromList([...ciphertext, ...iv]));
    return digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
