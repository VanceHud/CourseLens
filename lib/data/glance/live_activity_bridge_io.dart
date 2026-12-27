import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'live_activity_bridge.dart';

LiveActivityBridge createPlatformLiveActivityBridgeImpl({
  MethodChannel? channel,
  bool Function()? isIosOverride,
}) =>
    _IoLiveActivityBridge(
      channel: channel ?? LiveActivityBridge.defaultChannel,
      isIosOverride: isIosOverride,
    );

class _IoLiveActivityBridge implements LiveActivityBridge {
  _IoLiveActivityBridge({
    required MethodChannel channel,
    bool Function()? isIosOverride,
  })  : _channel = channel,
        _isIosOverride = isIosOverride;

  final MethodChannel _channel;
  final bool Function()? _isIosOverride;

  bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

  bool get _isIos {
    if (_isIosOverride != null) return _isIosOverride();
    return Platform.isIOS && !_isFlutterTest;
  }

  @override
  bool get isSupported => _isIos;

  @override
  Future<LiveActivityStatus> getStatus() async {
    if (!_isIos) return LiveActivityStatus.unsupported;
    try {
      final result = await _channel.invokeMethod<Object?>('getStatus');
      if (result is Map<Object?, Object?>) {
        return LiveActivityStatus.fromMap(result);
      }
      return LiveActivityStatus.unsupported;
    } on MissingPluginException {
      return LiveActivityStatus.unsupported;
    } on PlatformException {
      return LiveActivityStatus.unsupported;
    } catch (_) {
      return LiveActivityStatus.unsupported;
    }
  }

  @override
  Future<CourseLiveActivityResult> startOrUpdateCourseActivity(
    GlanceSnapshot snapshot,
  ) async {
    if (!_isIos) return CourseLiveActivityResult.unsupported;
    try {
      final result = await _channel.invokeMethod<Object?>(
        'startOrUpdateCourseActivity',
        <String, Object>{
          'snapshotJson': snapshot.toJsonString(),
        },
      );
      if (result is Map<Object?, Object?>) {
        return CourseLiveActivityResult.fromMap(result);
      }
      return const CourseLiveActivityResult(
        active: false,
        phase: 'error',
        reason: 'invalid_response',
      );
    } on MissingPluginException {
      return CourseLiveActivityResult.unsupported;
    } on PlatformException catch (error) {
      return CourseLiveActivityResult(
        active: false,
        phase: 'error',
        reason: error.code.isEmpty ? 'platform_error' : error.code,
      );
    } catch (_) {
      return const CourseLiveActivityResult(
        active: false,
        phase: 'error',
        reason: 'unknown_error',
      );
    }
  }

  @override
  Future<bool> endCourseActivity() async {
    if (!_isIos) return false;
    return _invokeBoolSafely('endCourseActivity');
  }

  @override
  Future<bool> startOrUpdateGrabActivity(
    GrabLiveActivityPayload payload,
  ) async {
    if (!_isIos) return false;
    try {
      final result = await _channel.invokeMethod<Object?>(
        'startOrUpdateGrabActivity',
        payload.toChannelMap(),
      );
      if (result is bool) return result;
      if (result is Map<Object?, Object?>) {
        return result['active'] == true;
      }
      return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> endGrabActivity({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly = false,
  }) async {
    if (!_isIos) return false;
    return _invokeBoolSafely(
      'endGrabActivity',
      <String, Object?>{
        'finalSummary': finalSummary,
        'outcomeCode': outcomeCode,
        'outcomeLabel': outcomeLabel,
        'keepBriefly': keepBriefly,
      },
    );
  }

  @override
  Future<bool> endAllActivities() async {
    if (!_isIos) return false;
    return _invokeBoolSafely('endAllActivities');
  }

  Future<bool> _invokeBoolSafely(
    String method, [
    Object? arguments,
  ]) async {
    try {
      final result = await _channel.invokeMethod<Object?>(method, arguments);
      if (result is bool) return result;
      if (result is Map<Object?, Object?>) {
        return result['ok'] == true || result['active'] == true;
      }
      return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
