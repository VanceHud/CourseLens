import SwiftUI
import WidgetKit

struct TodayScheduleWidget: Widget {
  static let kind = "TodayScheduleWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: GlanceTimelineProvider()) { entry in
      TodayScheduleWidgetView(entry: entry)
        .courseLensWidgetSurface(isAccessory: false)
        .widgetURL(CourseLensDeepLinks.schedule)
    }
    .configurationDisplayName("今日课表")
    .description("一览今日课程时间线与最近考试倒计时，下课后自动切换明日预告。")
    .supportedFamilies([.systemMedium])
  }
}

private struct TodayScheduleWidgetView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    let display = entry.todayScheduleDisplay(maxRows: 4)

    VStack(alignment: .leading, spacing: 7) {
      headerRow(display: display)

      if display.isEmptySnapshot {
        WidgetEmptyStateView(
          icon: "calendar.badge.clock",
          title: "尚未同步课表",
          subtitle: "打开 CourseLens 登录后即可查看今日课程时间线",
          compact: true
        )
      } else if display.visibleClasses.isEmpty {
        WidgetEmptyStateView(
          icon: display.totalCount > 0 ? "checkmark.circle.fill" : (display.inTerm ? "sun.max.fill" : "sparkles"),
          title: display.sectionTitle,
          subtitle: display.totalCount > 0
            ? "今日 \(display.totalCount) 节课程已全部完成，明日无课"
            : "近期暂无排课安排，自由支配今天吧",
          compact: true
        )
      } else {
        VStack(spacing: 4) {
          ForEach(display.visibleClasses) { course in
            TodayTimelineRowView(
              course: course,
              phase: entry.phase(for: course, isTomorrowPreview: display.isTomorrowPreview)
            )
          }
        }
        .frame(maxHeight: .infinity, alignment: .top)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func headerRow(display: TodayScheduleDisplay) -> some View {
    HStack(alignment: .center, spacing: 6) {
      HStack(spacing: 5) {
        if let week = display.teachingWeekBadge {
          WidgetStatusPill(
            text: week,
            accent: CourseLensWidgetPalette.brandAccent
          )
        }

        Text(display.dateSubtitle)
          .font(.system(size: 12.5, weight: .semibold))
          .foregroundStyle(.primary)
          .lineLimit(1)

        if display.isTomorrowPreview {
          Text(display.sectionTitle)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
      }

      Spacer(minLength: 4)

      if let exam = entry.nearestExam, !display.isEmptySnapshot {
        let urgency = CourseLensWidgetPalette.examUrgencyColor(
          daysLeft: exam.daysLeft,
          colorScheme: colorScheme
        )
        Link(destination: CourseLensDeepLinks.exams) {
          HStack(spacing: 3.5) {
            Image(systemName: "graduationcap.fill")
              .font(.system(size: 9, weight: .bold))
            Text("\(GlanceFormatting.truncate(exam.exam.name, maxChars: 5))·\(exam.shortBadgeText)")
              .font(.system(size: 10, weight: .semibold).monospacedDigit())
              .lineLimit(1)
          }
          .foregroundStyle(renderingMode == .fullColor ? urgency : .primary)
          .padding(.horizontal, 6.5)
          .padding(.vertical, 2.5)
          .background(
            Capsule()
              .fill(
                renderingMode == .fullColor
                  ? urgency.opacity(colorScheme == .dark ? 0.20 : 0.12)
                  : Color.primary.opacity(0.12)
              )
          )
          .widgetAccentable()
        }
      } else if !display.isEmptySnapshot && display.totalCount > 0 {
        let countText = display.overflowCount > 0
          ? "余\(display.remainingCount)节 (+\(display.overflowCount))"
          : (display.isTomorrowPreview ? "共\(display.totalCount)节" : "余\(display.remainingCount)/\(display.totalCount)节")
        Text(countText)
          .font(.system(size: 10.5, weight: .medium).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
  }
}

private struct TodayTimelineRowView: View {
  let course: GlanceClass
  let phase: GlanceClassPhase

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    let accent = CourseLensWidgetPalette.courseAccent(
      for: course.colorIndex,
      colorScheme: colorScheme
    )
    let isOngoing = phase == .ongoing
    let isNext = phase == .nextUp
    let isCompleted = phase == .completed

    HStack(spacing: 7) {
      RoundedRectangle(cornerRadius: 1.5, style: .continuous)
        .fill(
          renderingMode == .fullColor
            ? (isCompleted ? accent.opacity(0.45) : accent)
            : Color.primary.opacity(isCompleted ? 0.35 : 0.9)
        )
        .frame(width: 3, height: 18)
        .widgetAccentable(isOngoing || isNext)

      Text(course.startClock)
        .font(.system(size: 11.5, weight: isOngoing || isNext ? .semibold : .medium).monospacedDigit())
        .foregroundStyle(isCompleted ? .secondary : .primary)
        .frame(width: 35, alignment: .leading)

      Text(course.name)
        .font(.system(size: 12, weight: isOngoing || isNext ? .semibold : .medium))
        .foregroundStyle(.primary)
        .lineLimit(1)
        .layoutPriority(1)

      Spacer(minLength: 4)

      if !course.location.isEmpty {
        Text(course.location)
          .font(.system(size: 10.5))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
      }

      if isOngoing {
        Text("上课中")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundStyle(renderingMode == .fullColor ? accent : .primary)
          .padding(.horizontal, 5)
          .padding(.vertical, 1.5)
          .background(
            Capsule()
              .fill(
                renderingMode == .fullColor
                  ? accent.opacity(colorScheme == .dark ? 0.24 : 0.14)
                  : Color.primary.opacity(0.14)
              )
          )
          .widgetAccentable()
      } else if isNext {
        Text("下节")
          .font(.system(size: 9.5, weight: .semibold))
          .foregroundStyle(renderingMode == .fullColor ? accent : .primary)
          .padding(.horizontal, 5)
          .padding(.vertical, 1.5)
          .background(
            Capsule()
              .fill(
                renderingMode == .fullColor
                  ? accent.opacity(colorScheme == .dark ? 0.18 : 0.11)
                  : Color.primary.opacity(0.10)
              )
          )
          .widgetAccentable()
      } else if isCompleted {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 10.5))
          .foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 3.5)
    .background(rowBackground(accent: accent, isOngoing: isOngoing, isNext: isNext))
    .opacity(isCompleted ? 0.45 : 1.0)
  }

  @ViewBuilder
  private func rowBackground(accent: Color, isOngoing: Bool, isNext: Bool) -> some View {
    if isOngoing {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(
          renderingMode == .fullColor
            ? accent.opacity(colorScheme == .dark ? 0.18 : 0.11)
            : Color.primary.opacity(0.10)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(
              renderingMode == .fullColor ? accent.opacity(0.32) : Color.primary.opacity(0.18),
              lineWidth: 0.6
            )
        )
    } else if isNext {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
    } else {
      Color.clear
    }
  }
}
