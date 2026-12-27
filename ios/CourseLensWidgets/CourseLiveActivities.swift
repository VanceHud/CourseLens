#if canImport(ActivityKit)
  import ActivityKit
  import AppIntents
  import SwiftUI
  import WidgetKit

  // MARK: - 1. Course Schedule Live Activity (Dynamic Island + Lock Screen)

  @available(iOS 16.2, *)
  struct CourseScheduleLiveActivity: Widget {
    var body: some WidgetConfiguration {
      ActivityConfiguration(for: CourseScheduleAttributes.self) { context in
        CourseScheduleLockScreenView(
          attributes: context.attributes,
          state: context.state
        )
        .widgetURL(CourseLensDeepLinks.schedule)
      } dynamicIsland: { context in
        let state = context.state
        let islandAccent = CourseLensWidgetPalette.courseAccent(
          for: state.colorIndex,
          colorScheme: .dark
        )
        let isOngoing = state.phase == "ongoing"
        let timerRange = LiveActivityTimerHelper.safeClosedRange(
          startEpochSec: state.timerStartEpochSec,
          endEpochSec: state.timerEndEpochSec
        )

        return DynamicIsland {
          DynamicIslandExpandedRegion(.leading) {
            HStack(spacing: 5) {
              Circle()
                .fill(islandAccent)
                .frame(width: 7, height: 7)
              Text(CourseLiveActivityLabels.phaseBadge(state: state))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(islandAccent)
                .lineLimit(1)
              if !state.periodBadge.isEmpty {
                Text(state.periodBadge)
                  .font(.system(size: 10.5, weight: .medium))
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
            }
          }

          DynamicIslandExpandedRegion(.trailing) {
            HStack(spacing: 3) {
              Text(isOngoing ? "剩" : "距上课")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
              Text(timerInterval: timerRange, countsDown: true)
                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isOngoing ? islandAccent : .white)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 42, maxWidth: 64, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
          }

          DynamicIslandExpandedRegion(.center) {
            VStack(alignment: .leading, spacing: 3) {
              Text(state.courseName)
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

              HStack(spacing: 8) {
                if !state.location.isEmpty {
                  Label(state.location, systemImage: "mappin.and.ellipse")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                }
                Text(state.clockRange)
                  .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                  .foregroundStyle(.white.opacity(0.68))
                  .lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }

          DynamicIslandExpandedRegion(.bottom) {
            VStack(spacing: 7) {
              if isOngoing, state.endEpochSec > state.startEpochSec {
                let courseRange = LiveActivityTimerHelper.safeClosedRange(
                  startEpochSec: state.startEpochSec,
                  endEpochSec: state.endEpochSec
                )
                ProgressView(timerInterval: courseRange, countsDown: false) {
                  EmptyView()
                } currentValueLabel: {
                  EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(islandAccent)
              }

              HStack(spacing: 8) {
                if !state.nextCourseName.isEmpty {
                  HStack(spacing: 4) {
                    Text("下节")
                      .font(.system(size: 10.5, weight: .semibold))
                      .foregroundStyle(islandAccent)
                    Text(CourseLiveActivityLabels.nextTeaserText(state: state))
                      .font(.system(size: 11, weight: .medium).monospacedDigit())
                      .foregroundStyle(.white.opacity(0.76))
                      .lineLimit(1)
                  }
                } else {
                  Text(CourseLiveActivityLabels.lastSlotFootnote(state: state))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                CourseAdvanceInteractiveButton(
                  state: state,
                  accent: islandAccent,
                  isOnDarkIsland: true
                )
              }
            }
          }
        } compactLeading: {
          HStack(spacing: 4) {
            Image(systemName: isOngoing ? "book.fill" : "clock.fill")
              .font(.system(size: 10.5, weight: .semibold))
              .foregroundStyle(islandAccent)
            Text(state.periodBadge.isEmpty ? "课表" : state.periodBadge)
              .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
              .foregroundStyle(.white)
              .lineLimit(1)
          }
          .padding(.leading, 2)
        } compactTrailing: {
          Text(timerInterval: timerRange, countsDown: true)
            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(isOngoing ? islandAccent : .white)
            .multilineTextAlignment(.trailing)
            .frame(minWidth: 34, maxWidth: 52, alignment: .trailing)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.trailing, 2)
        } minimal: {
          Image(systemName: isOngoing ? "book.fill" : "clock.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(islandAccent)
        }
        .widgetURL(CourseLensDeepLinks.schedule)
        .keylineTint(islandAccent)
      }
    }
  }

  @available(iOS 16.2, *)
  private struct CourseScheduleLockScreenView: View {
    let attributes: CourseScheduleAttributes
    let state: CourseScheduleAttributes.ContentState

    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
      CourseLensWidgetPalette.courseAccent(for: state.colorIndex, colorScheme: colorScheme)
    }

    private var isOngoing: Bool {
      state.phase == "ongoing"
    }

    private var timerRange: ClosedRange<Date> {
      LiveActivityTimerHelper.safeClosedRange(
        startEpochSec: state.timerStartEpochSec,
        endEpochSec: state.timerEndEpochSec
      )
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 9) {
        // Header row: status pill + period + live countdown
        HStack(alignment: .center, spacing: 6) {
          HStack(spacing: 4) {
            Circle()
              .fill(accent)
              .frame(width: 6.5, height: 6.5)
            Text(CourseLiveActivityLabels.phaseBadge(state: state))
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(accent)
          }
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(
            Capsule().fill(accent.opacity(colorScheme == .dark ? 0.22 : 0.13))
          )

          if !state.periodBadge.isEmpty {
            Text(state.periodBadge)
              .font(.system(size: 11, weight: .semibold).monospacedDigit())
              .foregroundStyle(.secondary)
          }

          if !state.teachingWeekBadge.isEmpty {
            Text("· \(state.teachingWeekBadge)")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }

          if attributes.isDemo {
            Text("演示")
              .font(.system(size: 9.5, weight: .semibold))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 5)
              .padding(.vertical, 1.5)
              .background(Capsule().fill(Color.secondary.opacity(0.16)))
          }

          Spacer(minLength: 4)

          HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(timerInterval: timerRange, countsDown: true)
              .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
              .foregroundStyle(isOngoing ? accent : .primary)
              .multilineTextAlignment(.trailing)
              .frame(minWidth: 44, maxWidth: 74, alignment: .trailing)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
            Text(isOngoing ? "后下课" : "后上课")
              .font(.system(size: 10.5, weight: .medium))
              .foregroundStyle(.secondary)
          }
        }

        // Course title & location/time metadata
        VStack(alignment: .leading, spacing: 3.5) {
          Text(state.courseName)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.primary)
            .lineLimit(1)

          HStack(spacing: 10) {
            if !state.location.isEmpty {
              Label(state.location, systemImage: "mappin.and.ellipse")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Label(state.clockRange, systemImage: "clock")
              .font(.system(size: 12, weight: .medium).monospacedDigit())
              .foregroundStyle(.secondary)
              .lineLimit(1)
            if !state.teacher.isEmpty {
              Text(state.teacher)
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            }
          }
        }

        // Native real-time progress bar while class is in session
        if isOngoing, state.endEpochSec > state.startEpochSec {
          let courseRange = LiveActivityTimerHelper.safeClosedRange(
            startEpochSec: state.startEpochSec,
            endEpochSec: state.endEpochSec
          )
          ProgressView(timerInterval: courseRange, countsDown: false) {
            EmptyView()
          } currentValueLabel: {
            EmptyView()
          }
          .progressViewStyle(.linear)
          .tint(accent)
        }

        // Footer: next class teaser + iOS 17 interactive "下一节 ▸" button
        HStack(spacing: 8) {
          if !state.nextCourseName.isEmpty {
            HStack(spacing: 4) {
              Text("下节")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
              Text(CourseLiveActivityLabels.nextTeaserText(state: state))
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
          } else {
            Text(CourseLiveActivityLabels.lastSlotFootnote(state: state))
              .font(.system(size: 11.5))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }

          Spacer(minLength: 4)

          CourseAdvanceInteractiveButton(
            state: state,
            accent: accent,
            isOnDarkIsland: false
          )
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 13)
      .activitySystemActionForegroundColor(accent)
    }
  }

  @available(iOS 16.2, *)
  private struct CourseAdvanceInteractiveButton: View {
    let state: CourseScheduleAttributes.ContentState
    let accent: Color
    let isOnDarkIsland: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var buttonLabel: String {
      if !state.nextCourseName.isEmpty {
        return "下一节 ▸"
      }
      return state.isManualPreview ? "回当前" : "刷新"
    }

    var body: some View {
      if #available(iOS 17.0, *) {
        Button(intent: AdvanceClassLiveActivityIntent()) {
          Text(buttonLabel)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isOnDarkIsland ? .white : accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
              Capsule()
                .fill(
                  isOnDarkIsland
                    ? accent.opacity(0.32)
                    : accent.opacity(colorScheme == .dark ? 0.22 : 0.14)
                )
            )
        }
        .buttonStyle(.plain)
      }
    }
  }

  // MARK: - 2. Course Grab Live Activity (Dynamic Island + Lock Screen)

  @available(iOS 16.2, *)
  struct CourseGrabLiveActivity: Widget {
    var body: some WidgetConfiguration {
      ActivityConfiguration(for: CourseGrabAttributes.self) { context in
        CourseGrabLockScreenView(
          attributes: context.attributes,
          state: context.state
        )
        .widgetURL(CourseLensDeepLinks.grab)
      } dynamicIsland: { context in
        let state = context.state
        let statusTint = GrabLiveActivityVisuals.tintColor(for: state, isDark: true)
        let cooldownRange = GrabLiveActivityVisuals.cooldownRange(for: state)
        let shortOutcome = GrabLiveActivityVisuals.shortOutcomeBadge(for: state)

        return DynamicIsland {
          DynamicIslandExpandedRegion(.leading) {
            HStack(spacing: 5) {
              Image(systemName: "bolt.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(statusTint)
              Text(state.modeLabel.isEmpty ? "抢课引擎" : state.modeLabel)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            }
          }

          DynamicIslandExpandedRegion(.trailing) {
            Text(shortOutcome)
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(statusTint)
              .padding(.horizontal, 7)
              .padding(.vertical, 2.5)
              .background(Capsule().fill(statusTint.opacity(0.22)))
              .lineLimit(1)
          }

          DynamicIslandExpandedRegion(.center) {
            VStack(alignment: .leading, spacing: 2.5) {
              Text(state.targetCourseName.isEmpty ? "抢课队列运行中" : state.targetCourseName)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

              if !state.targetSectionName.isEmpty {
                Text(state.targetSectionName)
                  .font(.system(size: 11.5, weight: .medium))
                  .foregroundStyle(.white.opacity(0.72))
                  .lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
          }

          DynamicIslandExpandedRegion(.bottom) {
            VStack(alignment: .leading, spacing: 5) {
              HStack(spacing: 8) {
                Text("#\(max(0, state.attemptCount)) 次尝试")
                  .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                  .foregroundStyle(.white)
                Text("· 队列 \(max(0, state.activeCount)) 门")
                  .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                  .foregroundStyle(.white.opacity(0.74))

                Spacer(minLength: 4)

                if let cooldownRange {
                  HStack(spacing: 3) {
                    Text("下拍")
                      .font(.system(size: 10.5))
                      .foregroundStyle(.white.opacity(0.65))
                    Text(timerInterval: cooldownRange, countsDown: true)
                      .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                      .foregroundStyle(statusTint)
                      .multilineTextAlignment(.trailing)
                      .frame(minWidth: 32, maxWidth: 48, alignment: .trailing)
                      .lineLimit(1)
                  }
                }
              }

              if !state.summary.isEmpty {
                Text(state.summary)
                  .font(.system(size: 11))
                  .foregroundStyle(.white.opacity(0.72))
                  .lineLimit(1)
              }
            }
          }
        } compactLeading: {
          HStack(spacing: 4) {
            Image(systemName: "bolt.fill")
              .font(.system(size: 11, weight: .bold))
              .foregroundStyle(statusTint)
            Circle()
              .fill(statusTint)
              .frame(width: 6, height: 6)
          }
          .padding(.leading, 3)
        } compactTrailing: {
          if let cooldownRange {
            Text(timerInterval: cooldownRange, countsDown: true)
              .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
              .foregroundStyle(statusTint)
              .multilineTextAlignment(.trailing)
              .frame(minWidth: 32, maxWidth: 48, alignment: .trailing)
              .lineLimit(1)
              .minimumScaleFactor(0.75)
              .padding(.trailing, 2)
          } else {
            Text("#\(max(0, state.attemptCount))")
              .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
              .foregroundStyle(statusTint)
              .lineLimit(1)
              .padding(.trailing, 3)
          }
        } minimal: {
          Image(systemName: "bolt.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(statusTint)
        }
        .widgetURL(CourseLensDeepLinks.grab)
        .keylineTint(statusTint)
      }
    }
  }

  @available(iOS 16.2, *)
  private struct CourseGrabLockScreenView: View {
    let attributes: CourseGrabAttributes
    let state: CourseGrabAttributes.ContentState

    @Environment(\.colorScheme) private var colorScheme

    private var statusTint: Color {
      GrabLiveActivityVisuals.tintColor(for: state, isDark: colorScheme == .dark)
    }

    private var cooldownRange: ClosedRange<Date>? {
      GrabLiveActivityVisuals.cooldownRange(for: state)
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 8) {
        // Header row: bolt + mode pill + demo badge + outcome pill
        HStack(spacing: 6) {
          HStack(spacing: 4) {
            Image(systemName: "bolt.fill")
              .font(.system(size: 10.5, weight: .bold))
            Text(state.modeLabel.isEmpty ? "抢课队列" : state.modeLabel)
              .font(.system(size: 11, weight: .semibold))
          }
          .foregroundStyle(statusTint)
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(
            Capsule().fill(statusTint.opacity(colorScheme == .dark ? 0.22 : 0.13))
          )

          if attributes.isDemo {
            Text("演示")
              .font(.system(size: 9.5, weight: .semibold))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 5)
              .padding(.vertical, 1.5)
              .background(Capsule().fill(Color.secondary.opacity(0.16)))
          }

          Spacer(minLength: 4)

          Text(GrabLiveActivityVisuals.shortOutcomeBadge(for: state))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(statusTint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
              Capsule().fill(statusTint.opacity(colorScheme == .dark ? 0.22 : 0.13))
            )
            .lineLimit(1)
        }

        // Target course + teaching class
        VStack(alignment: .leading, spacing: 2.5) {
          Text(state.targetCourseName.isEmpty ? "抢课队列运行中" : state.targetCourseName)
            .font(.system(size: 16.5, weight: .bold))
            .foregroundStyle(.primary)
            .lineLimit(1)

          if !state.targetSectionName.isEmpty {
            Text(state.targetSectionName)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }

        // Attempt counter + queue count + live cooldown
        HStack(spacing: 8) {
          Label("#\(max(0, state.attemptCount)) 次尝试", systemImage: "arrow.triangle.2.circlepath")
            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)

          Text("· 待抢 \(max(0, state.activeCount)) 门")
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)

          Spacer(minLength: 4)

          if let cooldownRange {
            HStack(spacing: 3) {
              Text("下拍")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
              Text(timerInterval: cooldownRange, countsDown: true)
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(statusTint)
                .multilineTextAlignment(.trailing)
                .frame(minWidth: 36, maxWidth: 54, alignment: .trailing)
                .lineLimit(1)
            }
          } else {
            Text(state.running ? "轮询中" : "已停止")
              .font(.system(size: 11.5, weight: .semibold))
              .foregroundStyle(statusTint)
          }
        }

        if !state.summary.isEmpty {
          Text(state.summary)
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 13)
      .activitySystemActionForegroundColor(statusTint)
    }
  }

  // MARK: - Helpers

  @available(iOS 16.2, *)
  private enum LiveActivityTimerHelper {
    static func safeClosedRange(startEpochSec: Int64, endEpochSec: Int64) -> ClosedRange<Date> {
      let lower = TimeInterval(min(startEpochSec, endEpochSec))
      let upper = TimeInterval(max(startEpochSec, endEpochSec))
      return Date(timeIntervalSince1970: lower)...Date(timeIntervalSince1970: upper)
    }
  }

  @available(iOS 16.2, *)
  private enum CourseLiveActivityLabels {
    static func phaseBadge(state: CourseScheduleAttributes.ContentState) -> String {
      if state.isManualPreview {
        return "后续课程"
      }
      return state.phase == "ongoing" ? "正在上课" : "即将上课"
    }

    static func nextTeaserText(state: CourseScheduleAttributes.ContentState) -> String {
      var parts: [String] = []
      if !state.nextCourseClock.isEmpty {
        parts.append(state.nextCourseClock)
      }
      parts.append(state.nextCourseName)
      if !state.nextCourseLocation.isEmpty {
        parts.append(state.nextCourseLocation)
      }
      return parts.joined(separator: " ")
    }

    static func lastSlotFootnote(state: CourseScheduleAttributes.ContentState) -> String {
      if state.totalTodayCount > 1 {
        return "今日共 \(state.totalTodayCount) 节 · 已是最后一节"
      }
      return "今日共 1 节课程"
    }
  }

  @available(iOS 16.2, *)
  private enum GrabLiveActivityVisuals {
    static func tintColor(for state: CourseGrabAttributes.ContentState, isDark: Bool) -> Color {
      let code = state.outcomeCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      switch code {
      case "NEEDS_CONFIRMATION":
        return isDark
          ? Color(red: 0.984, green: 0.749, blue: 0.141) // Amber 400
          : Color(red: 0.851, green: 0.467, blue: 0.024) // Amber 600
      case "CONFLICT", "ROUND_CLOSED", "EXHAUSTED", "FAILED", "ERROR", "CIRCUIT_OPEN":
        return isDark
          ? Color(red: 0.973, green: 0.443, blue: 0.443) // Red 400
          : Color(red: 0.863, green: 0.149, blue: 0.149) // Red 600
      case "SUCCEEDED", "ALREADY_SELECTED":
        return isDark
          ? Color(red: 0.204, green: 0.827, blue: 0.600) // Emerald 400
          : Color(red: 0.020, green: 0.588, blue: 0.412) // Emerald 600
      default:
        if state.running {
          return isDark
            ? Color(red: 0.204, green: 0.827, blue: 0.600) // Green running
            : Color(red: 0.020, green: 0.588, blue: 0.412)
        }
        return isDark
          ? Color(red: 0.376, green: 0.647, blue: 0.980) // Blue queued/idle
          : Color(red: 0.145, green: 0.388, blue: 0.922)
      }
    }

    static func shortOutcomeBadge(for state: CourseGrabAttributes.ContentState) -> String {
      let label = state.outcomeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
      if !label.isEmpty {
        return label
      }
      let code = state.outcomeCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
      switch code {
      case "SUCCEEDED": return "已抢入"
      case "ALREADY_SELECTED": return "已在已选"
      case "NEEDS_CONFIRMATION": return "待核实"
      case "SUBMITTED": return "提交中"
      case "NO_CAPACITY": return "暂无余量"
      case "CONFLICT": return "时间冲突"
      case "ROUND_CLOSED": return "轮次未开"
      case "EXHAUSTED": return "已达上限"
      case "FAILED", "ERROR": return "执行失败"
      default:
        return state.running ? "运行中" : "排队待命"
      }
    }

    static func cooldownRange(for state: CourseGrabAttributes.ContentState) -> ClosedRange<Date>? {
      guard state.running, let next = state.nextAttemptEpochSec else {
        return nil
      }
      let start = state.updatedAtEpochSec
      guard next > start + 0.5 else {
        return nil
      }
      return Date(timeIntervalSince1970: start)...Date(timeIntervalSince1970: next)
    }
  }
#endif
