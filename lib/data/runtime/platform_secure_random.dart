import 'dart:math';
import 'dart:typed_data';

import '../../core/port/runtime.dart';

/// 基于平台密码学安全随机数源（`Random.secure()`）的 [SecureRandom] 实现。
///
/// 在 iOS/macOS（SecRandomCopyBytes）、Android/Linux（/dev/urandom）、
/// Windows（BCryptGenRandom）与 Web（`crypto.getRandomValues`）五端通用。
class PlatformSecureRandom implements SecureRandom {
  PlatformSecureRandom([Random? random]) : _random = random ?? Random.secure();

  final Random _random;

  @override
  Uint8List bytes(int length) {
    if (length <= 0) return Uint8List(0);
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }
}
