import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/crypto/base64_codec.dart';
import '../../core/port/storage.dart';

/// 原生四端系统级安全存储适配器（iOS/macOS Keychain、Android Keystore、Windows DPAPI）。
///
/// 严守安全红线（Hard Rule 1）：
/// - 原生端读写异常一律封装为 [SecureStoreException] 向上抛出，绝不降级为明文落盘；
/// - Web 端由工厂函数 [createPlatformSecureStore] 显式返回会话级 [InMemorySecureStore]，
///   绝不写入浏览器 `localStorage`。
class PlatformSecureStore implements SecureStore {
  const PlatformSecureStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
              mOptions: MacOsOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<void> put(String key, Uint8List value) async {
    try {
      await _storage.write(key: key, value: Base64Codec.encode(value));
    } on PlatformException catch (error) {
      throw SecureStoreException(
        error.message ?? '系统安全存储写入失败（${error.code}）',
        platformStatus: int.tryParse(error.code) ?? -1,
        cause: error,
      );
    } catch (error) {
      throw SecureStoreException('系统安全存储写入失败：$error', cause: error);
    }
  }

  @override
  Future<Uint8List?> get(String key) async {
    try {
      final raw = await _storage.read(key: key);
      if (raw == null) return null;
      final decoded = Base64Codec.decode(raw);
      if (decoded == null) {
        throw const SecureStoreException('系统安全存储中的数据已损坏');
      }
      return decoded;
    } on SecureStoreException {
      rethrow;
    } on PlatformException catch (error) {
      throw SecureStoreException(
        error.message ?? '系统安全存储读取失败（${error.code}）',
        platformStatus: int.tryParse(error.code) ?? -1,
        cause: error,
      );
    } catch (error) {
      throw SecureStoreException('系统安全存储读取失败：$error', cause: error);
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } on PlatformException catch (error) {
      throw SecureStoreException(
        error.message ?? '系统安全存储删除失败（${error.code}）',
        platformStatus: int.tryParse(error.code) ?? -1,
        cause: error,
      );
    } catch (error) {
      throw SecureStoreException('系统安全存储删除失败：$error', cause: error);
    }
  }
}

/// 根据平台返回对应的安全存储实现：
/// - Web：仅限当前标签页内存会话（[InMemorySecureStore]）
/// - Android / iOS / macOS / Windows：系统硬件/OS 加密存储（[PlatformSecureStore]）
SecureStore createPlatformSecureStore() =>
    kIsWeb ? InMemorySecureStore() : const PlatformSecureStore();
