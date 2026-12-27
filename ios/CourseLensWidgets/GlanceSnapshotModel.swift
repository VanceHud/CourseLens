import Foundation
import WidgetKit

// MARK: - App Group Storage (SideStore / AltStore & Fork Friendly)

enum GlanceAppGroupStore {
  static let snapshotKey = GlanceSharedStore.snapshotKey
  static let infoPlistKey = GlanceSharedStore.infoPlistKey

  static func resolvedAppGroupId() -> String? {
    GlanceSharedStore.primaryAppGroupId()
  }

  static func sharedDefaults() -> UserDefaults? {
    GlanceSharedStore.primarySharedDefaults()
  }

  static func loadSnapshot() -> GlanceSnapshot? {
    guard
      let raw = GlanceSharedStore.loadSnapshotJson(),
      let data = raw.data(using: .utf8)
    else {
      return nil
    }
    return try? JSONDecoder().decode(GlanceSnapshot.self, from: data)
  }
}

// MARK: - GlanceSnapshot v1 Decodable Schema

struct GlanceSnapshot: Decodable, Equatable {
  let schemaVersion: Int
  let generatedAtEpochSec: Int64
  let timezone: String
  let mode: String
  let schoolLabel: String
  let termId: String
  let semesterStart: String
  let totalWeeks: Int
  let grabStatus: GlanceGrabStatus
  let days: [GlanceDay]
  let weekGrid: GlanceWeekGrid
  let upcomingExams: [GlanceExam]

  enum CodingKeys: String, CodingKey {
    case schemaVersion
    case generatedAtEpochSec
    case timezone
    case mode
    case schoolLabel
    case termId
    case semesterStart
    case totalWeeks
    case grabStatus
    case days
    case weekGrid
    case upcomingExams
  }

  init(
    schemaVersion: Int = 1,
    generatedAtEpochSec: Int64 = 0,
    timezone: String = "Asia/Shanghai",
    mode: String = "empty",
    schoolLabel: String = "",
    termId: String = "",
    semesterStart: String = "",
    totalWeeks: Int = 20,
    grabStatus: GlanceGrabStatus = .idle,
    days: [GlanceDay] = [],
    weekGrid: GlanceWeekGrid = .empty,
    upcomingExams: [GlanceExam] = []
  ) {
    self.schemaVersion = schemaVersion
    self.generatedAtEpochSec = generatedAtEpochSec
    self.timezone = timezone
    self.mode = mode
    self.schoolLabel = schoolLabel
    self.termId = termId
    self.semesterStart = semesterStart
    self.totalWeeks = totalWeeks
    self.grabStatus = grabStatus
    self.days = days
    self.weekGrid = weekGrid
    self.upcomingExams = upcomingExams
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
    self.grabStatus = try c.decodeIfPresent(GlanceGrabStatus.self, forKey: .grabStatus) ?? .idle
    self.days = try c.decodeIfPresent([GlanceDay].self, forKey: .days) ?? []
    self.weekGrid = try c.decodeIfPresent(GlanceWeekGrid.self, forKey: .weekGrid) ?? .empty
    self.upcomingExams = try c.decodeIfPresent([GlanceExam].self, forKey: .upcomingExams) ?? []
  }

  var isEmptyMode: Bool {
    mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "empty"
  }

  var resolvedCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: timezone)
      ?? TimeZone(identifier: "Asia/Shanghai")
      ?? .current
    return cal
  }
}

struct GlanceGrabStatus: Decodable, Equatable {
  let running: Bool
  let activeCount: Int
  let summary: String

  static let idle = GlanceGrabStatus(running: false, activeCount: 0, summary: "")

  enum CodingKeys: String, CodingKey {
    case running
    case activeCount
    case summary
  }

  init(running: Bool = false, activeCount: Int = 0, summary: String = "") {
    self.running = running
    self.activeCount = activeCount
    self.summary = summary
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
    self.activeCount = try c.decodeIfPresent(Int.self, forKey: .activeCount) ?? 0
    self.summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
  }
}

struct GlanceDay: Decodable, Equatable {
  let date: String
  let weekday: Int
  let teachingWeek: Int?
  let inTerm: Bool
  let classes: [GlanceClass]

  enum CodingKeys: String, CodingKey {
    case date
    case weekday
    case teachingWeek
    case inTerm
    case classes
  }

  init(
    date: String,
    weekday: Int,
    teachingWeek: Int?,
    inTerm: Bool,
    classes: [GlanceClass]
  ) {
    self.date = date
    self.weekday = weekday
    self.teachingWeek = teachingWeek
    self.inTerm = inTerm
    self.classes = classes
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
    self.weekday = max(1, min(7, try c.decodeIfPresent(Int.self, forKey: .weekday) ?? 1))
    self.teachingWeek = try c.decodeIfPresent(Int.self, forKey: .teachingWeek)
    self.inTerm = try c.decodeIfPresent(Bool.self, forKey: .inTerm) ?? true
    self.classes = try c.decodeIfPresent([GlanceClass].self, forKey: .classes) ?? []
  }
}

struct GlanceClass: Decodable, Equatable, Identifiable {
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

