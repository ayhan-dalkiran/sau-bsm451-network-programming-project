import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// A cryptographically secure generator seeded from the OS.
SecureRandom newSecureRandom() {
  final os = Random.secure();
  final seed = Uint8List.fromList(List.generate(32, (_) => os.nextInt(256)));
  return FortunaRandom()..seed(KeyParameter(seed));
}

Uint8List randomBytes(int length) => newSecureRandom().nextBytes(length);
