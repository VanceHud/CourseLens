import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'glance_bridge.dart';

GlanceBridge createPlatformGlanceBridgeImpl({
  MethodChannel? channel,
  MethodChannel? mobileChannel,
  bool Function()? isMacOsOverride,
  bool Function()? isMobileOverride,
}) =>
    _IoGlanceBridge(
      channel: channel ?? GlanceBridge.macOsMenuBarChannel,
      mobileChannel: mobileChannel ?? GlanceBridge.mobileGlanceChannel,
      isMacOsOverride: isMacOsOverride,
      isMobileOverride: isMobileOverride,
    );

class _IoGlanceBridge implements GlanceBridge {
  _IoGlanceBridge({
    required MethodChannel channel,
    required MethodChannel mobileChannel,
    bool Function()? isMacOsOverride,
    bool Function()? isMobileOverride,
  })  : _channel = channel,
        _mobileChannel = mobileChannel,
        _isMacOsOverride = isMacOsOverride,
        _isMobileOverride = isMobileOverride;

  final MethodChannel _channel;
  final MethodChannel _mobileChannel;
  final bool Function()? _isMacOsOverride;
  final bool Function()? _isMobileOverride;

  bool _disposed = false;
  bool _macOsHandlerRegistered = false;
  bool _mobileHandlerRegistered = false;
  void Function(String tab)? _onOpenWindow;
  Future<void> Function()? _onRefreshRequested;
  Future<void> Function(bool enabled)? _onToggleShowLiveTitle;
  Future<void> Function()? _onQuitRequested;

  bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

  bool get _isMacOs {
    if (_isMacOsOverride != null) return _isMacOsOverride();
    if (_isMobileOverride != null && _isMobileOverride()) return false;
    return Platform.isMacOS && !_isFlutterTest;
  }

  bool get _isMobile {
    if (_isMobileOverride != null) return _isMobileOverride();
    if (_isMacOsOverride != null && _isMacOsOverride()) return false;
    return (Platform.isIOS || Platform.isAndroid) && !_isFlutterTest;
  }

  @override
  bool get isSupported => _isMacOs || _isMobile;

  @override
  bool get ownsMacOsMenuBar => _isMacOs;

  @override
  Future<void> initialize({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
    void Function(String tab)? onOpenWindow,
    Future<void> Function()? onRefreshRequested,
    Future<void> Function(bool enabled)? onToggleShowLiveTitle,
    Future<void> Function()? onQuitRequested,
  }) async {
    _disposed = false;
    _onOpenWindow = onOpenWindow;
    _onRefreshRequested = onRefreshRequested;
    _onToggleShowLiveTitle = onToggleShowLiveTitle;
    _onQuitRequested = onQuitRequested;

    if (_isMacOs) {
      try {
        _channel.setMethodCallHandler(_handleMacOsMethodCall);
        _macOsHandlerRegistered = true;
      } catch (_) {
        // 无 ServicesBinding 的纯 Dart 单测中安全跳过。
      }

      await _invokeSafely(
        _channel,
        'initialize',
        <String, Object>{
          'showLiveTitle': showLiveTitle,
          'isDark': isDark,
          'liquidGlassEnabled': liquidGlassEnabled,
        },
      );
      return;
    }

    if (_isMobile) {
      try {
        _mobileChannel.setMethodCallHandler(_handleMobileMethodCall);
        _mobileHandlerRegistered = true;
      } catch (_) {
        // 无 ServicesBinding 的纯 Dart 单测中安全跳过。
      }

      final initialUrl = await _invokeStringSafely(
        _mobileChannel,
        'getInitialDeepLink',
      );
      if (!_disposed) {
        final tab = GlanceBridge.parseDeepLinkTab(initialUrl);
        if (tab != null) {
          _onOpenWindow?.call(tab);
        }
      }
    }
  }

