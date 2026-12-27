import SwiftUI
import WidgetKit

struct NextClassWidget: Widget {
  static let kind = "NextClassWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: GlanceTimelineProvider()) { entry in
      NextClassWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("下节课脉冲")
    .description("实时显示正在上的课程进度、下一节课倒计时，以及锁屏快速预览。")
    .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
  }
}

private struct NextClassWidgetEntryView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.widgetFamily) private var family

  private var targetURL: URL {
    if case .examFallback = entry.nextClassPulse {
      return CourseLensDeepLinks.exams
    }
    return CourseLensDeepLinks.schedule
  }

  var body: some View {
    Group {
      switch family {
      case .accessoryRectangular:
        NextClassAccessoryRectangularView(entry: entry)
          .courseLensWidgetSurface(isAccessory: true)
      case .accessoryInline:
        NextClassAccessoryInlineView(entry: entry)
          .courseLensWidgetSurface(isAccessory: true)
      default:
        NextClassSmallView(entry: entry)
          .courseLensWidgetSurface(isAccessory: false)
      }
    }
    .widgetURL(targetURL)
  }
}

// MARK: - Home Screen (systemSmall)

private struct NextClassSmallView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    switch entry.nextClassPulse {
    case let .ongoing(course, remainingMinutes, progress, nextToday):
      ongoingView(
        course: course,
        remainingMinutes: remainingMinutes,
        progress: progress,
        nextToday: nextToday
      )

    case let .upcomingToday(course, startsInMinutes):
      upcomingTodayView(course: course, startsInMinutes: startsInMinutes)

    case let .upcomingFuture(course, dayPrefix, dayDetail, totalCount):
      upcomingFutureView(
        course: course,
        dayPrefix: dayPrefix,
        dayDetail: dayDetail,
        totalCount: totalCount
      )

    case let .examFallback(summary):
      examFallbackView(summary: summary)

    case let .free(inTerm, completedTodayCount):
      freeView(inTerm: inTerm, completedTodayCount: completedTodayCount)

