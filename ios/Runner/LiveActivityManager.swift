import Flutter
import Foundation

#if canImport(ActivityKit)
  import ActivityKit
#endif

/// Handles the `courselens/live_activity` Flutter MethodChannel inside `Runner`.
///
/// Kept completely free of `WidgetKit` / `PhotosUI` imports to avoid Xcode 27.2's
/// `_PhotosUI_WidgetKit` cross-import shadowing issue.
final class LiveActivityManager {
  static let channelName = "courselens/live_activity"

  private var channel: FlutterMethodChannel?
  private let operationQueueLock = NSLock()
  private var lastOperationTask: Task<Void, Never>?

  func register(with registrar: FlutterApplicationRegistrar) {
    let methodChannel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: registrar.messenger()
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      self.handleMethodCall(call, result: result)
    }
    self.channel = methodChannel
  }

  /// Serializes all async ActivityKit operations in strict FIFO order so calls like
  /// `endAllActivities` immediately followed by `startOrUpdateCourseActivity` can never race.
  private func enqueueOperation(_ operation: @escaping () async -> Void) {
    operationQueueLock.lock()
    let previousTask = lastOperationTask
    let nextTask = Task<Void, Never> {
      if let previousTask {
        await previousTask.value
      }
      await operation()
    }
    lastOperationTask = nextTask
    operationQueueLock.unlock()
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getStatus":
      handleGetStatus(result: result)

    case "startOrUpdateCourseActivity":
      let args = call.arguments as? [String: Any] ?? [:]
      let snapshotJson = args["snapshotJson"] as? String
      handleStartOrUpdateCourse(snapshotJson: snapshotJson, result: result)

    case "endCourseActivity":
      handleEndCourse(result: result)

    case "startOrUpdateGrabActivity":
      let args = call.arguments as? [String: Any] ?? [:]
      handleStartOrUpdateGrab(args: args, result: result)

    case "endGrabActivity":
      let args = call.arguments as? [String: Any] ?? [:]
      handleEndGrab(args: args, result: result)

    case "endAllActivities":
      handleEndAll(result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleGetStatus(result: @escaping FlutterResult) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        enqueueOperation {
          let payload: [String: Any] = [
            "supported": true,
            "activitiesEnabled": CourseLiveActivityController.isActivitiesEnabled(),
            "courseActivityActive": CourseLiveActivityController.isCourseActivityActive(),
            "grabActivityActive": CourseLiveActivityController.isGrabActivityActive(),
          ]
          DispatchQueue.main.async {
            result(payload)
          }
        }
        return
      }
    #endif
    result([
      "supported": false,
      "activitiesEnabled": false,
      "courseActivityActive": false,
      "grabActivityActive": false,
    ])
  }

  private func handleStartOrUpdateCourse(
    snapshotJson: String?,
    result: @escaping FlutterResult
  ) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        enqueueOperation {
          let outcome = await CourseLiveActivityController.startOrUpdateCourse(
            snapshotJson: snapshotJson
          )
          DispatchQueue.main.async {
            result([
              "active": outcome.active,
              "phase": outcome.phase,
              "courseName": outcome.courseName,
              "reason": outcome.reason,
            ])
          }
        }
        return
      }
    #endif
    result([
      "active": false,
      "phase": "unsupported",
      "courseName": "",
      "reason": "unsupported",
    ])
  }

  private func handleEndCourse(result: @escaping FlutterResult) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        enqueueOperation {
          await CourseLiveActivityController.endCourseActivities()
          DispatchQueue.main.async {
            result(true)
          }
        }
        return
      }
    #endif
    result(true)
  }

  private func handleStartOrUpdateGrab(
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        let schoolLabelRaw =
          (args["schoolLabel"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let attributes = CourseGrabAttributes(
          schoolLabel: schoolLabelRaw.isEmpty ? "CourseLens" : schoolLabelRaw,
          isDemo: args["isDemo"] as? Bool ?? false
        )
        let nextAttemptEpochSec = (args["nextAttemptEpochSec"] as? NSNumber)?.doubleValue
        let state = CourseGrabAttributes.ContentState(
          running: args["running"] as? Bool ?? true,
          modeLabel: (args["modeLabel"] as? String) ?? "满员捡漏",
          targetCourseName: (args["targetCourseName"] as? String) ?? "",
          targetSectionName: (args["targetSectionName"] as? String) ?? "",
          attemptCount: max(0, (args["attemptCount"] as? NSNumber)?.intValue ?? 0),
          activeCount: max(0, (args["activeCount"] as? NSNumber)?.intValue ?? 0),
          outcomeCode: (args["outcomeCode"] as? String) ?? "",
          outcomeLabel: (args["outcomeLabel"] as? String) ?? "",
          updatedAtEpochSec: Date().timeIntervalSince1970,
          nextAttemptEpochSec: nextAttemptEpochSec,
          summary: (args["summary"] as? String) ?? ""
        )

        enqueueOperation {
          let active = await CourseLiveActivityController.startOrUpdateGrab(
            attributes: attributes,
            state: state
          )
          DispatchQueue.main.async {
            result(["active": active])
          }
        }
        return
      }
    #endif
    result(["active": false])
  }

  private func handleEndGrab(
    args: [String: Any],
    result: @escaping FlutterResult
  ) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        let finalSummary = args["finalSummary"] as? String
        let outcomeCode = args["outcomeCode"] as? String
        let outcomeLabel = args["outcomeLabel"] as? String
        let keepBriefly = args["keepBriefly"] as? Bool ?? false

        enqueueOperation {
          await CourseLiveActivityController.endGrabActivities(
            finalSummary: finalSummary,
            outcomeCode: outcomeCode,
            outcomeLabel: outcomeLabel,
            keepBriefly: keepBriefly
          )
          DispatchQueue.main.async {
            result(true)
          }
        }
        return
      }
    #endif
    result(true)
  }

  private func handleEndAll(result: @escaping FlutterResult) {
    #if canImport(ActivityKit)
      if #available(iOS 16.2, *) {
        enqueueOperation {
          await CourseLiveActivityController.endAllActivities()
          DispatchQueue.main.async {
            result(true)
          }
        }
        return
      }
    #endif
    result(true)
  }
}
