import Foundation

#if canImport(ActivityKit)
  import ActivityKit
#endif

// MARK: - Pure-Foundation App Group Store (Shared by Runner & CourseLensWidgets, No WidgetKit)

enum LiveActivityAppGroupStore {
  static let snapshotKey = GlanceSharedStore.snapshotKey
  static let infoPlistKey = GlanceSharedStore.infoPlistKey

  static func resolvedAppGroupId() -> String? {
    GlanceSharedStore.primaryAppGroupId()
  }

  static func sharedDefaults() -> UserDefaults? {
    GlanceSharedStore.primarySharedDefaults()
  }

  static func saveSnapshotJson(_ raw: String) {
    GlanceSharedStore.saveSnapshotJson(raw)
  }

  static func loadSnapshotJson() -> String? {
    GlanceSharedStore.loadSnapshotJson()
  }

  static func decodeSnapshot(from raw: String) -> LiveActivityGlanceSnapshot? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
      return nil
    }
    return try? JSONDecoder().decode(LiveActivityGlanceSnapshot.self, from: data)
  }

  static func loadSnapshot() -> LiveActivityGlanceSnapshot? {
    guard let raw = loadSnapshotJson() else { return nil }
    return decodeSnapshot(from: raw)
  }
}

// MARK: - Pure-Swift GlanceSnapshot v1 Schema (Shared Without WidgetKit Dependency)

struct LiveActivityGlanceSnapshot: Decodable, Equatable, Sendable {
  let schemaVersion: Int
  let generatedAtEpochSec: Int64
  let timezone: String
  let mode: String
  let schoolLabel: String
  let termId: String
  let semesterStart: String
  let totalWeeks: Int
  let days: [LiveActivityGlanceDay]
  let upcomingExams: [LiveActivityGlanceExam]

  enum CodingKeys: String, CodingKey {
    case schemaVersion
    case generatedAtEpochSec
    case timezone
    case mode
    case schoolLabel
    case termId
    case semesterStart
    case totalWeeks
    case days
    case upcomingExams
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    self.generatedAtEpochSec = try c.decodeIfPresent(Int64.self, forKey: .generatedAtEpochSec) ?? 0
    self.timezone = try c.decodeIfPresent(String.self, forKey: .timezone) ?? "Asia/Shanghai"
    self.mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "empty"
    self.schoolLabel = try c.decodeIfPresent(String.self, forKey: .schoolLabel) ?? ""
    self.termId = try c.decodeIfPresent(String.self, forKey: .termId) ?? ""
    self.semesterStart = try c.decodeIfPresent(String.self, forKey: .semesterStart) ?? ""
    self.totalWeeks = try c.decodeIfPresent(Int.self, forKey: .totalWeeks) ?? 20
    self.days = try c.decodeIfPresent([LiveActivityGlanceDay].self, forKey: .days) ?? []
    self.upcomingExams =
      try c.decodeIfPresent([LiveActivityGlanceExam].self, forKey: .upcomingExams) ?? []
  }

  var isEmptyMode: Bool {
    mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "empty"
  }

  var isDemoMode: Bool {
    mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "demo"
  }

  var resolvedCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone =
      TimeZone(identifier: timezone)
      ?? TimeZone(identifier: "Asia/Shanghai")
      ?? .current
    return cal
  }
}

struct LiveActivityGlanceDay: Decodable, Equatable, Sendable {
  let date: String
  let weekday: Int
  let teachingWeek: Int?
  let inTerm: Bool
  let classes: [LiveActivityGlanceClass]

  enum CodingKeys: String, CodingKey {
    case date
    case weekday
    case teachingWeek
    case inTerm
    case classes
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
    self.weekday = max(1, min(7, try c.decodeIfPresent(Int.self, forKey: .weekday) ?? 1))
    self.teachingWeek = try c.decodeIfPresent(Int.self, forKey: .teachingWeek)
    self.inTerm = try c.decodeIfPresent(Bool.self, forKey: .inTerm) ?? true
    self.classes = try c.decodeIfPresent([LiveActivityGlanceClass].self, forKey: .classes) ?? []
  }
}

