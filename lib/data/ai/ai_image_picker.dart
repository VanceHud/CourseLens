import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/ai/ai_models.dart';
import '../runtime/apple_window_bridge.dart';

/// 图片选择来源（iOS 原生支持相册、相机与文件三通道，其余平台统一走系统图片文件选择器与剪贴板粘贴）。
enum AiImagePickSource {
  photos,
  camera,
  files,
}

/// 跨五端 AI 对话图片采集与标准化编码服务。
abstract final class AiImagePickerService {
  static const int maxAttachmentsPerMessage = 4;
  static const int maxRawImageBytes = 12 * 1024 * 1024;
  static const int _maxDimensionForDownscale = 1600;
  static const int _downscaleByteThreshold = 1400 * 1024;

  static int _idSeq = 0;

  static Future<List<AiImageAttachment>> Function({
    required AiImagePickSource source,
    required int maxImages,
  })? _debugPickerOverride;

  /// 仅供集成/组件测试注入确定性图片选择桩。
  @visibleForTesting
  static set debugPickerOverride(
    Future<List<AiImageAttachment>> Function({
      required AiImagePickSource source,
      required int maxImages,
    })? handler,
  ) {
    _debugPickerOverride = handler;
  }

  static bool get supportsNativeIOSPhotoAndCamera =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// 是否需要在 iOS 端弹出「相册 / 拍照 / 文件」三选一抽屉。
  static bool get shouldPromptIOSImageSource =>
      supportsNativeIOSPhotoAndCamera && _debugPickerOverride == null;

  static Future<List<AiImageAttachment>> pickImages({
    AiImagePickSource source = AiImagePickSource.files,
    int maxImages = maxAttachmentsPerMessage,
  }) async {
    final limit = maxImages.clamp(1, maxAttachmentsPerMessage);
    final override = _debugPickerOverride;
    if (override != null) {
      return override(source: source, maxImages: limit);
    }

    if (supportsNativeIOSPhotoAndCamera &&
        (source == AiImagePickSource.photos ||
            source == AiImagePickSource.camera)) {
      final fromNative = await _tryPickViaIOSNativeChannel(
        source: source,
        maxImages: limit,
      );
      if (fromNative != null) {
        return fromNative;
      }
      if (source == AiImagePickSource.camera) {
        throw const FormatException('当前设备或运行环境暂不支持直接调用相机，请改用相册或文件选择图片');
      }
      // 若尚未重新编译 iOS 原生工程（如仅执行了 Dart Hot Reload），平滑降级至系统文件选择器。
    }

    return _pickViaFileSelector(maxImages: limit);
  }