    case .empty:
      WidgetEmptyStateView(
        icon: "calendar.badge.clock",
        title: "尚未同步课表",
        subtitle: "打开 CourseLens 登录后即可实时展示",
        compact: true
      )
    }
  }

  private func ongoingView(
    course: GlanceClass,
    remainingMinutes: Int,
    progress: Double,
    nextToday: GlanceClass?
  ) -> some View {
    let accent = CourseLensWidgetPalette.courseAccent(
      for: course.colorIndex,
      colorScheme: colorScheme
    )

    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        Circle()
          .fill(renderingMode == .fullColor ? accent : .primary)
          .frame(width: 6.5, height: 6.5)
          .widgetAccentable()

        Text("正在上课")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(renderingMode == .fullColor ? accent : .primary)
          .widgetAccentable()

        Spacer(minLength: 2)

        Text("剩\(remainingMinutes)m")
          .font(.system(size: 11.5, weight: .bold).monospacedDigit())
          .foregroundStyle(.primary)
      }

      Text(course.name)
        .font(.system(size: 15.5, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)

      Spacer(minLength: 0)

      VStack(alignment: .leading, spacing: 4) {
        if !course.location.isEmpty {
          Label(course.location, systemImage: "mappin.and.ellipse")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }

        HStack(spacing: 4) {
          Text(course.clockRangeText)
            .font(.system(size: 10.5).monospacedDigit())
            .foregroundStyle(.secondary)
          Spacer(minLength: 2)
          if let nextToday {
            Text("下节 \(nextToday.startClock)")
              .font(.system(size: 9.5, weight: .medium).monospacedDigit())
              .foregroundStyle(.tertiary)
          }
        }

        liveProgressBar(course: course, fallbackProgress: progress, accent: accent)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func liveProgressBar(
    course: GlanceClass,
    fallbackProgress: Double,
    accent: Color
  ) -> some View {
    if !entry.isPlaceholder,
       course.endEpochSec > course.startEpochSec,
       entry.date < course.endDate
    {
      ProgressView(
        timerInterval: course.startDate...course.endDate,
        countsDown: false
      ) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.linear)
      .tint(accent)
      .widgetAccentable()
    } else {
      ProgressView(value: max(0.0, min(1.0, fallbackProgress)))
        .progressViewStyle(.linear)
        .tint(accent)
        .widgetAccentable()
    }
  }

  private func upcomingTodayView(course: GlanceClass, startsInMinutes: Int) -> some View {
    let accent = CourseLensWidgetPalette.courseAccent(
      for: course.colorIndex,
      colorScheme: colorScheme
    )

    return VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        WidgetStatusPill(text: "下一节", accent: accent)
        Spacer(minLength: 2)
        Text(GlanceFormatting.compactStartsInText(minutes: startsInMinutes))
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .foregroundStyle(renderingMode == .fullColor ? accent : .primary)
          .widgetAccentable()
      }

      Text(course.name)
        .font(.system(size: 15.5, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)

      Spacer(minLength: 0)

      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
          Text(course.startClock)
            .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
          Text(course.periodBadgeText)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
        }

        if !course.location.isEmpty {
          Label(course.location, systemImage: "mappin.and.ellipse")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func upcomingFutureView(
    course: GlanceClass,
    dayPrefix: String,
    dayDetail: String,
    totalCount: Int
  ) -> some View {
    let accent = CourseLensWidgetPalette.courseAccent(
      for: course.colorIndex,
      colorScheme: colorScheme
    )

    return VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        WidgetStatusPill(text: dayPrefix, accent: accent)
        Spacer(minLength: 2)
        Text(dayDetail)
          .font(.system(size: 10.5, weight: .medium))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }

      Text(course.name)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)

      Spacer(minLength: 0)

      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text(course.startClock)
            .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(.primary)
          Text("共\(totalCount)节")
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }

        if !course.location.isEmpty {
          Label(course.location, systemImage: "mappin.and.ellipse")
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func examFallbackView(summary: ExamCountdownSummary) -> some View {
    let urgency = CourseLensWidgetPalette.examUrgencyColor(
      daysLeft: summary.daysLeft,
      colorScheme: colorScheme
    )

    return VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 4) {
        WidgetStatusPill(text: "近期考试", accent: urgency, icon: "graduationcap.fill")
        Spacer(minLength: 2)
        Text(summary.shortBadgeText)
          .font(.system(size: 11, weight: .bold).monospacedDigit())
          .foregroundStyle(renderingMode == .fullColor ? urgency : .primary)
          .widgetAccentable()
      }

      Text(summary.exam.name)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)

      Spacer(minLength: 0)

      VStack(alignment: .leading, spacing: 2.5) {
        Text(summary.compactDateAndTime)
          .font(.system(size: 10.5).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)

        if !summary.compactLocationAndSeat.isEmpty {
          Text(summary.compactLocationAndSeat)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func freeView(inTerm: Bool, completedTodayCount: Int) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Image(systemName: completedTodayCount > 0 ? "checkmark.circle.fill" : (inTerm ? "sun.max.fill" : "sparkles"))
          .font(.system(size: 18))
          .foregroundStyle(CourseLensWidgetPalette.brandAccent)
          .widgetAccentable()

        Spacer(minLength: 2)

        if let week = entry.teachingWeekBadge {
          Text(week)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
      }

      Spacer(minLength: 0)

      Text(completedTodayCount > 0 ? "今日已下课" : (inTerm ? "今日无课" : "当前非教学周"))
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(1)

      Text(completedTodayCount > 0 ? "今日已完成 \(completedTodayCount) 节课程" : "近期暂无排课安排")
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}

// MARK: - Lock Screen Rectangular (accessoryRectangular)

private struct NextClassAccessoryRectangularView: View {
  let entry: GlanceTimelineEntry

  var body: some View {
    switch entry.nextClassPulse {
    case let .ongoing(course, remainingMinutes, _, _):
      VStack(alignment: .leading, spacing: 1.5) {
        HStack(spacing: 4) {
          Image(systemName: "circle.fill")
            .font(.system(size: 6))
          Text("正在上课 · 剩\(remainingMinutes)m")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .widgetAccentable()

        Text(course.name)
          .font(.system(size: 13.5, weight: .bold))
          .lineLimit(1)

        Text(detailLine(clock: course.clockRangeText, location: course.location))
          .font(.system(size: 11).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

    case let .upcomingToday(course, startsInMinutes):
      VStack(alignment: .leading, spacing: 1.5) {
        Text("下节 · \(GlanceFormatting.compactStartsInText(minutes: startsInMinutes))")
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .widgetAccentable()

        Text(course.name)
          .font(.system(size: 13.5, weight: .bold))
          .lineLimit(1)

        Text(detailLine(clock: course.startClock, location: course.location))
          .font(.system(size: 11).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

    case let .upcomingFuture(course, dayPrefix, dayDetail, _):
      VStack(alignment: .leading, spacing: 1.5) {
        Text("\(dayPrefix) · \(dayDetail)")
          .font(.system(size: 11, weight: .semibold))
          .widgetAccentable()

        Text(course.name)
          .font(.system(size: 13.5, weight: .bold))
          .lineLimit(1)

        Text(detailLine(clock: course.startClock, location: course.location))
          .font(.system(size: 11).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

    case let .examFallback(summary):
      VStack(alignment: .leading, spacing: 1.5) {
        Text("考试倒计时 · \(summary.fullBadgeText)")
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .widgetAccentable()

        Text(summary.exam.name)
          .font(.system(size: 13.5, weight: .bold))
          .lineLimit(1)

        Text(detailLine(clock: summary.compactDateAndTime, location: summary.compactLocationAndSeat))
          .font(.system(size: 11).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

    case let .free(inTerm, completedTodayCount):
      VStack(alignment: .leading, spacing: 2) {
        Text("CourseLens")
          .font(.system(size: 10.5, weight: .semibold))
          .widgetAccentable()
        Text(completedTodayCount > 0 ? "今日课程已结束" : (inTerm ? "今日无课" : "当前非教学周"))
          .font(.system(size: 13, weight: .bold))
          .lineLimit(1)
        Text(entry.headerDateText)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

    case .empty:
      VStack(alignment: .leading, spacing: 2) {
        Text("CourseLens")
          .font(.system(size: 10.5, weight: .semibold))
          .widgetAccentable()
        Text("尚未同步课表")
          .font(.system(size: 13, weight: .bold))
          .lineLimit(1)
        Text("轻点打开 App 同步")
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
  }

  private func detailLine(clock: String, location: String) -> String {
    let trimmedClock = clock.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedLoc = location.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedClock.isEmpty && !trimmedLoc.isEmpty {
      return "\(trimmedClock) · \(trimmedLoc)"
    }
    return trimmedClock.isEmpty ? trimmedLoc : trimmedClock
  }
}

// MARK: - Lock Screen Inline (accessoryInline)

private struct NextClassAccessoryInlineView: View {
  let entry: GlanceTimelineEntry

  var body: some View {
    switch entry.nextClassPulse {
    case let .ongoing(course, remainingMinutes, _, _):
      let shortName = GlanceFormatting.truncate(course.name, maxChars: 7)
      Label("\(shortName) · 剩\(remainingMinutes)m", systemImage: "book.fill")

    case let .upcomingToday(course, _):
      let shortName = GlanceFormatting.truncate(course.name, maxChars: 6)
      let shortLoc = GlanceFormatting.truncate(course.location, maxChars: 6)
      if shortLoc.isEmpty {
        Label("\(course.startClock) \(shortName)", systemImage: "clock")
      } else {
        Label("\(course.startClock) \(shortName) · \(shortLoc)", systemImage: "clock")
      }

    case let .upcomingFuture(course, dayPrefix, dayDetail, _):
      let isTomorrow = dayPrefix == "明日首节"
      let compactDay: String = {
        if isTomorrow {
          return "明"
        }
        let trimmed = dayDetail.trimmingCharacters(in: .whitespacesAndNewlines)
        if let weekdayPart = trimmed.split(separator: " ").last, !weekdayPart.isEmpty {
          return String(weekdayPart)
        }
        return trimmed.isEmpty ? "下节" : trimmed
      }()
      let shortName = GlanceFormatting.truncate(course.name, maxChars: isTomorrow ? 7 : 6)
      Label(
        "\(compactDay) \(course.startClock) \(shortName)",
        systemImage: isTomorrow ? "sunrise" : "calendar"
      )

    case let .examFallback(summary):
      let shortName = GlanceFormatting.truncate(summary.exam.name, maxChars: 6)
      if summary.daysLeft == 0 {
        Label("今天 \(shortName)考试", systemImage: "graduationcap")
      } else {
        Label("距\(shortName)考试 \(summary.daysLeft)天", systemImage: "graduationcap")
      }

    case let .free(inTerm, completedTodayCount):
      Label(
        completedTodayCount > 0 ? "今日已下课" : (inTerm ? "今日无课" : "假期中"),
        systemImage: "calendar"
      )

    case .empty:
      Label("CourseLens", systemImage: "calendar")
    }
  }
}