struct LiveActivityGlanceClass: Decodable, Equatable, Sendable {
  let id: String
  let name: String
  let location: String
  let teacher: String
  let startPeriod: Int
  let endPeriod: Int
  let startEpochSec: Int64
  let endEpochSec: Int64
  let startClock: String
  let endClock: String
  let colorIndex: Int
  let isCustom: Bool

  enum CodingKeys: String, CodingKey {
    case id
    case name
    case location
    case teacher
    case startPeriod
    case endPeriod
    case startEpochSec
    case endEpochSec
    case startClock
    case endClock
    case colorIndex
    case isCustom
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    self.location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
    self.teacher = try c.decodeIfPresent(String.self, forKey: .teacher) ?? ""
    self.startPeriod = try c.decodeIfPresent(Int.self, forKey: .startPeriod) ?? 1
    self.endPeriod = try c.decodeIfPresent(Int.self, forKey: .endPeriod) ?? self.startPeriod
    self.startEpochSec = try c.decodeIfPresent(Int64.self, forKey: .startEpochSec) ?? 0
    self.endEpochSec = try c.decodeIfPresent(Int64.self, forKey: .endEpochSec) ?? 0
    self.startClock = try c.decodeIfPresent(String.self, forKey: .startClock) ?? ""
    self.endClock = try c.decodeIfPresent(String.self, forKey: .endClock) ?? ""
    self.colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
    self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
  }

  var periodBadgeText: String {
    if startPeriod == endPeriod {
      return "第\(startPeriod)节"
    }
    return "\(startPeriod)-\(endPeriod)节"
  }

  var clockRangeText: String {
    if startClock.isEmpty && endClock.isEmpty { return periodBadgeText }
    if endClock.isEmpty { return startClock }
    return "\(startClock)–\(endClock)"
  }
}

struct LiveActivityGlanceExam: Decodable, Equatable, Sendable {
  let id: String
  let name: String
  let examName: String
  let date: String
  let startEpochSec: Int64?
  let endEpochSec: Int64?
  let timeText: String
  let location: String
  let seat: String

  enum CodingKeys: String, CodingKey {
    case id
    case name
    case examName
    case date
    case startEpochSec
    case endEpochSec
    case timeText
    case location
    case seat
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    self.examName = try c.decodeIfPresent(String.self, forKey: .examName) ?? ""
    self.date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
    self.startEpochSec = try c.decodeIfPresent(Int64.self, forKey: .startEpochSec)
    self.endEpochSec = try c.decodeIfPresent(Int64.self, forKey: .endEpochSec)
    self.timeText = try c.decodeIfPresent(String.self, forKey: .timeText) ?? ""
    self.location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
    self.seat = try c.decodeIfPresent(String.self, forKey: .seat) ?? ""
  }
}

// MARK: - Date & Spoken Summary Helpers (iOS 15+ Safe)

enum LiveActivityDateHelper {
  static func formatDateKey(_ date: Date, calendar: Calendar) -> String {
    let comps = calendar.dateComponents([.year, .month, .day], from: date)
    return String(
      format: "%04d-%02d-%02d",
      comps.year ?? 1970,
      comps.month ?? 1,
      comps.day ?? 1
    )
  }

  static func parseDateKey(_ key: String, calendar: Calendar) -> Date? {
    let parts = key.split(separator: "-")
    guard
      parts.count == 3,
      let y = Int(parts[0]),
      let m = Int(parts[1]),
      let d = Int(parts[2])
    else {
      return nil
    }
    var comps = DateComponents()
    comps.calendar = calendar
    comps.timeZone = calendar.timeZone
    comps.year = y
    comps.month = m
    comps.day = d
    return calendar.date(from: comps)
  }

  static func chineseWeekday(iso weekday: Int) -> String {
    switch weekday {
    case 1: return "周一"
    case 2: return "周二"
    case 3: return "周三"
    case 4: return "周四"
    case 5: return "周五"
    case 6: return "周六"
    case 7: return "周日"
    default: return ""
    }
  }

