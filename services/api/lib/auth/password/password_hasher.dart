import 'dart:isolate';

import 'package:argon2id/argon2id.dart';

abstract interface class PasswordHasher {
  Future<String> hash(String plaintext);

  Future<bool> verify(String plaintext, String encodedHash);
}

/// Argon2id PHC password hashes using the package's documented OWASP profile:
/// 19 MiB, two passes, one lane, and a 32-byte tag.
final class Argon2idPasswordHasher implements PasswordHasher {
  static final RegExp _acceptedPhc = RegExp(
    r'^\$argon2id\$v=19\$m=19456,t=2,p=1\$[A-Za-z0-9+/]{22}\$[A-Za-z0-9+/]{43}$',
  );

  @override
  Future<String> hash(String plaintext) => Isolate.run(
    () => Argon2id.hashPassword(
      plaintext,
      memoryKiB: 19 * 1024,
      iterations: 2,
      parallelism: 1,
      hashLength: 32,
    ),
  );

  @override
  Future<bool> verify(String plaintext, String encodedHash) async {
    if (!_acceptedPhc.hasMatch(encodedHash)) return false;

    try {
      return await Isolate.run(
        () => Argon2id.verifyPassword(
          plaintext,
          encodedHash,
          maxMemoryKiB: 19 * 1024,
          maxIterations: 2,
          maxParallelism: 1,
          maxEncodedLength: 128,
        ),
      );
    } on FormatException {
      return false;
    }
  }
}