  @override
  Future<void> updateSnapshot(
    GlanceSnapshot snapshot, {
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {
    if (_disposed) return;
    if (_isMacOs) {
      await _invokeSafely(
        _channel,
        'updateSnapshot',
        <String, Object>{
          'snapshotJson': snapshot.toJsonString(),
          'showLiveTitle': showLiveTitle,
          'isDark': isDark,
          'liquidGlassEnabled': liquidGlassEnabled,
        },
      );
      return;
    }
    if (_isMobile) {
      await _invokeSafely(
        _mobileChannel,
        'updateSnapshot',
        <String, Object>{
          'snapshotJson': snapshot.toJsonString(),
          'isDark': isDark,
        },
      );
    }
  }

  @override
  Future<void> setPreferences({
    required bool showLiveTitle,
    required bool isDark,
    required bool liquidGlassEnabled,
  }) async {
    if (_disposed || !_isMacOs) return;
    await _invokeSafely(
      _channel,
      'setPreferences',
      <String, Object>{
        'showLiveTitle': showLiveTitle,
        'isDark': isDark,
        'liquidGlassEnabled': liquidGlassEnabled,
      },
    );
  }

  @override
  Future<void> clearSnapshot() async {
    if (_disposed) return;
    if (_isMacOs) {
      await _invokeSafely(_channel, 'clearSnapshot');
      return;
    }
    if (_isMobile) {
      await _invokeSafely(_mobileChannel, 'clearSnapshot');
    }
  }

  @override
  Future<GlanceDiagnostics?> getDiagnostics() async {
    if (_disposed || !_isMobile) return null;
    try {
      final result =
          await _mobileChannel.invokeMethod<Object?>('getDiagnostics');
      if (result is Map<Object?, Object?>) {
        return GlanceDiagnostics.fromMap(result);
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _onOpenWindow = null;
    _onRefreshRequested = null;
    _onToggleShowLiveTitle = null;
    _onQuitRequested = null;

    if (_macOsHandlerRegistered) {
      _macOsHandlerRegistered = false;
      try {
        _channel.setMethodCallHandler(null);
      } catch (_) {}
    }
    if (_mobileHandlerRegistered) {
      _mobileHandlerRegistered = false;
      try {
        _mobileChannel.setMethodCallHandler(null);
      } catch (_) {}
    }
    if (_isMacOs) {
      await _invokeSafely(_channel, 'dispose');
    }
  }

  Future<Object?> _handleMacOsMethodCall(MethodCall call) async {
    if (_disposed) return null;
    switch (call.method) {
      case 'onOpenWindow':
        var tab = 'schedule';
        final args = call.arguments;
        if (args is Map) {
          final rawTab = args['tab']?.toString().trim() ?? '';
          if (rawTab.isNotEmpty) tab = rawTab;
        }
        _onOpenWindow?.call(tab);
        return true;

      case 'onRefreshRequested':
        await _onRefreshRequested?.call();
        return true;

      case 'onToggleShowLiveTitle':
        final args = call.arguments;
        if (args is Map && args['enabled'] is bool) {
          await _onToggleShowLiveTitle?.call(args['enabled'] as bool);
        }
        return true;

      case 'onQuitRequested':
        await _onQuitRequested?.call();
        return true;

      default:
        return null;
    }
  }

  Future<Object?> _handleMobileMethodCall(MethodCall call) async {
    if (_disposed) return null;
    switch (call.method) {
      case 'onDeepLink':
        String? rawUrl;
        final args = call.arguments;
        if (args is Map) {
          rawUrl = args['url']?.toString();
        } else if (args is String) {
          rawUrl = args;
        }
        final tab = GlanceBridge.parseDeepLinkTab(rawUrl);
        if (tab != null) {
          _onOpenWindow?.call(tab);
          return true;
        }
        return false;

      default:
        return null;
    }
  }

  Future<void> _invokeSafely(
    MethodChannel channel,
    String method, [
    Object? arguments,
  ]) async {
    try {
      await channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // 测试环境或未挂载原生通道时静默降级为空操作。
    } on PlatformException {
      // 原生桥接异常不影响 Flutter 主窗口运行。
    } catch (_) {
      // 例如在未初始化 ServicesBinding 的单测环境中安全空操作。
    }
  }

  Future<String?> _invokeStringSafely(
    MethodChannel channel,
    String method, [
    Object? arguments,
  ]) async {
    try {
      final result = await channel.invokeMethod<Object?>(method, arguments);
      return result is String ? result : null;
    } on MissingPluginException {
      // 测试环境或未挂载原生通道时静默降级为空操作。
      return null;
    } on PlatformException {
      // 原生桥接异常不影响 Flutter 主窗口运行。
      return null;
    } catch (_) {
      // 例如在未初始化 ServicesBinding 的单测环境中安全空操作。
      return null;
    }
  }
}