  static Future<List<AiImageAttachment>?> _tryPickViaIOSNativeChannel({
    required AiImagePickSource source,
    required int maxImages,
  }) async {
    try {
      final method =
          source == AiImagePickSource.camera ? 'takePhoto' : 'pickImages';
      final Object? raw = await AppleWindowBridge.channel.invokeMethod<Object?>(
        method,
        <String, Object>{
          'maxImages': maxImages,
          'maxDimension': _maxDimensionForDownscale,
          'jpegQuality': 0.82,
        },
      );
      if (raw == null) return const <AiImageAttachment>[];
      if (raw is! List) return const <AiImageAttachment>[];
      final out = <AiImageAttachment>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final bytes = item['bytes'];
        if (bytes is! Uint8List || bytes.isEmpty) continue;
        final name = (item['name'] as String?)?.trim();
        final mime = (item['mimeType'] as String?)?.trim();
        final width = (item['width'] as num?)?.toInt();
        final height = (item['height'] as num?)?.toInt();
        _idSeq += 1;
        out.add(
          AiImageAttachment(
            id: 'img_${DateTime.now().millisecondsSinceEpoch}_$_idSeq',
            name: (name != null && name.isNotEmpty) ? name : 'photo_$_idSeq.jpg',
            mimeType:
                (mime != null && mime.isNotEmpty) ? mime : 'image/jpeg',
            base64Data: base64Encode(bytes),
            width: width,
            height: height,
            sizeBytes: bytes.length,
          ),
        );
      }
      return out;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'UNIMPLEMENTED' || e.code == 'MissingPluginException') {
        return null;
      }
      if (e.code == 'CAMERA_UNAVAILABLE') {
        throw const FormatException('当前设备无可用摄像头，请改用相册或文件选择图片');
      }
      if (e.code == 'PERMISSION_DENIED') {
        throw FormatException(e.message ?? '未获得相机或相册访问权限，请在系统设置中开启');
      }
      throw FormatException(e.message ?? '读取图片失败：${e.code}');
    }
  }

  static Future<List<AiImageAttachment>> _pickViaFileSelector({
    required int maxImages,
  }) async {
    const imageGroup = XTypeGroup(
      label: '图片文件 (JPG / PNG / WebP / GIF)',
      extensions: <String>['jpg', 'jpeg', 'png', 'webp', 'gif'],
      mimeTypes: <String>[
        'image/jpeg',
        'image/png',
        'image/webp',
        'image/gif',
      ],
      uniformTypeIdentifiers: <String>['public.image'],
    );

    final files = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[imageGroup],
    );
    if (files.isEmpty) return const <AiImageAttachment>[];

    final out = <AiImageAttachment>[];
    for (final xfile in files.take(maxImages)) {
      final bytes = await xfile.readAsBytes();
      final attachment = await fromRawBytes(
        bytes: bytes,
        fileName: xfile.name,
        declaredMimeType: xfile.mimeType,
      );
      out.add(attachment);
    }
    return out;
  }

  /// 将剪贴板或本地原始图片字节校验、按需等比缩放并封装为 [AiImageAttachment]。
  static Future<AiImageAttachment> fromRawBytes({
    required Uint8List bytes,
    required String fileName,
    String? declaredMimeType,
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('所选图片内容为空');
    }
    if (bytes.length > maxRawImageBytes) {
      throw const FormatException('单张图片不能超过 12 MB，请选择更清晰精简的截图或照片');
    }

    var mime = inferImageMimeType(
      bytes: bytes,
      fileName: fileName,
      declaredMimeType: declaredMimeType,
    );
    var finalBytes = bytes;
    int? width;
    int? height;

    // 尝试解码读取尺寸；若体积超过阈值且分辨率过大则自动等比缩放以避免请求体过大。
    try {
      final probeCodec = await ui.instantiateImageCodec(bytes);
      final frame = await probeCodec.getNextFrame();
      final origW = frame.image.width;
      final origH = frame.image.height;
      width = origW;
      height = origH;
      frame.image.dispose();
      probeCodec.dispose();

      final maxSide = origW > origH ? origW : origH;
      if (bytes.length > _downscaleByteThreshold &&
          maxSide > _maxDimensionForDownscale &&
          mime != 'image/gif') {
        final scale = _maxDimensionForDownscale / maxSide;
        final targetW = (origW * scale).round().clamp(1, _maxDimensionForDownscale);
        final targetH = (origH * scale).round().clamp(1, _maxDimensionForDownscale);
        final resizeCodec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: targetW,
          targetHeight: targetH,
        );
        final resizedFrame = await resizeCodec.getNextFrame();
        final byteData = await resizedFrame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        resizedFrame.image.dispose();
        resizeCodec.dispose();
        if (byteData != null) {
          final pngBytes = byteData.buffer.asUint8List();
          if (pngBytes.length < finalBytes.length) {
            finalBytes = pngBytes;
            mime = 'image/png';
            width = targetW;
            height = targetH;
          }
        }
      }
    } catch (_) {
      // 在无图形解码上下文的纯单测环境或特殊图片格式下保留原始字节发送。
    }

    _idSeq += 1;
    final cleanName = fileName.trim().isEmpty ? 'image_$_idSeq.png' : fileName.trim();
    return AiImageAttachment(
      id: 'img_${DateTime.now().millisecondsSinceEpoch}_$_idSeq',
      name: cleanName,
      mimeType: mime,
      base64Data: base64Encode(finalBytes),
      width: width,
      height: height,
      sizeBytes: finalBytes.length,
    );
  }

  static String inferImageMimeType({
    required Uint8List bytes,
    required String fileName,
    String? declaredMimeType,
  }) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'image/gif';
    }
    final cleanDeclared = (declaredMimeType ?? '').trim().toLowerCase();
    if (cleanDeclared.startsWith('image/')) {
      return cleanDeclared;
    }
    final lowerName = fileName.trim().toLowerCase();
    if (lowerName.endsWith('.png')) return 'image/png';
    if (lowerName.endsWith('.webp')) return 'image/webp';
    if (lowerName.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }
}
