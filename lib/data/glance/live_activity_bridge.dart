import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import 'live_activity_bridge_stub.dart'
    if (dart.library.io) 'live_activity_bridge_io.dart'
    if (dart.library.js_interop) 'live_activity_bridge_web.dart';

/// iOS 灵动岛与锁屏实时活动（ActivityKit）当前能力与运行态快照。
class LiveActivityStatus {
  const LiveActivityStatus({
    this.supported = false,
    this.activitiesEnabled = false,
    this.courseActivityActive = false,
    this.grabActivityActive = false,
  });

  static const LiveActivityStatus unsupported = LiveActivityStatus();

  final bool supported;
  final bool activitiesEnabled;
  final bool courseActivityActive;
  final bool grabActivityActive;

  bool get hasAnyActive => courseActivityActive || grabActivityActive;

  LiveActivityStatus copyWith({
    bool? supported,
    bool? activitiesEnabled,
    bool? courseActivityActive,
    bool? grabActivityActive,
  }) =>
      LiveActivityStatus(
        supported: supported ?? this.supported,
        activitiesEnabled: activitiesEnabled ?? this.activitiesEnabled,
        courseActivityActive: courseActivityActive ?? this.courseActivityActive,
        grabActivityActive: grabActivityActive ?? this.grabActivityActive,
      );

  factory LiveActivityStatus.fromMap(Map<Object?, Object?> map) =>
      LiveActivityStatus(
        supported: map['supported'] == true,
        activitiesEnabled: map['activitiesEnabled'] == true,
        courseActivityActive: map['courseActivityActive'] == true,
        grabActivityActive: map['grabActivityActive'] == true,
      );

  Map<String, Object> toMap() => <String, Object>{
        'supported': supported,
        'activitiesEnabled': activitiesEnabled,
        'courseActivityActive': courseActivityActive,
        'grabActivityActive': grabActivityActive,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LiveActivityStatus &&
          supported == other.supported &&
          activitiesEnabled == other.activitiesEnabled &&
          courseActivityActive == other.courseActivityActive &&
          grabActivityActive == other.grabActivityActive;

  @override
  int get hashCode => Object.hash(
        supported,
        activitiesEnabled,
        courseActivityActive,
        grabActivityActive,
      );

  @override
  String toString() =>
      'LiveActivityStatus(supported: $supported, activitiesEnabled: $activitiesEnabled, '
      'courseActivityActive: $courseActivityActive, grabActivityActive: $grabActivityActive)';
}

/// 启动或刷新「今日课表灵动岛」的原生返回结果。
class CourseLiveActivityResult {
  const CourseLiveActivityResult({
    this.active = false,
    this.phase = '',
    this.courseName = '',
    this.reason = '',
  });

  static const CourseLiveActivityResult unsupported = CourseLiveActivityResult(
    phase: 'unsupported',
    reason: 'unsupported',
  );

  final bool active;
  final String phase;
  final String courseName;
  final String reason;

  factory CourseLiveActivityResult.fromMap(Map<Object?, Object?> map) =>
      CourseLiveActivityResult(
        active: map['active'] == true,
        phase: map['phase']?.toString() ?? '',
        courseName: map['courseName']?.toString() ?? '',
        reason: map['reason']?.toString() ?? '',
      );

  Map<String, Object> toMap() => <String, Object>{
        'active': active,
        'phase': phase,
        'courseName': courseName,
        'reason': reason,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CourseLiveActivityResult &&
          active == other.active &&
          phase == other.phase &&
          courseName == other.courseName &&
          reason == other.reason;

  @override
  int get hashCode => Object.hash(active, phase, courseName, reason);

  @override
  String toString() =>
      'CourseLiveActivityResult(active: $active, phase: $phase, '
      'courseName: $courseName, reason: $reason)';
}

/// 推送至 iOS「抢课灵动岛」的脱敏实时进度载荷（严禁包含任何凭据或个人隐私字段）。
class GrabLiveActivityPayload {
  const GrabLiveActivityPayload({
    required this.schoolLabel,
    required this.isDemo,
    required this.running,
    required this.modeLabel,
    required this.targetCourseName,
    required this.targetSectionName,
    required this.attemptCount,
    required this.activeCount,
    required this.outcomeCode,
    required this.outcomeLabel,
    this.nextAttemptEpochSec,
    required this.summary,
  });

