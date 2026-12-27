import SwiftUI
import WidgetKit

struct ExamCountdownWidget: Widget {
  static let kind = "ExamCountdownWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: GlanceTimelineProvider()) { entry in
      ExamCountdownWidgetEntryView(entry: entry)
        .courseLensWidgetSurface(isAccessory: false)
        .widgetURL(CourseLensDeepLinks.exams)
    }
    .configurationDisplayName("考试倒计时")
    .description("突出展示最近一场考试的剩余天数、时间、考场与座位号。")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct ExamCountdownWidgetEntryView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.widgetFamily) private var family

  var body: some View {
    switch family {
    case .systemMedium:
      ExamCountdownMediumView(entry: entry)
    default:
      ExamCountdownSmallView(entry: entry)
    }
  }
}

// MARK: - Small Exam Hero Card

private struct ExamCountdownSmallView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    let exams = entry.upcomingExams
    guard let first = exams.first else {
      return AnyView(
        WidgetEmptyStateView(
          icon: entry.isEmptySnapshot ? "calendar.badge.clock" : "checkmark.seal",
          title: entry.isEmptySnapshot ? "尚未同步考试" : "近期暂无考试",
          subtitle: entry.isEmptySnapshot ? "打开 CourseLens 登录后同步" : "暂无待考科目安排",
          compact: true
        )
      )
    }

    let urgency = CourseLensWidgetPalette.examUrgencyColor(
      daysLeft: first.daysLeft,
      colorScheme: colorScheme
    )

    return AnyView(
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 4) {
          WidgetStatusPill(text: "考试倒计时", accent: urgency, icon: "graduationcap.fill")
          Spacer(minLength: 2)
          if exams.count > 1 {
            Text("共\(exams.count)场")
              .font(.system(size: 10, weight: .medium).monospacedDigit())
              .foregroundStyle(.secondary)
          }
        }

        Spacer(minLength: 0)

        countdownHeroNumber(daysLeft: first.daysLeft, urgency: urgency)

        Text(first.exam.name)
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(.primary)
          .lineLimit(1)

        VStack(alignment: .leading, spacing: 2) {
          if !first.compactDateAndTime.isEmpty {
            Label(first.compactDateAndTime, systemImage: "clock")
              .font(.system(size: 10).monospacedDigit())
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
          if !first.compactLocationAndSeat.isEmpty {
            Label(first.compactLocationAndSeat, systemImage: "mappin.and.ellipse")
              .font(.system(size: 10))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    )
  }

  @ViewBuilder
  private func countdownHeroNumber(daysLeft: Int, urgency: Color) -> some View {
    let tint = renderingMode == .fullColor ? urgency : Color.primary
    if daysLeft <= 1 {
      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(daysLeft == 0 ? "今天" : "明天")
          .font(.system(size: 26, weight: .bold, design: .rounded))
          .foregroundStyle(tint)
        Text("开考")
          .font(.system(size: 11.5, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .widgetAccentable()
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 2.5) {
        Text("\(daysLeft)")
          .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
          .foregroundStyle(tint)
        Text("天")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(tint.opacity(0.85))
      }
      .widgetAccentable()
    }
  }
}

// MARK: - Medium Exam Hero + Upcoming List

private struct ExamCountdownMediumView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    let exams = entry.upcomingExams
    guard let first = exams.first else {
      return AnyView(
        WidgetEmptyStateView(
          icon: entry.isEmptySnapshot ? "calendar.badge.clock" : "checkmark.seal",
          title: entry.isEmptySnapshot ? "尚未同步考试安排" : "近期暂无考试安排",
          subtitle: entry.isEmptySnapshot
            ? "打开 CourseLens 登录后即可同步考场与座位信息"
            : "当前学期暂无即将到来的考试"
        )
      )
    }

    let trailingExams = Array(exams.dropFirst().prefix(3))

    return AnyView(
      HStack(spacing: 10) {
        heroPane(summary: first, totalCount: exams.count)
          .frame(maxWidth: .infinity, maxHeight: .infinity)

        if trailingExams.isEmpty {
          singleExamDetailPane(summary: first)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          upcomingListPane(exams: trailingExams, totalCount: exams.count)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    )
  }

  private func heroPane(summary: ExamCountdownSummary, totalCount: Int) -> some View {
    let urgency = CourseLensWidgetPalette.examUrgencyColor(
      daysLeft: summary.daysLeft,
      colorScheme: colorScheme
    )
    let tint = renderingMode == .fullColor ? urgency : Color.primary

    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        Image(systemName: "graduationcap.fill")
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(tint)
          .widgetAccentable()
        Text("最近考试")
          .font(.system(size: 10.5, weight: .semibold))
          .foregroundStyle(tint)
          .widgetAccentable()
        Spacer(minLength: 0)
      }

      Spacer(minLength: 0)

      if summary.daysLeft <= 1 {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
          Text(summary.daysLeft == 0 ? "今天" : "明天")
            .font(.system(size: 25, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
          Text("开考")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
        }
        .widgetAccentable()
      } else {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
          Text("\(summary.daysLeft)")
            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(tint)
          Text("天后")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint.opacity(0.85))
        }
        .widgetAccentable()
      }

      Text(summary.exam.name)
        .font(.system(size: 13.5, weight: .bold))
        .foregroundStyle(.primary)
        .lineLimit(1)

      if !summary.compactDateAndTime.isEmpty {
        Text(summary.compactDateAndTime)
          .font(.system(size: 10).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }

      if !summary.compactLocationAndSeat.isEmpty {
        Text(summary.compactLocationAndSeat)
          .font(.system(size: 10))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .padding(10)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(
          renderingMode == .fullColor
            ? urgency.opacity(colorScheme == .dark ? 0.16 : 0.10)
            : Color.primary.opacity(0.08)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(
              renderingMode == .fullColor ? urgency.opacity(0.28) : Color.primary.opacity(0.16),
              lineWidth: 0.65
            )
        )
    )
  }

  private func upcomingListPane(exams: [ExamCountdownSummary], totalCount: Int) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("后续待考")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.secondary)
        Spacer(minLength: 2)
        Text("共 \(totalCount) 场")
          .font(.system(size: 10.5, weight: .medium).monospacedDigit())
          .foregroundStyle(.tertiary)
      }

      VStack(spacing: 5) {
        ForEach(exams) { item in
          let urgency = CourseLensWidgetPalette.examUrgencyColor(
            daysLeft: item.daysLeft,
            colorScheme: colorScheme
          )

          HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
              Text(item.exam.name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

              Text(
                item.compactLocationAndSeat.isEmpty
                  ? item.compactDateAndTime
                  : "\(GlanceFormatting.shortMonthDay(from: item.exam.date)) · \(item.compactLocationAndSeat)"
              )
              .font(.system(size: 9.5).monospacedDigit())
              .foregroundStyle(.secondary)
              .lineLimit(1)
            }

            Spacer(minLength: 2)

            Text(item.shortBadgeText)
              .font(.system(size: 10, weight: .bold).monospacedDigit())
              .foregroundStyle(renderingMode == .fullColor ? urgency : .primary)
              .padding(.horizontal, 5.5)
              .padding(.vertical, 2)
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
          .padding(.horizontal, 7)
          .padding(.vertical, 4)
          .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04))
          )
        }
      }

      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func singleExamDetailPane(summary: ExamCountdownSummary) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("考场详情")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)

      detailItem(
        icon: "calendar",
        label: "日期",
        value: summary.exam.date.isEmpty ? "待定" : summary.exam.date
      )
      detailItem(
        icon: "clock",
        label: "时间",
        value: summary.exam.timeText.isEmpty ? "待教务公布" : summary.compactDateAndTime
      )
      detailItem(
        icon: "mappin.and.ellipse",
        label: "考场",
        value: summary.exam.location.isEmpty ? "待公布" : summary.exam.location
      )
      if !summary.exam.seat.isEmpty {
        detailItem(icon: "number", label: "座位", value: "第 \(summary.exam.seat) 号")
      }

      Spacer(minLength: 0)
    }
    .padding(.vertical, 2)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func detailItem(icon: String, label: String, value: String) -> some View {
    HStack(spacing: 5) {
      Image(systemName: icon)
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
        .frame(width: 13)
      Text(label)
        .font(.system(size: 10.5))
        .foregroundStyle(.secondary)
      Text(value)
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(.primary)
        .lineLimit(1)
    }
  }
}
