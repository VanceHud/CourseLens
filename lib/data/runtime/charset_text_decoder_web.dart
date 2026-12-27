import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../core/port/runtime.dart';

/// Web 端字符集解码器：直接调用浏览器原生 C++ WHATWG `TextDecoder`，
/// 避免把数 MB 的 Dart 静态 GBK/Shift-JIS/EUC-KR 码表编译进 Wasm/JS 包体。
class GbkTextDecoder implements TextDecoder {
  const GbkTextDecoder();

  static final Map<String, web.TextDecoder> _decoderCache =
      <String, web.TextDecoder>{};

  static String _normalizeLabel(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll('_', '-');
    return switch (normalized) {
      '' || 'utf-8' || 'utf8' || 'unicode-1-1-utf-8' => 'utf-8',
      'gbk' ||
      'gb2312' ||
      'gb-2312' ||
      'gb18030' ||
      'gb-18030' ||
      'cp936' ||
      'ms936' ||
      'windows-936' ||
      'x-gbk' ||
      'csgb2312' ||
      'chinese' =>
        'gb18030',
      'iso-8859-1' || 'latin1' || 'us-ascii' || 'ascii' => 'iso-8859-1',
      'big5' || 'big-5' => 'big5',
      _ => normalized,
    };
  }

  static web.TextDecoder? _resolveNativeDecoder(String label) {
    final cached = _decoderCache[label];
    if (cached != null) return cached;
    try {
      final created = web.TextDecoder(
        label,
        web.TextDecoderOptions(fatal: false),
      );
      if (_decoderCache.length < 16) {
        _decoderCache[label] = created;
      }
      return created;
    } catch (_) {
      return null;
    }
  }

  @override
  String decode(Uint8List bytes, String charset) {
    if (bytes.isEmpty) return '';
    final label = _normalizeLabel(charset);
    if (label == 'utf-8') {
      return utf8.decode(bytes, allowMalformed: true);
    }
    if (label == 'iso-8859-1') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    final decoder = _resolveNativeDecoder(label);
    if (decoder != null) {
      try {
        // Ensure a fresh non-shared JS Uint8Array copy so shared Wasm memory
        // never triggers TextDecoder's SharedArrayBuffer TypeError.
        final nonShared = Uint8List.fromList(bytes);
        return decoder.decode(nonShared.toJS);
      } catch (_) {
        // Safely fall back below if browser TextDecoder rejects the input.
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