  final String schoolLabel;
  final bool isDemo;
  final bool running;
  final String modeLabel;
  final String targetCourseName;
  final String targetSectionName;
  final int attemptCount;
  final int activeCount;
  final String outcomeCode;
  final String outcomeLabel;
  final double? nextAttemptEpochSec;
  final String summary;

  Map<String, Object?> toChannelMap() => <String, Object?>{
        'schoolLabel': schoolLabel,
        'isDemo': isDemo,
        'running': running,
        'modeLabel': modeLabel,
        'targetCourseName': targetCourseName,
        'targetSectionName': targetSectionName,
        'attemptCount': attemptCount,
        'activeCount': activeCount,
        'outcomeCode': outcomeCode,
        'outcomeLabel': outcomeLabel,
        'nextAttemptEpochSec': nextAttemptEpochSec,
        'summary': summary,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GrabLiveActivityPayload &&
          schoolLabel == other.schoolLabel &&
          isDemo == other.isDemo &&
          running == other.running &&
          modeLabel == other.modeLabel &&
          targetCourseName == other.targetCourseName &&
          targetSectionName == other.targetSectionName &&
          attemptCount == other.attemptCount &&
          activeCount == other.activeCount &&
          outcomeCode == other.outcomeCode &&
          outcomeLabel == other.outcomeLabel &&
          nextAttemptEpochSec == other.nextAttemptEpochSec &&
          summary == other.summary;

  @override
  int get hashCode => Object.hash(
        schoolLabel,
        isDemo,
        running,
        modeLabel,
        targetCourseName,
        targetSectionName,
        attemptCount,
        activeCount,
        outcomeCode,
        outcomeLabel,
        nextAttemptEpochSec,
        summary,
      );

  @override
  String toString() =>
      'GrabLiveActivityPayload(schoolLabel: $schoolLabel, isDemo: $isDemo, '
      'running: $running, modeLabel: $modeLabel, targetCourseName: $targetCourseName, '
      'targetSectionName: $targetSectionName, attemptCount: $attemptCount, '
      'activeCount: $activeCount, outcomeCode: $outcomeCode, '
      'outcomeLabel: $outcomeLabel, nextAttemptEpochSec: $nextAttemptEpochSec, '
      'summary: $summary)';
}

/// iOS 灵动岛与锁屏实时活动（Course + Grab）跨平台桥接接口。
///
/// - iOS 16.2+：通过 `MethodChannel('courselens/live_activity')` 与原生 `LiveActivityManager` 通信，
///   全流程零 APNs / 零推送证书依赖，适配个人免费 Apple ID / SideStore / AltStore；
/// - Android / macOS / Windows / Web / 默认 `FLUTTER_TEST` 环境：安全空操作，不抛出平台异常。
abstract interface class LiveActivityBridge {
  /// iOS 实时活动原生通道名称（与 `ios/Runner/LiveActivityManager.swift` 严格一致）。
  static const String channelName = 'courselens/live_activity';

  /// 默认实时活动 MethodChannel（供单测注册 mock handler）。
  static const MethodChannel defaultChannel = MethodChannel(channelName);

  /// 当前运行平台是否允许尝试调用 iOS Live Activities 原生桥接。
  bool get isSupported;

  /// 读取当前设备的 Live Activities 支持度、系统权限及课表/抢课活动运行态。
  Future<LiveActivityStatus> getStatus();

  /// 使用脱敏 14 天 [GlanceSnapshot] 启动或刷新「今日课表灵动岛」。
  Future<CourseLiveActivityResult> startOrUpdateCourseActivity(
    GlanceSnapshot snapshot,
  );

  /// 立即结束当前活跃的「今日课表灵动岛」。
  Future<bool> endCourseActivity();

  /// 启动或刷新「抢课轮询实时进度灵动岛」。
  Future<bool> startOrUpdateGrabActivity(GrabLiveActivityPayload payload);

  /// 结束「抢课灵动岛」（可选在锁屏/灵动岛短暂保留终态摘要）。
  Future<bool> endGrabActivity({
    String? finalSummary,
    String? outcomeCode,
    String? outcomeLabel,
    bool keepBriefly = false,
  });

  /// 立即清理所有课表与抢课灵动岛（登出、清空本地数据或切换账号时调用）。
  Future<bool> endAllActivities();
}

LiveActivityBridge createPlatformLiveActivityBridge({
  MethodChannel? channel,
  bool Function()? isIosOverride,
}) =>
    createPlatformLiveActivityBridgeImpl(
      channel: channel,
      isIosOverride: isIosOverride,
    );
