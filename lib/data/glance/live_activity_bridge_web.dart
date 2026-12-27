import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'live_activity_bridge.dart';

LiveActivityBridge createPlatformLiveActivityBridgeImpl({
  MethodChannel? channel,
  bool Function()? isIosOverride,
}) =>
    const _WebLiveActivityBridge();

class _WebLiveActivityBridge implements LiveActivityBridge {
  const _WebLiveActivityBridge();

  @override
  bool get isSupported => false;

  @override
  Future<LiveActivityStatus> getStatus() async =>
      LiveActivityStatus.unsupported;

  @override
  Future<CourseLiveActivityResult> startOrUpdateCourseActivity(
    GlanceSnapshot snapshot,
  ) async =>
      CourseLiveActivityResult.unsupported;

  @override
  Future<bool> endCourseActivity() async => false;

  @override
  Future<bool> startOrUpdateGrabActivity(
    GrabLiveActivityPayload payload,
  ) async =>
      false;

  @override
  Future<bool> endGrabActivity({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly = false,
  }) async =>
      false;

  @override
  Future<bool> endAllActivities() async => false;
}