  static func shortMonthDayWeekday(dateKey: String, fallbackIsoWeekday: Int) -> String {
    let parts = dateKey.split(separator: "-")
    let weekdayText = chineseWeekday(iso: fallbackIsoWeekday)
    guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else {
      return weekdayText
    }
    return "\(m)月\(d)日 \(weekdayText)"
  }

  static func sortedClasses(_ classes: [LiveActivityGlanceClass]) -> [LiveActivityGlanceClass] {
    classes.sorted { lhs, rhs in
      if lhs.startEpochSec != rhs.startEpochSec {
        return lhs.startEpochSec < rhs.startEpochSec
      }
      if lhs.startPeriod != rhs.startPeriod {
        return lhs.startPeriod < rhs.startPeriod
      }
      return lhs.name < rhs.name
    }
  }

  static func durationDescription(minutes: Int) -> String {
    let clamped = max(1, minutes)
    if clamped < 60 {
      return "\(clamped) 分钟"
    }
    let hours = clamped / 60
    let rem = clamped % 60
    if rem == 0 {
      return "\(hours) 小时"
    }
    return "\(hours) 小时 \(rem) 分钟"
  }
}

enum LiveActivitySpokenSummaryBuilder {
  static func buildNextCourseSummary(
    snapshot: LiveActivityGlanceSnapshot?,
    now: Date = Date()
  ) -> String {
    guard let snapshot, !snapshot.isEmptyMode else {
      return "尚未同步课表，请先打开 CourseLens 登录后再试。"
    }

    let cal = snapshot.resolvedCalendar
    let nowSec = Int64(now.timeIntervalSince1970)
    let todayKey = LiveActivityDateHelper.formatDateKey(now, calendar: cal)
    let tomorrowDate = cal.date(byAdding: .day, value: 1, to: now) ?? now
    let tomorrowKey = LiveActivityDateHelper.formatDateKey(tomorrowDate, calendar: cal)

    let todayDay = snapshot.days.first { $0.date == todayKey }
    let todayClasses = LiveActivityDateHelper.sortedClasses(todayDay?.classes ?? [])

    let ongoing =
      todayClasses.first(where: { $0.startEpochSec <= nowSec && nowSec < $0.endEpochSec })
      ?? snapshot.days
        .flatMap(\.classes)
        .first(where: { $0.startEpochSec <= nowSec && nowSec < $0.endEpochSec })

    if let active = ongoing {
      let remainingMin = max(1, Int(ceil(Double(max(1, active.endEpochSec - nowSec)) / 60.0)))
      let locPart = active.location.isEmpty ? "" : "，地点 \(active.location)"
      let nextPart: String = {
        guard let next = todayClasses.first(where: { $0.startEpochSec > nowSec }) else {
          return "今天后面没有其他课程了。"
        }
        let nextLoc = next.location.isEmpty ? "" : "（\(next.location)）"
        return "下一节是 \(next.startClock) 的「\(next.name)」\(nextLoc)。"
      }()
      return
        "正在上「\(active.name)」\(locPart)，距离下课还有 \(LiveActivityDateHelper.durationDescription(minutes: remainingMin))（\(active.clockRangeText)）。\(nextPart)"
    }

    if let nextToday = todayClasses.first(where: { $0.startEpochSec > nowSec }) {
      let startsInMin = max(1, Int(ceil(Double(max(1, nextToday.startEpochSec - nowSec)) / 60.0)))
      let locPart = nextToday.location.isEmpty ? "" : "，地点 \(nextToday.location)"
      return
        "今天下一节课是「\(nextToday.name)」，\(LiveActivityDateHelper.durationDescription(minutes: startsInMin))后上课（\(nextToday.clockRangeText)）\(locPart)。"
    }

    let tomorrowDay = snapshot.days.first { $0.date == tomorrowKey }
    let tomorrowClasses = LiveActivityDateHelper.sortedClasses(tomorrowDay?.classes ?? [])
    if let firstTomorrow = tomorrowClasses.first {
      let weekdayText = LiveActivityDateHelper.chineseWeekday(iso: tomorrowDay?.weekday ?? 1)
      let locPart = firstTomorrow.location.isEmpty ? "" : "，地点 \(firstTomorrow.location)"
      return
        "今日课程已结束。明天（\(weekdayText)）共 \(tomorrowClasses.count) 节课，第一节是 \(firstTomorrow.startClock) 的「\(firstTomorrow.name)」\(locPart)。"
    }

    // Nearest upcoming exam fallback
    let startOfToday = cal.startOfDay(for: now)
    let upcomingExams = snapshot.upcomingExams.compactMap { exam -> (LiveActivityGlanceExam, Int)? in
      if let end = exam.endEpochSec, end <= nowSec { return nil }
      if exam.endEpochSec == nil, let start = exam.startEpochSec, start <= nowSec { return nil }
      if !exam.date.isEmpty && exam.date < todayKey { return nil }
      let daysLeft: Int
      if let examDate = LiveActivityDateHelper.parseDateKey(exam.date, calendar: cal) {
        let startOfExam = cal.startOfDay(for: examDate)
        daysLeft = max(0, cal.dateComponents([.day], from: startOfToday, to: startOfExam).day ?? 0)
      } else {
        daysLeft = 0
      }
      return (exam, daysLeft)
    }.sorted { lhs, rhs in
      if lhs.0.date != rhs.0.date { return lhs.0.date < rhs.0.date }
      return (lhs.0.startEpochSec ?? Int64.max) < (rhs.0.startEpochSec ?? Int64.max)
    }

    if let (exam, daysLeft) = upcomingExams.first {
      let dayText = daysLeft == 0 ? "今天" : (daysLeft == 1 ? "明天" : "\(daysLeft) 天后")
      let locText = exam.location.isEmpty ? "" : "，考场 \(exam.location)"
      let seatText = exam.seat.isEmpty ? "" : "，座位 \(exam.seat)"
      let timePart = exam.timeText.isEmpty ? exam.date : exam.timeText
      return "今日与明日暂无课程。最近一场考试是「\(exam.name)」，\(dayText)（\(timePart)）\(locText)\(seatText)。"
    }

    if let nextScheduled = snapshot.days.first(where: { $0.date > tomorrowKey && !$0.classes.isEmpty }),
       let firstClass = LiveActivityDateHelper.sortedClasses(nextScheduled.classes).first
    {
      let label = LiveActivityDateHelper.shortMonthDayWeekday(
        dateKey: nextScheduled.date,
        fallbackIsoWeekday: nextScheduled.weekday
      )
      let locPart = firstClass.location.isEmpty ? "" : "，地点 \(firstClass.location)"
      return "今日与明日均无课。最近一节课在 \(label) \(firstClass.startClock)「\(firstClass.name)」\(locPart)。"
    }

    return todayClasses.isEmpty ? "今日无课，近期暂无排课安排。" : "今日课程已全部结束，近期暂无后续排课。"
  }
}

