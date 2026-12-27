import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart' show GbkCodec;

import '../../core/port/runtime.dart';

/// 非 Web 端字符集解码器（仅按需引用 `GbkCodec` 与 `dart:convert` 标准编解码器，
/// 避免触发 `Charset.getByName` 拉入整套未使用的日/韩/IBM 历史编码表）。
class GbkTextDecoder implements TextDecoder {
  const GbkTextDecoder();

  static const GbkCodec _lenientGbk = GbkCodec(allowMalformed: true);

  @override
  String decode(Uint8List bytes, String charset) {
    if (bytes.isEmpty) return '';
    final normalized = charset.trim().toLowerCase().replaceAll('_', '-');
    if (normalized.isEmpty ||
        normalized == 'utf-8' ||
        normalized == 'utf8' ||
        normalized == 'unicode-1-1-utf-8') {
      return utf8.decode(bytes, allowMalformed: true);
    }
    if (normalized == 'gbk' ||
        normalized == 'gb2312' ||
        normalized == 'gb-2312' ||
        normalized == 'gb18030' ||
        normalized == 'gb-18030' ||
        normalized == 'cp936' ||
        normalized == 'ms936' ||
        normalized == 'windows-936' ||
        normalized == 'x-gbk' ||
        normalized == 'csgb2312' ||
        normalized == 'chinese') {
      return _lenientGbk.decode(bytes);
    }
    if (normalized == 'iso-8859-1' ||
        normalized == 'latin1' ||
        normalized == 'us-ascii' ||
        normalized == 'ascii') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    final encoding = Encoding.getByName(normalized);
    if (encoding != null) {
      try {
        return encoding.decode(bytes);
      } on FormatException {
        return _lenientGbk.decode(bytes);
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