  init(
    id: String,
    name: String,
    location: String,
    teacher: String = "",
    startPeriod: Int,
    endPeriod: Int,
    startEpochSec: Int64,
    endEpochSec: Int64,
    startClock: String,
    endClock: String,
    colorIndex: Int,
    isCustom: Bool = false
  ) {
    self.id = id
    self.name = name
    self.location = location
    self.teacher = teacher
    self.startPeriod = startPeriod
    self.endPeriod = endPeriod
    self.startEpochSec = startEpochSec
    self.endEpochSec = endEpochSec
    self.startClock = startClock
    self.endClock = endClock
    self.colorIndex = colorIndex
    self.isCustom = isCustom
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

  var startDate: Date {
    Date(timeIntervalSince1970: TimeInterval(startEpochSec))
  }

  var endDate: Date {
    Date(timeIntervalSince1970: TimeInterval(endEpochSec))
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

struct GlanceWeekSlot: Decodable, Equatable, Identifiable {
  let id: String
  let name: String
  let location: String
  let day: Int
  let startPeriod: Int
  let endPeriod: Int
  let colorIndex: Int
  let isCustom: Bool

  enum CodingKeys: String, CodingKey {
    case id
    case name
    case location
    case day
    case startPeriod
    case endPeriod
    case colorIndex
    case isCustom
  }

  init(
    id: String,
    name: String,
    location: String,
    day: Int,
    startPeriod: Int,
    endPeriod: Int,
    colorIndex: Int,
    isCustom: Bool = false
  ) {
    self.id = id
    self.name = name
    self.location = location
    self.day = day
    self.startPeriod = startPeriod
    self.endPeriod = endPeriod
    self.colorIndex = colorIndex
    self.isCustom = isCustom
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
    self.location = try c.decodeIfPresent(String.self, forKey: .location) ?? ""
    self.day = max(1, min(7, try c.decodeIfPresent(Int.self, forKey: .day) ?? 1))
    self.startPeriod = max(1, try c.decodeIfPresent(Int.self, forKey: .startPeriod) ?? 1)
    self.endPeriod = max(
      self.startPeriod,
      try c.decodeIfPresent(Int.self, forKey: .endPeriod) ?? self.startPeriod
    )
    self.colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
    self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
  }
}

struct GlanceWeekGrid: Decodable, Equatable {
  let teachingWeek: Int
  let weekStartDate: String
  let maxPeriod: Int
  let slots: [GlanceWeekSlot]

  static let empty = GlanceWeekGrid(teachingWeek: 0, weekStartDate: "", maxPeriod: 12, slots: [])

  enum CodingKeys: String, CodingKey {
    case teachingWeek
    case weekStartDate
    case maxPeriod
    case slots
  }

  init(
    teachingWeek: Int,
    weekStartDate: String,
    maxPeriod: Int,
    slots: [GlanceWeekSlot]
  ) {
    self.teachingWeek = teachingWeek
    self.weekStartDate = weekStartDate
    self.maxPeriod = max(1, maxPeriod)
    self.slots = slots
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.teachingWeek = try c.decodeIfPresent(Int.self, forKey: .teachingWeek) ?? 0
    self.weekStartDate = try c.decodeIfPresent(String.self, forKey: .weekStartDate) ?? ""
    self.maxPeriod = max(1, try c.decodeIfPresent(Int.self, forKey: .maxPeriod) ?? 12)
    self.slots = try c.decodeIfPresent([GlanceWeekSlot].self, forKey: .slots) ?? []
  }
}

struct GlanceExam: Decodable, Equatable, Identifiable {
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

  init(
    id: String,
    name: String,
    examName: String = "",
    date: String,
    startEpochSec: Int64? = nil,
    endEpochSec: Int64? = nil,
    timeText: String = "",
    location: String = "",
    seat: String = ""
  ) {
    self.id = id
    self.name = name
    self.examName = examName
    self.date = date
    self.startEpochSec = startEpochSec
    self.endEpochSec = endEpochSec
    self.timeText = timeText
    self.location = location
    self.seat = seat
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

// MARK: - Derived Offline Widget State

enum GlanceClassPhase: Equatable {
  case completed
  case ongoing
  case nextUp
  case upcoming
}

struct ExamCountdownSummary: Equatable, Identifiable {
  let exam: GlanceExam
  let daysLeft: Int

  var id: String { exam.id }

  var shortBadgeText: String {
    switch daysLeft {
    case ..<1: return "今天"
    case 1: return "明天"
    default: return "\(daysLeft)天"
    }
  }

  var fullBadgeText: String {
    switch daysLeft {
    case ..<1: return "今天开考"
    case 1: return "明天开考"
    default: return "\(daysLeft) 天后"
    }
  }

  var compactLocationAndSeat: String {
    let loc = exam.location.trimmingCharacters(in: .whitespacesAndNewlines)
    let seat = exam.seat.trimmingCharacters(in: .whitespacesAndNewlines)
    if !loc.isEmpty && !seat.isEmpty {
      return "\(loc) · 座\(seat)"
    }
    if !loc.isEmpty { return loc }
    if !seat.isEmpty { return "座\(seat)" }
    return ""
  }

  var compactDateAndTime: String {
    GlanceFormatting.compactExamDateTime(date: exam.date, timeText: exam.timeText)
  }
}

enum NextClassPulseState: Equatable {
  case empty
  case ongoing(course: GlanceClass, remainingMinutes: Int, progress: Double, nextToday: GlanceClass?)
  case upcomingToday(course: GlanceClass, startsInMinutes: Int)
  case upcomingFuture(course: GlanceClass, dayPrefix: String, dayDetail: String, totalCount: Int)
  case examFallback(summary: ExamCountdownSummary)
  case free(inTerm: Bool, completedTodayCount: Int)
}

struct TodayScheduleDisplay: Equatable {
  let isEmptySnapshot: Bool
  let isTomorrowPreview: Bool
  let sectionTitle: String
  let dateSubtitle: String
  let teachingWeekBadge: String?
  let visibleClasses: [GlanceClass]
  let totalCount: Int
  let remainingCount: Int
  let overflowCount: Int
  let inTerm: Bool
}

struct ResolvedWeekGrid: Equatable {
  let teachingWeek: Int
  let weekStartDate: String
  let maxPeriod: Int
  let slots: [GlanceWeekSlot]
  let showWeekend: Bool
  let todayIsoWeekday: Int?
  let columnDayNumbers: [Int]
}

// MARK: - Timeline Entry

struct GlanceTimelineEntry: TimelineEntry {
  let date: Date
  let snapshot: GlanceSnapshot?
  let isPlaceholder: Bool

  init(date: Date, snapshot: GlanceSnapshot?, isPlaceholder: Bool = false) {
    self.date = date
    self.snapshot = snapshot
    self.isPlaceholder = isPlaceholder
  }

  var isEmptySnapshot: Bool {
    guard let snapshot else { return true }
    return snapshot.isEmptyMode
  }

  var calendar: Calendar {
    if let snapshot {
      return snapshot.resolvedCalendar
    }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
    return cal
  }

  var nowEpochSec: Int64 {
    Int64(date.timeIntervalSince1970)
  }

  var todayDateKey: String {
    GlanceDateHelper.formatDateKey(date, calendar: calendar)
  }

  var tomorrowDateKey: String {
    guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) else {
      return ""
    }
    return GlanceDateHelper.formatDateKey(tomorrow, calendar: calendar)
  }

  var headerDateText: String {
    let comps = calendar.dateComponents([.month, .day, .weekday], from: date)
    let month = comps.month ?? 1
    let day = comps.day ?? 1
    let weekday = GlanceDateHelper.chineseWeekday(gregorian: comps.weekday ?? 1)
    return "\(month)月\(day)日 \(weekday)"
  }

  var todayIsoWeekday: Int {
    let gregorian = calendar.component(.weekday, from: date)
    // Gregorian Sun=1, Mon=2...Sat=7 -> ISO Mon=1...Sun=7
    return gregorian == 1 ? 7 : (gregorian - 1)
  }

  var todayDay: GlanceDay? {
    guard let snapshot, !snapshot.isEmptyMode else { return nil }
    return snapshot.days.first { $0.date == todayDateKey }
  }

  var tomorrowDay: GlanceDay? {
    guard let snapshot, !snapshot.isEmptyMode else { return nil }
    return snapshot.days.first { $0.date == tomorrowDateKey }
  }

  var teachingWeekBadge: String? {
    guard let snapshot, !snapshot.isEmptyMode else { return nil }
    if let week = todayDay?.teachingWeek {
      return "第\(week)周"
    }
    if snapshot.weekGrid.teachingWeek > 0 && todayDay == nil {
      return "第\(snapshot.weekGrid.teachingWeek)周"
    }
    if let today = todayDay, !today.inTerm {
      return "假期"
    }
    return nil
  }

  var sortedTodayClasses: [GlanceClass] {
    Self.sortedClasses(todayDay?.classes ?? [])
  }

  var sortedTomorrowClasses: [GlanceClass] {
    Self.sortedClasses(tomorrowDay?.classes ?? [])
  }

  var ongoingClass: GlanceClass? {
    let nowSec = nowEpochSec
    if let match = sortedTodayClasses.first(where: { $0.startEpochSec <= nowSec && nowSec < $0.endEpochSec }) {
      return match
    }
    guard let snapshot, !snapshot.isEmptyMode else { return nil }
    for day in snapshot.days {
      if let match = day.classes.first(where: { $0.startEpochSec <= nowSec && nowSec < $0.endEpochSec }) {
        return match
      }
    }
    return nil
  }

  var nextTodayClass: GlanceClass? {
    let nowSec = nowEpochSec
    return sortedTodayClasses.first { $0.startEpochSec > nowSec }
  }

  var upcomingExams: [ExamCountdownSummary] {
    guard let snapshot, !snapshot.isEmptyMode else { return [] }
    let nowSec = nowEpochSec
    let todayKey = todayDateKey
    let cal = calendar
    let startOfToday = cal.startOfDay(for: date)

    return snapshot.upcomingExams.compactMap { exam -> ExamCountdownSummary? in
      if let end = exam.endEpochSec, end <= nowSec {
        return nil
      }
      if exam.endEpochSec == nil, let start = exam.startEpochSec, start <= nowSec {
        return nil
      }
      if !exam.date.isEmpty && exam.date < todayKey {
        return nil
      }
      let daysLeft: Int
      if let examDate = GlanceDateHelper.parseDateKey(exam.date, calendar: cal) {
        let startOfExam = cal.startOfDay(for: examDate)
        daysLeft = max(0, cal.dateComponents([.day], from: startOfToday, to: startOfExam).day ?? 0)
      } else {
        daysLeft = 0
      }
      return ExamCountdownSummary(exam: exam, daysLeft: daysLeft)
    }
    .sorted { lhs, rhs in
      if lhs.exam.date != rhs.exam.date {
        return lhs.exam.date < rhs.exam.date
      }
      let lStart = lhs.exam.startEpochSec ?? Int64.max
      let rStart = rhs.exam.startEpochSec ?? Int64.max
      if lStart != rStart {
        return lStart < rStart
      }
      return lhs.exam.name < rhs.exam.name
    }
  }

  var nearestExam: ExamCountdownSummary? {
    upcomingExams.first
  }

  var nextClassPulse: NextClassPulseState {
    guard let snapshot, !snapshot.isEmptyMode else {
      return .empty
    }

    let nowSec = nowEpochSec
    if let active = ongoingClass {
      let remainingSec = max(1, active.endEpochSec - nowSec)
      let remainingMin = max(1, Int(ceil(Double(remainingSec) / 60.0)))
      let duration = max(1, active.endEpochSec - active.startEpochSec)
      let elapsed = max(0, min(duration, nowSec - active.startEpochSec))
      let progress = Double(elapsed) / Double(duration)
      return .ongoing(
        course: active,
        remainingMinutes: remainingMin,
        progress: progress,
        nextToday: nextTodayClass
      )
    }

    if let next = nextTodayClass {
      let deltaSec = max(1, next.startEpochSec - nowSec)
      let startsInMin = max(1, Int(ceil(Double(deltaSec) / 60.0)))
      return .upcomingToday(course: next, startsInMinutes: startsInMin)
    }

    if let firstTomorrow = sortedTomorrowClasses.first {
      let weekday = GlanceDateHelper.chineseWeekday(iso: tomorrowDay?.weekday ?? ((todayIsoWeekday % 7) + 1))
      return .upcomingFuture(
        course: firstTomorrow,
        dayPrefix: "明日首节",
        dayDetail: weekday,
        totalCount: sortedTomorrowClasses.count
      )
    }

    // Look ahead inside the 14-day window only if within 3 days; otherwise surface nearest exam first.
    if let exam = nearestExam {
      return .examFallback(summary: exam)
    }

    if let nextScheduledDay = snapshot.days.first(where: { $0.date > tomorrowDateKey && !$0.classes.isEmpty }),
       let firstClass = Self.sortedClasses(nextScheduledDay.classes).first
    {
      let label = GlanceDateHelper.shortMonthDayWeekday(
        dateKey: nextScheduledDay.date,
        fallbackIsoWeekday: nextScheduledDay.weekday
      )
      return .upcomingFuture(
        course: firstClass,
        dayPrefix: "近期课程",
        dayDetail: label,
        totalCount: nextScheduledDay.classes.count
      )
    }

    return .free(
      inTerm: todayDay?.inTerm ?? true,
      completedTodayCount: sortedTodayClasses.count
    )
  }

  func phase(for course: GlanceClass, isTomorrowPreview: Bool) -> GlanceClassPhase {
    guard !isTomorrowPreview else { return .upcoming }
    let nowSec = nowEpochSec
    if course.endEpochSec <= nowSec {
      return .completed
    }
    if course.startEpochSec <= nowSec && nowSec < course.endEpochSec {
      return .ongoing
    }
    if course.id == nextTodayClass?.id {
      return .nextUp
    }
    return .upcoming
  }

  func todayScheduleDisplay(maxRows: Int = 4) -> TodayScheduleDisplay {
    guard let snapshot, !snapshot.isEmptyMode else {
      return TodayScheduleDisplay(
        isEmptySnapshot: true,
        isTomorrowPreview: false,
        sectionTitle: "今日课表",
        dateSubtitle: headerDateText,
        teachingWeekBadge: nil,
        visibleClasses: [],
        totalCount: 0,
        remainingCount: 0,
        overflowCount: 0,
        inTerm: false
      )
    }

    let nowSec = nowEpochSec
    let todayClasses = sortedTodayClasses
    let remainingToday = todayClasses.filter { $0.endEpochSec > nowSec }

    if !remainingToday.isEmpty {
      let visible = Self.selectTimelineRows(
        from: todayClasses,
        nowEpochSec: nowSec,
        limit: maxRows
      )
      return TodayScheduleDisplay(
        isEmptySnapshot: false,
        isTomorrowPreview: false,
        sectionTitle: "今日课表",
        dateSubtitle: headerDateText,
        teachingWeekBadge: teachingWeekBadge,
        visibleClasses: visible,
        totalCount: todayClasses.count,
        remainingCount: remainingToday.count,
        overflowCount: max(0, todayClasses.count - visible.count),
        inTerm: todayDay?.inTerm ?? true
      )
    }

    // Today has ended or has no classes -> auto-switch to tomorrow preview.
    let tomorrowClasses = sortedTomorrowClasses
    if !tomorrowClasses.isEmpty {
      let visible = Array(tomorrowClasses.prefix(maxRows))
      let dateText = GlanceDateHelper.shortMonthDayWeekday(
        dateKey: tomorrowDay?.date ?? tomorrowDateKey,
        fallbackIsoWeekday: tomorrowDay?.weekday ?? ((todayIsoWeekday % 7) + 1)
      )
      let weekBadge = tomorrowDay?.teachingWeek.map { "第\($0)周" } ?? teachingWeekBadge
      return TodayScheduleDisplay(
        isEmptySnapshot: false,
        isTomorrowPreview: true,
        sectionTitle: "明日预告",
        dateSubtitle: dateText,
        teachingWeekBadge: weekBadge,
        visibleClasses: visible,
        totalCount: tomorrowClasses.count,
        remainingCount: tomorrowClasses.count,
        overflowCount: max(0, tomorrowClasses.count - visible.count),
        inTerm: tomorrowDay?.inTerm ?? true
      )
    }

    // If tomorrow is also free, preview the next scheduled day inside the 14-day window.
    if let nextScheduled = snapshot.days.first(where: { $0.date > tomorrowDateKey && !$0.classes.isEmpty }) {
      let classes = Self.sortedClasses(nextScheduled.classes)
      let visible = Array(classes.prefix(maxRows))
      let dateText = GlanceDateHelper.shortMonthDayWeekday(
        dateKey: nextScheduled.date,
        fallbackIsoWeekday: nextScheduled.weekday
      )
      let weekBadge = nextScheduled.teachingWeek.map { "第\($0)周" } ?? teachingWeekBadge
      return TodayScheduleDisplay(
        isEmptySnapshot: false,
        isTomorrowPreview: true,
        sectionTitle: "近期预告",
        dateSubtitle: dateText,
        teachingWeekBadge: weekBadge,
        visibleClasses: visible,
        totalCount: classes.count,
        remainingCount: classes.count,
        overflowCount: max(0, classes.count - visible.count),
        inTerm: nextScheduled.inTerm
      )
    }

    return TodayScheduleDisplay(
      isEmptySnapshot: false,
      isTomorrowPreview: false,
      sectionTitle: todayClasses.isEmpty ? "今日无课" : "今日已结束",
      dateSubtitle: headerDateText,
      teachingWeekBadge: teachingWeekBadge,
      visibleClasses: [],
      totalCount: todayClasses.count,
      remainingCount: 0,
      overflowCount: 0,
      inTerm: todayDay?.inTerm ?? true
    )
  }

  var resolvedWeekGrid: ResolvedWeekGrid {
    guard let snapshot, !snapshot.isEmptyMode else {
      return ResolvedWeekGrid(
        teachingWeek: 0,
        weekStartDate: "",
        maxPeriod: 12,
        slots: [],
        showWeekend: false,
        todayIsoWeekday: todayIsoWeekday,
        columnDayNumbers: []
      )
    }

    let cal = calendar
    let baseGrid = snapshot.weekGrid

    // If offline time rolled into a newer teaching week covered by the 14-day days[],
    // synthesize that week's grid so Monday midnight transitions stay accurate offline.
    let activeGrid: GlanceWeekGrid
    if let currentWeek = todayDay?.teachingWeek,
       currentWeek > 0,
       currentWeek != baseGrid.teachingWeek
    {
      let matchingDays = snapshot.days.filter { $0.teachingWeek == currentWeek }
      if !matchingDays.isEmpty {
        let mondayDate = cal.date(byAdding: .day, value: -(todayIsoWeekday - 1), to: cal.startOfDay(for: date)) ?? date
        let mondayKey = GlanceDateHelper.formatDateKey(mondayDate, calendar: cal)
        var synthSlots: [GlanceWeekSlot] = []
        var maxP = baseGrid.maxPeriod
        for day in matchingDays {
          for cls in day.classes {
            maxP = max(maxP, cls.endPeriod)
            synthSlots.append(
              GlanceWeekSlot(
                id: cls.id,
                name: cls.name,
                location: cls.location,
                day: day.weekday,
                startPeriod: cls.startPeriod,
                endPeriod: cls.endPeriod,
                colorIndex: cls.colorIndex,
                isCustom: cls.isCustom
              )
            )
          }
        }
        activeGrid = GlanceWeekGrid(
          teachingWeek: currentWeek,
          weekStartDate: mondayKey,
          maxPeriod: maxP,
          slots: synthSlots
        )
      } else {
        activeGrid = baseGrid
      }
    } else {
      activeGrid = baseGrid
    }

    let hasWeekendClasses = activeGrid.slots.contains { $0.day >= 6 }
    let columnCount = hasWeekendClasses ? 7 : 5
    let maxSlotPeriod = activeGrid.slots.map(\.endPeriod).max() ?? 0
    let displayMaxPeriod = max(8, min(14, max(activeGrid.maxPeriod, maxSlotPeriod)))

    var dayNumbers: [Int] = []
    var highlightedDay: Int?
    if let weekStart = GlanceDateHelper.parseDateKey(activeGrid.weekStartDate, calendar: cal) {
      let startOfWeek = cal.startOfDay(for: weekStart)
      let startOfToday = cal.startOfDay(for: date)
      for offset in 0..<columnCount {
        if let colDate = cal.date(byAdding: .day, value: offset, to: startOfWeek) {
          dayNumbers.append(cal.component(.day, from: colDate))
          if cal.isDate(colDate, inSameDayAs: startOfToday) {
            highlightedDay = offset + 1
          }
        }
      }
    } else if todayIsoWeekday <= columnCount {
      highlightedDay = todayIsoWeekday
    }

    return ResolvedWeekGrid(
      teachingWeek: activeGrid.teachingWeek,
      weekStartDate: activeGrid.weekStartDate,
      maxPeriod: displayMaxPeriod,
      slots: activeGrid.slots,
      showWeekend: hasWeekendClasses,
      todayIsoWeekday: highlightedDay,
      columnDayNumbers: dayNumbers
    )
  }

  private static func selectTimelineRows(
    from sortedClasses: [GlanceClass],
    nowEpochSec: Int64,
    limit: Int
  ) -> [GlanceClass] {
    guard sortedClasses.count > limit else { return sortedClasses }
    if let firstActiveIdx = sortedClasses.firstIndex(where: { $0.endEpochSec > nowEpochSec }) {
      // Keep at most 1 just-completed class for visual context if room allows.
      let startIdx = max(0, min(firstActiveIdx, sortedClasses.count - limit))
      let contextStart = (firstActiveIdx > 0 && (sortedClasses.count - firstActiveIdx) < limit)
        ? max(0, sortedClasses.count - limit)
        : startIdx
      return Array(sortedClasses[contextStart..<min(sortedClasses.count, contextStart + limit)])
    }
    return Array(sortedClasses.suffix(limit))
  }

  static func sortedClasses(_ classes: [GlanceClass]) -> [GlanceClass] {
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
}

// MARK: - Pure Swift Offline Timeline Provider

struct GlanceTimelineProvider: TimelineProvider {
  func placeholder(in context: Context) -> GlanceTimelineEntry {
    GlanceTimelineEntry(
      date: Date(),
      snapshot: GlanceSnapshot.samplePlaceholder(),
      isPlaceholder: true
    )
  }

  func getSnapshot(in context: Context, completion: @escaping (GlanceTimelineEntry) -> Void) {
    let now = Date()
    let stored = GlanceAppGroupStore.loadSnapshot()
    if context.isPreview, (stored == nil || stored?.isEmptyMode == true) {
      completion(
        GlanceTimelineEntry(
          date: now,
          snapshot: GlanceSnapshot.samplePlaceholder(referenceDate: now),
          isPlaceholder: true
        )
      )
      return
    }
    completion(GlanceTimelineEntry(date: now, snapshot: stored))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceTimelineEntry>) -> Void) {
    let now = Date()
    let snapshot = GlanceAppGroupStore.loadSnapshot()

    guard let snapshot, !snapshot.isEmptyMode else {
      // Retry within 15 minutes instead of waiting until midnight in case an initial
      // WidgetKit reload was coalesced before the host app finished persisting its snapshot.
      let retryAt = now.addingTimeInterval(15 * 60)
      let entry = GlanceTimelineEntry(date: now, snapshot: snapshot)
      completion(Timeline(entries: [entry], policy: .after(retryAt)))
      return
    }

    let dates = GlanceTimelineBuilder.buildTimelineDates(for: snapshot, now: now)
    let entries = dates.map { GlanceTimelineEntry(date: $0, snapshot: snapshot) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

enum GlanceTimelineBuilder {
  /// Builds exact offline transition timestamps over the next 24 hours:
  /// - `now`
  /// - every upcoming class start & end boundary in `(now, now + 24h]`
  /// - every upcoming exam start & end boundary in `(now, now + 24h]`
  /// - next local midnight in `snapshot.timezone` (e.g., `Asia/Shanghai`)
  /// - lightweight 10-min refresh ticks during the active/imminent class (budget-capped)
  static func buildTimelineDates(
    for snapshot: GlanceSnapshot,
    now: Date,
    horizonSeconds: TimeInterval = 24 * 3600,
    maxEntries: Int = 44
  ) -> [Date] {
    let horizon = now.addingTimeInterval(horizonSeconds)
    let nowSec = now.timeIntervalSince1970
    let horizonSec = horizon.timeIntervalSince1970
    let cal = snapshot.resolvedCalendar

    var boundaryTimes: [TimeInterval] = [nowSec]

    // 1. Exact class start & end boundaries inside (now, now + 24h].
    for day in snapshot.days {
      for cls in day.classes {
        let start = TimeInterval(cls.startEpochSec)
        let end = TimeInterval(cls.endEpochSec)
        if start > nowSec && start <= horizonSec {
          boundaryTimes.append(start)
        }
        if end > nowSec && end <= horizonSec {
          boundaryTimes.append(end)
        }
      }
    }

    // 2. Exact exam start & end boundaries inside (now, now + 24h].
    for exam in snapshot.upcomingExams {
      if let startEpoch = exam.startEpochSec {
        let t = TimeInterval(startEpoch)
        if t > nowSec && t <= horizonSec {
          boundaryTimes.append(t)
        }
      }
      if let endEpoch = exam.endEpochSec {
        let t = TimeInterval(endEpoch)
        if t > nowSec && t <= horizonSec {
          boundaryTimes.append(t)
        }
      }
    }

    // 3. Exact next midnight in snapshot timezone so today/tomorrow & exam days-left flip cleanly.
    let startOfToday = cal.startOfDay(for: now)
    if let nextMidnight = cal.date(byAdding: .day, value: 1, to: startOfToday) {
      let midnightSec = nextMidnight.timeIntervalSince1970
      if midnightSec > nowSec && midnightSec <= horizonSec {
        boundaryTimes.append(midnightSec)
      }
    }

    // 4. Always anchor horizon end so `.atEnd` re-materializes the next 24h window.
    boundaryTimes.append(horizonSec)

    var uniqueBoundaries = deduplicateAndSort(boundaryTimes)

    // 5. Add lightweight 10-minute ticks while a class is ongoing or starting within 60 mins
    //    so minute countdown text stays fresh within WidgetKit's timeline budget.
    if uniqueBoundaries.count < maxEntries {
      var extraTicks: [TimeInterval] = []
      let step: TimeInterval = 10 * 60
      for day in snapshot.days {
        for cls in day.classes {
          let start = TimeInterval(cls.startEpochSec)
          let end = TimeInterval(cls.endEpochSec)
          if start <= nowSec && nowSec < end {
            var tick = nowSec + step
            while tick < end - 60 && tick < horizonSec {
              extraTicks.append(tick)
              tick += step
            }
          } else if start > nowSec && start <= nowSec + 60 * 60 {
            var tick = nowSec + step
            while tick < start - 60 && tick < horizonSec {
              extraTicks.append(tick)
              tick += step
            }
          }
        }
      }

      let remainingBudget = max(0, maxEntries - uniqueBoundaries.count)
      if remainingBudget > 0 && !extraTicks.isEmpty {
        let merged = uniqueBoundaries + Array(extraTicks.sorted().prefix(remainingBudget))
        uniqueBoundaries = deduplicateAndSort(merged)
      }
    }

    return uniqueBoundaries.map { Date(timeIntervalSince1970: $0) }
  }

  private static func deduplicateAndSort(_ timestamps: [TimeInterval]) -> [TimeInterval] {
    let sorted = timestamps.sorted()
    var result: [TimeInterval] = []
    for ts in sorted {
      if let last = result.last, abs(ts - last) < 1.0 {
        continue
      }
      result.append(ts)
    }
    return result
  }
}

// MARK: - Date & Text Helpers

enum GlanceDateHelper {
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

  static func chineseWeekday(gregorian weekday: Int) -> String {
    switch weekday {
    case 1: return "周日"
    case 2: return "周一"
    case 3: return "周二"
    case 4: return "周三"
    case 5: return "周四"
    case 6: return "周五"
    case 7: return "周六"
    default: return ""
    }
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

  static func shortWeekdayChar(iso weekday: Int) -> String {
    switch weekday {
    case 1: return "一"
    case 2: return "二"
    case 3: return "三"
    case 4: return "四"
    case 5: return "五"
    case 6: return "六"
    case 7: return "日"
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
}

enum GlanceFormatting {
  private static let embeddedDateRegex = try? NSRegularExpression(
    pattern: "(\\d{4})[-/.年](\\d{1,2})[-/.月](\\d{1,2})(?!\\d)"
  )

  static func startsInText(minutes: Int) -> String {
    let clamped = max(1, minutes)
    if clamped < 60 {
      return "\(clamped) 分钟后"
    }
    let hours = clamped / 60
    let rem = clamped % 60
    if rem == 0 {
      return "\(hours) 小时后"
    }
    return "\(hours)h \(rem)m 后"
  }

  static func compactStartsInText(minutes: Int) -> String {
    let clamped = max(1, minutes)
    if clamped < 60 {
      return "\(clamped)m后"
    }
    let hours = clamped / 60
    let rem = clamped % 60
    return rem == 0 ? "\(hours)h后" : "\(hours)h\(rem)m"
  }

  static func truncate(_ text: String, maxChars: Int) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count > maxChars, maxChars > 1 else { return trimmed }
    return String(trimmed.prefix(maxChars - 1)) + "…"
  }

  static func examTimeTextContainsDate(_ timeText: String, date: String) -> Bool {
    guard !date.isEmpty, !timeText.isEmpty else { return false }
    if timeText.hasPrefix(date) || timeText.contains(date) {
      return true
    }
    guard let regex = embeddedDateRegex else { return false }
    let nsDate = date as NSString
    guard
      let targetMatch = regex.firstMatch(
        in: date,
        range: NSRange(location: 0, length: nsDate.length)
      ),
      targetMatch.numberOfRanges == 4,
      let targetYear = Int(nsDate.substring(with: targetMatch.range(at: 1))),
      let targetMonth = Int(nsDate.substring(with: targetMatch.range(at: 2))),
      let targetDay = Int(nsDate.substring(with: targetMatch.range(at: 3)))
    else {
      return false
    }

    let nsTime = timeText as NSString
    let matches = regex.matches(in: timeText, range: NSRange(location: 0, length: nsTime.length))
    for match in matches where match.numberOfRanges == 4 {
      let y = Int(nsTime.substring(with: match.range(at: 1)))
      let m = Int(nsTime.substring(with: match.range(at: 2)))
      let d = Int(nsTime.substring(with: match.range(at: 3)))
      if y == targetYear && m == targetMonth && d == targetDay {
        return true
      }
    }
    return false
  }

  static func compactExamDateTime(date: String, timeText: String) -> String {
    let trimmedDate = date.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedTime = timeText.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmedTime.isEmpty {
      return shortMonthDay(from: trimmedDate)
    }
    if !trimmedDate.isEmpty && !examTimeTextContainsDate(trimmedTime, date: trimmedDate) {
      return "\(shortMonthDay(from: trimmedDate)) \(trimmedTime)"
    }
    // Strip leading YYYY- from YYYY-MM-DD HH:mm-HH:mm for tighter widget legibility.
    if trimmedTime.count >= 10,
       trimmedTime.prefix(4).allSatisfy(\.isNumber),
       trimmedTime.dropFirst(4).first == "-"
    {
      return String(trimmedTime.dropFirst(5))
    }
    return trimmedTime
  }

  static func shortMonthDay(from dateKey: String) -> String {
    let parts = dateKey.split(separator: "-")
    guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else {
      return dateKey
    }
    return "\(m)月\(d)日"
  }
}

// MARK: - Widget Gallery Sample Placeholder

extension GlanceSnapshot {
  static func samplePlaceholder(referenceDate: Date = Date()) -> GlanceSnapshot {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

    let startOfToday = cal.startOfDay(for: referenceDate)
    let todayKey = GlanceDateHelper.formatDateKey(startOfToday, calendar: cal)
    let tomorrowDate = cal.date(byAdding: .day, value: 1, to: startOfToday) ?? referenceDate
    let tomorrowKey = GlanceDateHelper.formatDateKey(tomorrowDate, calendar: cal)

    let gregorianW = cal.component(.weekday, from: startOfToday)
    let todayIso = gregorianW == 1 ? 7 : (gregorianW - 1)
    let mondayDate = cal.date(byAdding: .day, value: -(todayIso - 1), to: startOfToday) ?? startOfToday
    let mondayKey = GlanceDateHelper.formatDateKey(mondayDate, calendar: cal)

    let nowSec = Int64(referenceDate.timeIntervalSince1970)
    let c1Start = nowSec - 18 * 60
    let c1End = nowSec + 82 * 60
    let c2Start = nowSec + 130 * 60
    let c2End = nowSec + 230 * 60
    let c3Start = nowSec + 250 * 60
    let c3End = nowSec + 350 * 60

    let todayClasses: [GlanceClass] = [
      GlanceClass(
        id: "sample-1",
        name: "编译原理",
        location: "信息楼 204",
        teacher: "林教授",
        startPeriod: 3,
        endPeriod: 4,
        startEpochSec: c1Start,
        endEpochSec: c1End,
        startClock: "10:00",
        endClock: "11:40",
        colorIndex: 0
      ),
      GlanceClass(
        id: "sample-2",
        name: "操作系统",
        location: "教A 302",
        teacher: "陈老师",
        startPeriod: 5,
        endPeriod: 6,
        startEpochSec: c2Start,
        endEpochSec: c2End,
        startClock: "14:00",
        endClock: "15:40",
        colorIndex: 1
      ),
      GlanceClass(
        id: "sample-3",
        name: "计算机网络",
        location: "实验楼 405",
        teacher: "周教授",
        startPeriod: 7,
        endPeriod: 8,
        startEpochSec: c3Start,
        endEpochSec: c3End,
        startClock: "16:00",
        endClock: "17:40",
        colorIndex: 2
      ),
    ]

    let tomorrowClasses: [GlanceClass] = [
      GlanceClass(
        id: "sample-4",
        name: "算法设计与分析",
        location: "博学楼 108",
        startPeriod: 1,
        endPeriod: 2,
        startEpochSec: nowSec + 22 * 3600,
        endEpochSec: nowSec + 23 * 3600 + 2400,
        startClock: "08:00",
        endClock: "09:40",
        colorIndex: 5
      ),
    ]

    let sampleSlots: [GlanceWeekSlot] = [
      GlanceWeekSlot(id: "g1", name: "高等数学", location: "教A 101", day: 1, startPeriod: 1, endPeriod: 2, colorIndex: 4),
      GlanceWeekSlot(id: "g2", name: "操作系统", location: "教A 302", day: 1, startPeriod: 5, endPeriod: 6, colorIndex: 1),
      GlanceWeekSlot(id: "g3", name: "数据结构", location: "信息 305", day: 2, startPeriod: 3, endPeriod: 4, colorIndex: 3),
      GlanceWeekSlot(id: "g4", name: "大学英语", location: "外语楼 201", day: 2, startPeriod: 7, endPeriod: 8, colorIndex: 6),
      GlanceWeekSlot(id: "g5", name: "编译原理", location: "信息 204", day: 3, startPeriod: 3, endPeriod: 4, colorIndex: 0),
      GlanceWeekSlot(id: "g6", name: "操作系统", location: "教A 302", day: 3, startPeriod: 5, endPeriod: 6, colorIndex: 1),
      GlanceWeekSlot(id: "g7", name: "计算机网络", location: "实验 405", day: 3, startPeriod: 7, endPeriod: 8, colorIndex: 2),
      GlanceWeekSlot(id: "g8", name: "算法设计", location: "博学 108", day: 4, startPeriod: 1, endPeriod: 2, colorIndex: 5),
      GlanceWeekSlot(id: "g9", name: "编译原理", location: "信息 204", day: 4, startPeriod: 5, endPeriod: 6, colorIndex: 0),
      GlanceWeekSlot(id: "g10", name: "数据库系统", location: "信息 402", day: 5, startPeriod: 3, endPeriod: 4, colorIndex: 7),
    ]

    let exam1Date = cal.date(byAdding: .day, value: 3, to: startOfToday) ?? startOfToday
    let exam2Date = cal.date(byAdding: .day, value: 9, to: startOfToday) ?? startOfToday
    let exam3Date = cal.date(byAdding: .day, value: 16, to: startOfToday) ?? startOfToday

    let sampleExams: [GlanceExam] = [
      GlanceExam(
        id: "e1",
        name: "编译原理",
        examName: "期末考试",
        date: GlanceDateHelper.formatDateKey(exam1Date, calendar: cal),
        timeText: "09:00-11:00",
        location: "信息楼 204",
        seat: "18"
      ),
      GlanceExam(
        id: "e2",
        name: "操作系统",
        examName: "期末考试",
        date: GlanceDateHelper.formatDateKey(exam2Date, calendar: cal),
        timeText: "14:00-16:00",
        location: "教A 302",
        seat: "07"
      ),
      GlanceExam(
        id: "e3",
        name: "计算机网络",
        examName: "期末考试",
        date: GlanceDateHelper.formatDateKey(exam3Date, calendar: cal),
        timeText: "09:00-11:00",
        location: "博学楼 108",
        seat: "24"
      ),
    ]

    return GlanceSnapshot(
      schemaVersion: 1,
      generatedAtEpochSec: nowSec,
      timezone: "Asia/Shanghai",
      mode: "demo",
      schoolLabel: "CourseLens",
      termId: "2026-2027-1",
      semesterStart: mondayKey,
      totalWeeks: 20,
      grabStatus: .idle,
      days: [
        GlanceDay(
          date: todayKey,
          weekday: todayIso,
          teachingWeek: 12,
          inTerm: true,
          classes: todayClasses
        ),
        GlanceDay(
          date: tomorrowKey,
          weekday: (todayIso % 7) + 1,
          teachingWeek: 12,
          inTerm: true,
          classes: tomorrowClasses
        ),
      ],
      weekGrid: GlanceWeekGrid(
        teachingWeek: 12,
        weekStartDate: mondayKey,
        maxPeriod: 10,
        slots: sampleSlots
      ),
      upcomingExams: sampleExams
    )
  }
}