// MARK: - ActivityKit Attributes & Shared Lifecycle Controller (iOS 16.2+)

#if canImport(ActivityKit)

  @available(iOS 16.2, *)
  struct CourseScheduleAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
      let phase: String
      let courseId: String
      let courseName: String
      let location: String
      let teacher: String
      let periodBadge: String
      let clockRange: String
      let startClock: String
      let endClock: String
      let startEpochSec: Int64
      let endEpochSec: Int64
      let timerStartEpochSec: Int64
      let timerEndEpochSec: Int64
      let colorIndex: Int
      let slotIndex: Int
      let totalTodayCount: Int
      let remainingTodayCount: Int
      let nextCourseName: String
      let nextCourseClock: String
      let nextCourseLocation: String
      let teachingWeekBadge: String
      let dateKey: String
      let isManualPreview: Bool
    }

    let schoolLabel: String
    let isDemo: Bool
  }

  @available(iOS 16.2, *)
  struct CourseGrabAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
      let running: Bool
      let modeLabel: String
      let targetCourseName: String
      let targetSectionName: String
      let attemptCount: Int
      let activeCount: Int
      let outcomeCode: String
      let outcomeLabel: String
      let updatedAtEpochSec: Double
      let nextAttemptEpochSec: Double?
      let summary: String
    }

    let schoolLabel: String
    let isDemo: Bool
  }

  @available(iOS 16.2, *)
  enum CourseLiveActivityResolution {
    case active(
      attributes: CourseScheduleAttributes,
      state: CourseScheduleAttributes.ContentState,
      staleDate: Date
    )
    case noClassesToday(phase: String, reason: String)
  }

  @available(iOS 16.2, *)
  enum CourseLiveActivityResolver {
    static func resolve(
      snapshot: LiveActivityGlanceSnapshot?,
      now: Date = Date(),
      preferredSlotIndex: Int? = nil,
      isManualPreview: Bool = false
    ) -> CourseLiveActivityResolution {
      guard let snapshot, !snapshot.isEmptyMode else {
        return .noClassesToday(phase: "empty", reason: "no_classes_today")
      }

      let cal = snapshot.resolvedCalendar
      let nowSec = Int64(now.timeIntervalSince1970)
      let todayKey = LiveActivityDateHelper.formatDateKey(now, calendar: cal)
      let todayDay = snapshot.days.first { $0.date == todayKey }
      let todayClasses = LiveActivityDateHelper.sortedClasses(todayDay?.classes ?? [])

      let remainingIndices = todayClasses.indices.filter { todayClasses[$0].endEpochSec > nowSec }
      guard let liveIndex = resolveLiveIndex(in: todayClasses, nowSec: nowSec) else {
        let phase = todayClasses.isEmpty ? "empty" : "finished"
        return .noClassesToday(phase: phase, reason: "no_classes_today")
      }

      let chosenIndex: Int
      let effectiveManualPreview: Bool
      if let preferred = preferredSlotIndex,
         todayClasses.indices.contains(preferred),
         todayClasses[preferred].endEpochSec > nowSec
      {
        chosenIndex = preferred
        effectiveManualPreview = isManualPreview && (preferred != liveIndex)
      } else {
        chosenIndex = liveIndex
        effectiveManualPreview = false
      }

      let course = todayClasses[chosenIndex]
      let isOngoing = course.startEpochSec <= nowSec && nowSec < course.endEpochSec
      let phase = isOngoing ? "ongoing" : "upcoming"

      let safeStartEpoch = min(course.startEpochSec, course.endEpochSec)
      let safeEndEpoch = max(course.startEpochSec, course.endEpochSec)

      let timerStartEpoch: Int64
      let timerEndEpoch: Int64
      if isOngoing {
        timerStartEpoch = safeStartEpoch
        timerEndEpoch = max(safeStartEpoch, safeEndEpoch)
      } else {
        timerStartEpoch = min(nowSec, safeStartEpoch)
        timerEndEpoch = max(nowSec, safeStartEpoch)
      }

      let nextCourse: LiveActivityGlanceClass? =
        (chosenIndex + 1 < todayClasses.count) ? todayClasses[chosenIndex + 1] : nil

      let weekBadge: String = {
        if let week = todayDay?.teachingWeek, week > 0 {
          return "第\(week)周"
        }
        if let today = todayDay, !today.inTerm {
          return "假期"
        }
        return ""
      }()

      let cleanSchool = snapshot.schoolLabel.trimmingCharacters(in: .whitespacesAndNewlines)
      let attributes = CourseScheduleAttributes(
        schoolLabel: cleanSchool.isEmpty ? "CourseLens" : cleanSchool,
        isDemo: snapshot.isDemoMode
      )

      let state = CourseScheduleAttributes.ContentState(
        phase: phase,
        courseId: course.id,
        courseName: course.name,
        location: course.location,
        teacher: course.teacher,
        periodBadge: course.periodBadgeText,
        clockRange: course.clockRangeText,
        startClock: course.startClock,
        endClock: course.endClock,
        startEpochSec: safeStartEpoch,
        endEpochSec: safeEndEpoch,
        timerStartEpochSec: timerStartEpoch,
        timerEndEpochSec: timerEndEpoch,
        colorIndex: course.colorIndex,
        slotIndex: chosenIndex,
        totalTodayCount: todayClasses.count,
        remainingTodayCount: max(1, remainingIndices.count),
        nextCourseName: nextCourse?.name ?? "",
        nextCourseClock: nextCourse?.startClock ?? "",
        nextCourseLocation: nextCourse?.location ?? "",
        teachingWeekBadge: weekBadge,
        dateKey: todayKey,
        isManualPreview: effectiveManualPreview
      )

      let staleEpoch = max(nowSec + 60, safeEndEpoch)
      let staleDate = Date(timeIntervalSince1970: TimeInterval(staleEpoch))
      return .active(attributes: attributes, state: state, staleDate: staleDate)
    }

    static func resolveLiveIndex(
      in sortedTodayClasses: [LiveActivityGlanceClass],
      nowSec: Int64
    ) -> Int? {
      if let ongoingIdx = sortedTodayClasses.firstIndex(where: {
        $0.startEpochSec <= nowSec && nowSec < $0.endEpochSec
      }) {
        return ongoingIdx
      }
      return sortedTodayClasses.firstIndex(where: { $0.startEpochSec > nowSec })
    }
  }

  @available(iOS 16.2, *)
  struct CourseLiveActivityStartResult: Sendable {
    let active: Bool
    let phase: String
    let courseName: String
    let reason: String
    let dialogText: String
  }

  @available(iOS 16.2, *)
  enum CourseLiveActivityController {
    private static func isLiveActivity<Attributes: ActivityAttributes>(
      _ activity: Activity<Attributes>
    ) -> Bool {
      let state = activity.activityState
      return state == .active || state == .stale
    }

    static func isActivitiesEnabled() -> Bool {
      ActivityAuthorizationInfo().areActivitiesEnabled
    }

    static func isCourseActivityActive() -> Bool {
      Activity<CourseScheduleAttributes>.activities.contains(where: isLiveActivity)
    }

    static func isGrabActivityActive() -> Bool {
      Activity<CourseGrabAttributes>.activities.contains(where: isLiveActivity)
    }

    static func startOrUpdateCourse(
      snapshotJson: String?,
      now: Date = Date()
    ) async -> CourseLiveActivityStartResult {
      let snapshot: LiveActivityGlanceSnapshot?
      if let raw = snapshotJson,
         !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
         let decoded = LiveActivityAppGroupStore.decodeSnapshot(from: raw)
      {
        LiveActivityAppGroupStore.saveSnapshotJson(raw)
        snapshot = decoded
      } else {
        snapshot = LiveActivityAppGroupStore.loadSnapshot()
      }

      switch CourseLiveActivityResolver.resolve(snapshot: snapshot, now: now) {
      case let .noClassesToday(phase, reason):
        await endCourseActivities()
        let dialog =
          phase == "empty"
          ? "尚未同步课表或今日无课，未开启课表灵动岛。"
          : "今日已无剩余课程，已自动关闭课表灵动岛。"
        return CourseLiveActivityStartResult(
          active: false,
          phase: phase,
          courseName: "",
          reason: reason,
          dialogText: dialog
        )

      case let .active(attributes, state, staleDate):
        guard isActivitiesEnabled() else {
          return CourseLiveActivityStartResult(
            active: false,
            phase: state.phase,
            courseName: state.courseName,
            reason: "activities_disabled",
            dialogText: "系统未开启 CourseLens 实时活动权限，请在「设置 → CourseLens → 实时活动」中允许。"
          )
        }

        let content = ActivityContent(state: state, staleDate: staleDate)
        let existing = Activity<CourseScheduleAttributes>.activities
        let liveExisting = existing.filter(isLiveActivity)
        let endedOrInactive = existing.filter { !isLiveActivity($0) }
        let matching = liveExisting.filter {
          $0.attributes.schoolLabel == attributes.schoolLabel
            && $0.attributes.isDemo == attributes.isDemo
        }
        let mismatched = liveExisting.filter {
          $0.attributes.schoolLabel != attributes.schoolLabel
            || $0.attributes.isDemo != attributes.isDemo
        }

        for stale in endedOrInactive {
          await stale.end(nil, dismissalPolicy: .immediate)
        }
        for stale in mismatched {
          await stale.end(nil, dismissalPolicy: .immediate)
        }

        if let primary = matching.first {
          await primary.update(content)
          for duplicate in matching.dropFirst() {
            await duplicate.end(nil, dismissalPolicy: .immediate)
          }
        } else {
          do {
            _ = try Activity<CourseScheduleAttributes>.request(
              attributes: attributes,
              content: content,
              pushType: nil
            )
          } catch {
            return CourseLiveActivityStartResult(
              active: false,
              phase: state.phase,
              courseName: state.courseName,
              reason: "request_failed",
              dialogText: "启动课表灵动岛失败：\(error.localizedDescription)"
            )
          }
        }

        let statusVerb = state.phase == "ongoing" ? "正在上课" : "即将上课"
        let locSuffix = state.location.isEmpty ? "" : " · \(state.location)"
        return CourseLiveActivityStartResult(
          active: true,
          phase: state.phase,
          courseName: state.courseName,
          reason: "ok",
          dialogText: "已开启课表灵动岛：\(statusVerb)「\(state.courseName)」\(locSuffix)（\(state.clockRange)）。"
        )
      }
    }

    /// Advances the active course Live Activity to the next remaining class slot today,
    /// or wraps back to the live current/upcoming slot when already at today's last class.
    static func advanceCourseActivity(now: Date = Date()) async {
      guard let snapshot = LiveActivityAppGroupStore.loadSnapshot(), !snapshot.isEmptyMode else {
        await endCourseActivities()
        return
      }

      let existing = Activity<CourseScheduleAttributes>.activities
      let liveExisting = existing.filter(isLiveActivity)
      let endedOrInactive = existing.filter { !isLiveActivity($0) }
      for stale in endedOrInactive {
        await stale.end(nil, dismissalPolicy: .immediate)
      }
      guard let primary = liveExisting.first else {
        _ = await startOrUpdateCourse(snapshotJson: nil, now: now)
        return
      }

      let cal = snapshot.resolvedCalendar
      let nowSec = Int64(now.timeIntervalSince1970)
      let todayKey = LiveActivityDateHelper.formatDateKey(now, calendar: cal)
      let todayClasses = LiveActivityDateHelper.sortedClasses(
        snapshot.days.first(where: { $0.date == todayKey })?.classes ?? []
      )

      guard let liveIndex = CourseLiveActivityResolver.resolveLiveIndex(
        in: todayClasses,
        nowSec: nowSec
      ) else {
        await endCourseActivities()
        return
      }

      let currentState = primary.content.state
      let nextRemainingIndex: Int?
      if currentState.dateKey == todayKey {
        nextRemainingIndex = todayClasses.indices.first { idx in
          idx > currentState.slotIndex && todayClasses[idx].endEpochSec > nowSec
        }
      } else {
        nextRemainingIndex = nil
      }

      let targetIndex = nextRemainingIndex ?? liveIndex
      let isManualPreview = (targetIndex != liveIndex)

      switch CourseLiveActivityResolver.resolve(
        snapshot: snapshot,
        now: now,
        preferredSlotIndex: targetIndex,
        isManualPreview: isManualPreview
      ) {
      case let .active(_, newState, newStaleDate):
        await primary.update(ActivityContent(state: newState, staleDate: newStaleDate))
        for duplicate in liveExisting.dropFirst() {
          await duplicate.end(nil, dismissalPolicy: .immediate)
        }
      case .noClassesToday:
        await endCourseActivities()
      }
    }

    static func endCourseActivities() async {
      for activity in Activity<CourseScheduleAttributes>.activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }

    static func startOrUpdateGrab(
      attributes: CourseGrabAttributes,
      state: CourseGrabAttributes.ContentState
    ) async -> Bool {
      guard isActivitiesEnabled() else { return false }

      let nowSec = Date().timeIntervalSince1970
      let staleEpoch: Double
      if let next = state.nextAttemptEpochSec, next > nowSec {
        staleEpoch = max(nowSec + 60, next + 60)
      } else {
        staleEpoch = nowSec + 300
      }
      let content = ActivityContent(
        state: state,
        staleDate: Date(timeIntervalSince1970: staleEpoch)
      )

      let existing = Activity<CourseGrabAttributes>.activities
      let liveExisting = existing.filter(isLiveActivity)
      let endedOrInactive = existing.filter { !isLiveActivity($0) }
      let matching = liveExisting.filter {
        $0.attributes.schoolLabel == attributes.schoolLabel
          && $0.attributes.isDemo == attributes.isDemo
      }
      let mismatched = liveExisting.filter {
        $0.attributes.schoolLabel != attributes.schoolLabel
          || $0.attributes.isDemo != attributes.isDemo
      }

      for stale in endedOrInactive {
        await stale.end(nil, dismissalPolicy: .immediate)
      }
      for stale in mismatched {
        await stale.end(nil, dismissalPolicy: .immediate)
      }

      if let primary = matching.first {
        await primary.update(content)
        for duplicate in matching.dropFirst() {
          await duplicate.end(nil, dismissalPolicy: .immediate)
        }
        return true
      }

      do {
        _ = try Activity<CourseGrabAttributes>.request(
          attributes: attributes,
          content: content,
          pushType: nil
        )
        return true
      } catch {
        return false
      }
    }

    static func endGrabActivities(
      finalSummary: String?,
      outcomeCode: String?,
      outcomeLabel: String?,
      keepBriefly: Bool
    ) async {
      let activities = Activity<CourseGrabAttributes>.activities
      guard !activities.isEmpty else { return }

      if keepBriefly {
        let liveActivities = activities.filter(isLiveActivity)
        guard !liveActivities.isEmpty else { return }

        let nowSec = Date().timeIntervalSince1970
        let dismissAt = Date(timeIntervalSince1970: nowSec + 12)
        for activity in liveActivities {
          let prev = activity.content.state
          let resolvedCode =
            (outcomeCode?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? outcomeCode!
            : prev.outcomeCode
          let resolvedLabel =
            (outcomeLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? outcomeLabel!
            : (prev.outcomeLabel.isEmpty ? "已结束" : prev.outcomeLabel)
          let resolvedSummary =
            (finalSummary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? finalSummary!
            : prev.summary

          let finalState = CourseGrabAttributes.ContentState(
            running: false,
            modeLabel: prev.modeLabel,
            targetCourseName: prev.targetCourseName,
            targetSectionName: prev.targetSectionName,
            attemptCount: prev.attemptCount,
            activeCount: prev.activeCount,
            outcomeCode: resolvedCode,
            outcomeLabel: resolvedLabel,
            updatedAtEpochSec: nowSec,
            nextAttemptEpochSec: nil,
            summary: resolvedSummary
          )
          await activity.end(
            ActivityContent(state: finalState, staleDate: nil),
            dismissalPolicy: .after(dismissAt)
          )
        }
        for stale in activities where !isLiveActivity(stale) {
          await stale.end(nil, dismissalPolicy: .immediate)
        }
      } else {
        for activity in activities {
          await activity.end(nil, dismissalPolicy: .immediate)
        }
      }
    }

    static func endAllActivities() async {
      await endCourseActivities()
      for activity in Activity<CourseGrabAttributes>.activities {
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }

#endif
