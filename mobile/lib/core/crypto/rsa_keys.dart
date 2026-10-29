import 'dart:isolate';

import 'package:basic_utils/basic_utils.dart';
import 'package:pointycastle/export.dart';

import 'secure_random.dart';

typedef RsaKeyPair = ({RSAPublicKey publicKey, RSAPrivateKey privateKey});

/// 2048-bit RSA is the server's minimum. Generation takes seconds in pure Dart, so it runs in an isolate.
Future<RsaKeyPair> generateRsaKeyPair() => Isolate.run(() {
      final generator = RSAKeyGenerator()
        ..init(ParametersWithRandom(
          RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
          newSecureRandom(),
        ));
      final pair = generator.generateKeyPair();
      return (publicKey: pair.publicKey, privateKey: pair.privateKey);
    });

/// PKCS#10 request for subject CN=[username]; the server requires exactly that subject.
String createCsr(String username, RsaKeyPair keys) =>
    X509Utils.generateRsaCsrPem({'CN': username}, keys.privateKey, keys.publicKey);

String privateKeyToPem(RSAPrivateKey key) => CryptoUtils.encodeRSAPrivateKeyToPem(key);

RSAPrivateKey privateKeyFromPem(String pem) => CryptoUtils.rsaPrivateKeyFromPem(pem);
