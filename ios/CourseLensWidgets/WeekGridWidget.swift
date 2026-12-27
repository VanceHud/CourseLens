import SwiftUI
import WidgetKit

struct WeekGridWidget: Widget {
  static let kind = "WeekGridWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: GlanceTimelineProvider()) { entry in
      WeekGridWidgetView(entry: entry)
        .courseLensWidgetSurface(isAccessory: false)
        .widgetURL(CourseLensDeepLinks.schedule)
    }
    .configurationDisplayName("本周课表网格")
    .description("在主屏幕直接预览本周迷你课表网格与今日高亮列。")
    .supportedFamilies([.systemLarge])
  }
}

private struct WeekGridWidgetView: View {
  let entry: GlanceTimelineEntry

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  private let railWidth: CGFloat = 15

  var body: some View {
    let grid = entry.resolvedWeekGrid

    VStack(alignment: .leading, spacing: 6) {
      headerView(grid: grid)

      if entry.isEmptySnapshot {
        WidgetEmptyStateView(
          icon: "calendar.badge.clock",
          title: "尚未同步课表",
          subtitle: "打开 CourseLens 登录后即可查看本周完整课表网格"
        )
      } else if grid.teachingWeek <= 0 && grid.slots.isEmpty {
        WidgetEmptyStateView(
          icon: "sparkles",
          title: "当前非教学周",
          subtitle: "本周暂无课程安排"
        )
      } else {
        weekdayHeaderRow(grid: grid)
        timetableCanvas(grid: grid)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func headerView(grid: ResolvedWeekGrid) -> some View {
    HStack(alignment: .center, spacing: 6) {
      if grid.teachingWeek > 0 {
        WidgetStatusPill(
          text: "第\(grid.teachingWeek)周",
          accent: CourseLensWidgetPalette.brandAccent
        )
      } else {
        WidgetStatusPill(
          text: "本周课表",
          accent: CourseLensWidgetPalette.brandAccent
        )
      }

      Text(entry.headerDateText)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(.primary)
        .lineLimit(1)

      Spacer(minLength: 4)

      if let grab = entry.snapshot?.grabStatus, grab.running {
        WidgetStatusPill(
          text: grab.activeCount > 0 ? "抢课(\(grab.activeCount))" : "抢课中",
          accent: CourseLensWidgetPalette.grabAmber,
          icon: "bolt.fill"
        )
      } else {
        Text("本周 \(grid.slots.count) 节")
          .font(.system(size: 10.5, weight: .medium).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
  }

  private func weekdayHeaderRow(grid: ResolvedWeekGrid) -> some View {
    let dayCount = grid.showWeekend ? 7 : 5
    return HStack(spacing: 3) {
      Color.clear.frame(width: railWidth, height: 1)

      ForEach(1...dayCount, id: \.self) { isoDay in
        let isToday = grid.todayIsoWeekday == isoDay
        let dayNum = isoDay <= grid.columnDayNumbers.count
          ? "\(grid.columnDayNumbers[isoDay - 1])"
          : ""

        HStack(spacing: 2) {
          Text(GlanceDateHelper.shortWeekdayChar(iso: isoDay))
            .font(.system(size: 10, weight: isToday ? .bold : .semibold))
          if !dayNum.isEmpty && !grid.showWeekend {
            Text(dayNum)
              .font(.system(size: 9, weight: isToday ? .bold : .regular).monospacedDigit())
              .opacity(isToday ? 0.95 : 0.72)
          }
        }
        .foregroundStyle(
          isToday
            ? (renderingMode == .fullColor ? Color.white : Color.primary)
            : Color.secondary
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2.5)
        .background(
          Capsule()
            .fill(
              isToday
                ? (renderingMode == .fullColor
                    ? CourseLensWidgetPalette.brandAccent
                    : Color.primary.opacity(0.20))
                : Color.clear
            )
        )
        .widgetAccentable(isToday)
      }
    }
  }

  private func timetableCanvas(grid: ResolvedWeekGrid) -> some View {
    let dayCount = grid.showWeekend ? 7 : 5
    let periodCount = max(8, grid.maxPeriod)
    let positionedSlots = Self.layoutSlots(grid.slots, dayCount: dayCount, periodCount: periodCount)

    return GeometryReader { geo in
      let gridWidth = max(1, geo.size.width - railWidth - 3)
      let gridHeight = max(1, geo.size.height)
      let colGap: CGFloat = grid.showWeekend ? 2.0 : 3.0
      let colWidth = max(1, (gridWidth - colGap * CGFloat(dayCount - 1)) / CGFloat(dayCount))
      let rowHeight = gridHeight / CGFloat(periodCount)

      ZStack(alignment: .topLeading) {
        // Today column highlight wash
        if let todayCol = grid.todayIsoWeekday, todayCol >= 1, todayCol <= dayCount {
          let x = railWidth + 3 + CGFloat(todayCol - 1) * (colWidth + colGap)
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
              renderingMode == .fullColor
                ? CourseLensWidgetPalette.brandAccent.opacity(colorScheme == .dark ? 0.12 : 0.065)
                : Color.primary.opacity(0.06)
            )
            .frame(width: colWidth, height: gridHeight)
            .offset(x: x, y: 0)
        }

        // Period labels + subtle horizontal guide lines
        ForEach(1...periodCount, id: \.self) { period in
          let y = CGFloat(period - 1) * rowHeight
          let isSectionBreak = period == 5 || period == 9

          Text("\(period)")
            .font(.system(size: 8.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.tertiary)
            .frame(width: railWidth, height: rowHeight, alignment: .center)
            .offset(x: 0, y: y)

          if period > 1 {
            Rectangle()
              .fill(
                Color.primary.opacity(
                  isSectionBreak
                    ? (colorScheme == .dark ? 0.16 : 0.11)
                    : (colorScheme == .dark ? 0.06 : 0.045)
                )
              )
              .frame(width: gridWidth, height: isSectionBreak ? 0.8 : 0.5)
              .offset(x: railWidth + 3, y: y)
          }
        }

        // Course blocks
        ForEach(positionedSlots) { placed in
          let colIndex = placed.slot.day - 1
          let baseX = railWidth + 3 + CGFloat(colIndex) * (colWidth + colGap)
          let laneCount = CGFloat(max(1, placed.laneCount))
          let laneWidth = colWidth / laneCount
          let x = baseX + CGFloat(placed.laneIndex) * laneWidth

          let startRow = max(0, placed.slot.startPeriod - 1)
          let endRow = min(periodCount, placed.slot.endPeriod)
          let span = max(1, endRow - startRow)
          let y = CGFloat(startRow) * rowHeight + 1
          let blockHeight = max(12, CGFloat(span) * rowHeight - 2)
          let blockWidth = max(10, laneWidth - (placed.laneCount > 1 ? 1 : 0))

          WeekGridSlotTile(
            slot: placed.slot,
            spanPeriods: span,
            isCompactColumn: grid.showWeekend || placed.laneCount > 1
          )
          .frame(width: blockWidth, height: blockHeight)
          .offset(x: x, y: y)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private struct PlacedSlot: Identifiable {
    let slot: GlanceWeekSlot
    let laneIndex: Int
    let laneCount: Int
    var id: String { slot.id }
  }

  private static func layoutSlots(
    _ slots: [GlanceWeekSlot],
    dayCount: Int,
    periodCount: Int
  ) -> [PlacedSlot] {
    var result: [PlacedSlot] = []
    for day in 1...dayCount {
      let daySlots = slots
        .filter { $0.day == day && $0.startPeriod <= periodCount }
        .sorted { lhs, rhs in
          if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
          return lhs.endPeriod > rhs.endPeriod
        }

      // Partition into overlapping clusters so non-overlapping slots keep full column width.
      var cluster: [GlanceWeekSlot] = []
      var clusterEnd = 0

      func flushCluster() {
        guard !cluster.isEmpty else { return }
        var laneEnds: [Int] = []
        var assignments: [(GlanceWeekSlot, Int)] = []
        for slot in cluster {
          if let freeLane = laneEnds.firstIndex(where: { $0 < slot.startPeriod }) {
            laneEnds[freeLane] = slot.endPeriod
            assignments.append((slot, freeLane))
          } else {
            laneEnds.append(slot.endPeriod)
            assignments.append((slot, laneEnds.count - 1))
          }
        }
        let totalLanes = max(1, laneEnds.count)
        for (slot, lane) in assignments {
          result.append(PlacedSlot(slot: slot, laneIndex: lane, laneCount: totalLanes))
        }
        cluster.removeAll(keepingCapacity: true)
      }

      for slot in daySlots {
        if cluster.isEmpty {
          cluster = [slot]
          clusterEnd = slot.endPeriod
        } else if slot.startPeriod <= clusterEnd {
          cluster.append(slot)
          clusterEnd = max(clusterEnd, slot.endPeriod)
        } else {
          flushCluster()
          cluster = [slot]
          clusterEnd = slot.endPeriod
        }
      }
      flushCluster()
    }
    return result
  }
}

private struct WeekGridSlotTile: View {
  let slot: GlanceWeekSlot
  let spanPeriods: Int
  let isCompactColumn: Bool

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    let accent = CourseLensWidgetPalette.courseAccent(
      for: slot.colorIndex,
      colorScheme: colorScheme
    )

    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        .fill(
          renderingMode == .fullColor
            ? accent.opacity(colorScheme == .dark ? 0.26 : 0.15)
            : Color.primary.opacity(0.12)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 4.5, style: .continuous)
            .strokeBorder(
              renderingMode == .fullColor
                ? accent.opacity(colorScheme == .dark ? 0.42 : 0.30)
                : Color.primary.opacity(0.20),
              lineWidth: 0.5
            )
        )

      HStack(alignment: .top, spacing: 2.5) {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
          .fill(renderingMode == .fullColor ? accent : .primary)
          .frame(width: 2)
          .padding(.vertical, 2)
          .widgetAccentable()

        VStack(alignment: .leading, spacing: 1) {
          Text(slot.name)
            .font(.system(size: isCompactColumn ? 8.0 : 9.0, weight: .semibold))
            .foregroundStyle(.primary)
            .lineLimit(spanPeriods >= 3 ? 3 : (spanPeriods == 2 ? 2 : 1))
            .minimumScaleFactor(0.8)

          if spanPeriods >= 2 && !isCompactColumn && !slot.location.isEmpty {
            Text(slot.location)
              .font(.system(size: 7.5))
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        .padding(.trailing, 2)
        .padding(.vertical, 2)
      }
      .padding(.leading, 2)
    }
    .clipped()
  }
}
