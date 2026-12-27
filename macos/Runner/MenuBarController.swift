import Cocoa
import FlutterMacOS
import SwiftUI

// MARK: - GlanceSnapshot v1 Decodable Models

struct GlanceSnapshot: Decodable, Equatable {
  let schemaVersion: Int
  let generatedAtEpochSec: Int64?
  let timezone: String
  let mode: String
  let schoolLabel: String
  let termId: String
  let semesterStart: String?
  let totalWeeks: Int?
  let grabStatus: GlanceGrabStatus?
  let days: [GlanceDay]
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
    case upcomingExams
  }

  init(
    schemaVersion: Int = 1,
    generatedAtEpochSec: Int64? = nil,
    timezone: String = "Asia/Shanghai",
    mode: String = "empty",
    schoolLabel: String = "",
    termId: String = "",
    semesterStart: String? = nil,
    totalWeeks: Int? = nil,
    grabStatus: GlanceGrabStatus? = nil,
    days: [GlanceDay] = [],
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
    self.upcomingExams = upcomingExams
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    self.generatedAtEpochSec = try c.decodeIfPresent(Int64.self, forKey: .generatedAtEpochSec)
    self.timezone = try c.decodeIfPresent(String.self, forKey: .timezone) ?? "Asia/Shanghai"
    self.mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "empty"
    self.schoolLabel = try c.decodeIfPresent(String.self, forKey: .schoolLabel) ?? ""
    self.termId = try c.decodeIfPresent(String.self, forKey: .termId) ?? ""
    self.semesterStart = try c.decodeIfPresent(String.self, forKey: .semesterStart)
    self.totalWeeks = try c.decodeIfPresent(Int.self, forKey: .totalWeeks)
    self.grabStatus = try c.decodeIfPresent(GlanceGrabStatus.self, forKey: .grabStatus)
    self.days = try c.decodeIfPresent([GlanceDay].self, forKey: .days) ?? []
    self.upcomingExams = try c.decodeIfPresent([GlanceExam].self, forKey: .upcomingExams) ?? []
  }

  var isEmptyMode: Bool {
    mode.lowercased() == "empty"
  }
}

struct GlanceGrabStatus: Decodable, Equatable {
  let running: Bool
  let activeCount: Int
  let summary: String

  enum CodingKeys: String, CodingKey {
    case running
    case activeCount
    case summary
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

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
    self.weekday = try c.decodeIfPresent(Int.self, forKey: .weekday) ?? 1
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

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let decodedId = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
    self.id = decodedId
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

// MARK: - Derived Offline State & ViewModel

enum MenuBarHeroState: Equatable {
  case empty
  case ongoing(course: GlanceClass, remainingMinutes: Int, progress: Double)
  case upcoming(course: GlanceClass, startsInMinutes: Int)
  case finishedToday(completedCount: Int, tomorrowCount: Int)
  case noClassesToday(inTerm: Bool, tomorrowCount: Int)
}

enum TimelineClassPhase {
  case completed
  case ongoing
  case upcoming
}

struct MenuBarTimelineSection {
  let title: String
  let trailingBadge: String
  let isToday: Bool
  let classes: [GlanceClass]
}

struct MenuBarUpcomingExamSummary {
  let exam: GlanceExam
  let daysLeft: Int

  var daysBadgeText: String {
    switch daysLeft {
    case ..<1:
      return "今天"
    case 1:
      return "明天"
    default:
      return "\(daysLeft) 天后"
    }
  }
}

final class MenuBarPopoverViewModel: ObservableObject {
  @Published var snapshot: GlanceSnapshot?
  @Published var now: Date = Date()
  @Published var showLiveTitle: Bool = true
  @Published var isDark: Bool = false
  @Published var liquidGlassEnabled: Bool = true
  @Published var isRefreshing: Bool = false

  private var refreshSpinResetWorkItem: DispatchWorkItem?

  var snapshotCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    let tzId = snapshot?.timezone ?? "Asia/Shanghai"
    calendar.timeZone = TimeZone(identifier: tzId)
      ?? TimeZone(identifier: "Asia/Shanghai")
      ?? .current
    return calendar
  }

  var nowEpochSec: Int64 {
    Int64(now.timeIntervalSince1970)
  }

  var todayDateKey: String {
    Self.formatDateKey(now, calendar: snapshotCalendar)
  }

  var tomorrowDateKey: String {
    guard let tomorrow = snapshotCalendar.date(byAdding: .day, value: 1, to: now) else {
      return ""
    }
    return Self.formatDateKey(tomorrow, calendar: snapshotCalendar)
  }

  var headerDateText: String {
    let comps = snapshotCalendar.dateComponents([.month, .day, .weekday], from: now)
    let month = comps.month ?? 1
    let day = comps.day ?? 1
    let weekdayLabel = Self.chineseWeekday(forGregorianWeekday: comps.weekday ?? 1)
    return "\(month)月\(day)日 · \(weekdayLabel)"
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
      return "第 \(week) 周"
    }
    if let today = todayDay, !today.inTerm {
      return "假期"
    }
    return nil
  }

  var subtitleText: String {
    guard let snapshot, !snapshot.isEmptyMode else {
      return "未同步课表 · 打开主窗口登录"
    }
    let label = snapshot.schoolLabel.trimmingCharacters(in: .whitespacesAndNewlines)
    let modeSuffix: String
    switch snapshot.mode.lowercased() {
    case "demo":
      modeSuffix = "演示模式"
    default:
      modeSuffix = snapshot.termId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    if !label.isEmpty && !modeSuffix.isEmpty {
      return "\(label) · \(modeSuffix)"
    }
    if !label.isEmpty {
      return label
    }
    if !modeSuffix.isEmpty {
      return "CourseLens · \(modeSuffix)"
    }
    return "CourseLens"
  }

  var sortedTodayClasses: [GlanceClass] {
    guard let classes = todayDay?.classes else { return [] }
    return Self.sortedClasses(classes)
  }

  var sortedTomorrowClasses: [GlanceClass] {
    guard let classes = tomorrowDay?.classes else { return [] }
    return Self.sortedClasses(classes)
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

  var heroState: MenuBarHeroState {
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
      return .ongoing(course: active, remainingMinutes: remainingMin, progress: progress)
    }

    if let next = nextTodayClass {
      let deltaSec = max(1, next.startEpochSec - nowSec)
      let startsInMin = max(1, Int(ceil(Double(deltaSec) / 60.0)))
      return .upcoming(course: next, startsInMinutes: startsInMin)
    }

    let todayClasses = sortedTodayClasses
    let tomorrowCount = sortedTomorrowClasses.count
    if !todayClasses.isEmpty {
      return .finishedToday(completedCount: todayClasses.count, tomorrowCount: tomorrowCount)
    }
    return .noClassesToday(inTerm: todayDay?.inTerm ?? true, tomorrowCount: tomorrowCount)
  }

  var timelineSection: MenuBarTimelineSection? {
    guard let snapshot, !snapshot.isEmptyMode else { return nil }

    let nowSec = nowEpochSec
    let todayClasses = sortedTodayClasses
    let hasRemainingToday = todayClasses.contains { $0.endEpochSec > nowSec }

    if hasRemainingToday {
      let remainingCount = todayClasses.filter { $0.endEpochSec > nowSec }.count
      return MenuBarTimelineSection(
        title: "今日课程",
        trailingBadge: "余 \(remainingCount) / \(todayClasses.count) 节",
        isToday: true,
        classes: todayClasses
      )
    }

    // Today has finished or has no classes -> preview tomorrow's classes.
    if let tomorrow = tomorrowDay, !tomorrow.classes.isEmpty {
      let classes = Self.sortedClasses(tomorrow.classes)
      let dateLabel = Self.shortMonthDayWeekday(for: tomorrow.date, fallbackWeekday: tomorrow.weekday)
      return MenuBarTimelineSection(
        title: "明日预告 · \(dateLabel)",
        trailingBadge: "\(classes.count) 节课",
        isToday: false,
        classes: classes
      )
    }

    // If tomorrow is also free, preview the next scheduled day inside the 14-day window.
    if let nextScheduledDay = snapshot.days.first(where: { $0.date > tomorrowDateKey && !$0.classes.isEmpty }) {
      let classes = Self.sortedClasses(nextScheduledDay.classes)
      let dateLabel = Self.shortMonthDayWeekday(
        for: nextScheduledDay.date,
        fallbackWeekday: nextScheduledDay.weekday
      )
      return MenuBarTimelineSection(
        title: "近期预告 · \(dateLabel)",
        trailingBadge: "\(classes.count) 节课",
        isToday: false,
        classes: classes
      )
    }

    return MenuBarTimelineSection(
      title: "明日预告",
      trailingBadge: "0 节",
      isToday: false,
      classes: []
    )
  }

  var nearestUpcomingExam: MenuBarUpcomingExamSummary? {
    guard let snapshot, !snapshot.isEmptyMode else { return nil }

    let nowSec = nowEpochSec
    let todayKey = todayDateKey
    let upcoming = snapshot.upcomingExams.filter { exam in
      if let end = exam.endEpochSec {
        return end > nowSec
      }
      if let start = exam.startEpochSec {
        return start > nowSec
      }
      return exam.date >= todayKey
    }
    .sorted { lhs, rhs in
      if lhs.date != rhs.date {
        return lhs.date < rhs.date
      }
      return (lhs.startEpochSec ?? Int64.max) < (rhs.startEpochSec ?? Int64.max)
    }

    guard let first = upcoming.first else { return nil }
    let daysLeft = computeDaysLeft(until: first.date)
    return MenuBarUpcomingExamSummary(exam: first, daysLeft: daysLeft)
  }

  func phase(for cls: GlanceClass, isToday: Bool) -> TimelineClassPhase {
    guard isToday else { return .upcoming }
    let nowSec = nowEpochSec
    if cls.endEpochSec <= nowSec {
      return .completed
    }
    if cls.startEpochSec <= nowSec && nowSec < cls.endEpochSec {
      return .ongoing
    }
    return .upcoming
  }

  func computedMenuBarTitle() -> String {
    guard showLiveTitle, let snapshot, !snapshot.isEmptyMode else {
      return ""
    }

    if let grab = snapshot.grabStatus, grab.running {
      if grab.activeCount > 0 {
        return " ⚡抢课(\(grab.activeCount))"
      }
      return " ⚡抢课中"
    }

    let nowSec = nowEpochSec
    if let active = ongoingClass {
      let remainingMin = max(1, Int(ceil(Double(max(1, active.endEpochSec - nowSec)) / 60.0)))
      let shortName = Self.truncateCourseName(active.name)
      return " \(shortName) · 剩\(remainingMin)m"
    }

    if let next = nextTodayClass {
      let deltaSec = next.startEpochSec - nowSec
      if deltaSec > 0 && deltaSec <= 120 * 60 {
        let shortName = Self.truncateCourseName(next.name)
        return " \(next.startClock) \(shortName)"
      }
    }

    return ""
  }

  func triggerRefreshFeedback() {
    refreshSpinResetWorkItem?.cancel()
    isRefreshing = true
    let workItem = DispatchWorkItem { [weak self] in
      self?.isRefreshing = false
    }
    refreshSpinResetWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: workItem)
  }

  func finishRefreshFeedback() {
    refreshSpinResetWorkItem?.cancel()
    refreshSpinResetWorkItem = nil
    isRefreshing = false
  }

  private func computeDaysLeft(until dateString: String) -> Int {
    let calendar = snapshotCalendar
    guard let examDate = Self.parseDateKey(dateString, calendar: calendar) else {
      return 0
    }
    let startOfToday = calendar.startOfDay(for: now)
    let startOfExam = calendar.startOfDay(for: examDate)
    let diff = calendar.dateComponents([.day], from: startOfToday, to: startOfExam).day ?? 0
    return max(0, diff)
  }

  static func truncateCourseName(_ rawName: String, maxChars: Int = 8) -> String {
    let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "课程" }
    guard trimmed.count > maxChars else { return trimmed }
    let prefixLength = max(1, maxChars - 1)
    return String(trimmed.prefix(prefixLength)) + "…"
  }

  static func sortedClasses(_ classes: [GlanceClass]) -> [GlanceClass] {
    classes.sorted { lhs, rhs in
      if lhs.startEpochSec != rhs.startEpochSec {
        return lhs.startEpochSec < rhs.startEpochSec
      }
      return lhs.startPeriod < rhs.startPeriod
    }
  }

  static func formatDateKey(_ date: Date, calendar: Calendar) -> String {
    let comps = calendar.dateComponents([.year, .month, .day], from: date)
    let y = comps.year ?? 1970
    let m = comps.month ?? 1
    let d = comps.day ?? 1
    return String(format: "%04d-%02d-%02d", y, m, d)
  }

  static func parseDateKey(_ key: String, calendar: Calendar) -> Date? {
    let parts = key.split(separator: "-")
    guard parts.count == 3,
          let year = Int(parts[0]),
          let month = Int(parts[1]),
          let day = Int(parts[2]) else {
      return nil
    }
    var comps = DateComponents()
    comps.calendar = calendar
    comps.timeZone = calendar.timeZone
    comps.year = year
    comps.month = month
    comps.day = day
    return calendar.date(from: comps)
  }

  static func shortMonthDayWeekday(for dateKey: String, fallbackWeekday: Int) -> String {
    let parts = dateKey.split(separator: "-")
    let weekdayText = chineseWeekday(forIsoWeekday: fallbackWeekday)
    guard parts.count == 3,
          let month = Int(parts[1]),
          let day = Int(parts[2]) else {
      return weekdayText
    }
    return "\(month)月\(day)日 \(weekdayText)"
  }

  static func chineseWeekday(forGregorianWeekday weekday: Int) -> String {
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

  static func chineseWeekday(forIsoWeekday weekday: Int) -> String {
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

  static func courseAccentColor(for colorIndex: Int) -> Color {
    let palette: [Color] = [
      Color(red: 0.231, green: 0.373, blue: 0.620), // Slate Cobalt    (#3B5F9E)
      Color(red: 0.239, green: 0.478, blue: 0.384), // Sage Moss       (#3D7A62)
      Color(red: 0.659, green: 0.365, blue: 0.263), // Warm Terracotta (#A85D43)
      Color(red: 0.459, green: 0.341, blue: 0.545), // Dusk Plum       (#75578B)
      Color(red: 0.608, green: 0.455, blue: 0.180), // Ochre Sand      (#9B742E)
      Color(red: 0.184, green: 0.455, blue: 0.510), // Fjord Teal      (#2F7482)
      Color(red: 0.620, green: 0.310, blue: 0.380), // Camellia Rose   (#9E4F61)
      Color(red: 0.302, green: 0.349, blue: 0.600), // Indigo Ink      (#4D5999)
    ]
    let safeIndex = ((colorIndex % palette.count) + palette.count) % palette.count
    return palette[safeIndex]
  }
}

// MARK: - Native MenuBar Controller

final class MenuBarController: NSObject, NSPopoverDelegate, NSMenuDelegate {
  static let channelName = "courselens/macos_menubar"

  private let channel: FlutterMethodChannel
  private let viewModel = MenuBarPopoverViewModel()

  private var statusItem: NSStatusItem?
  private var popover: NSPopover?
  private var popoverViewController: MenuBarPopoverHostViewController?
  private var refreshTimer: Timer?
  private var globalClickMonitor: Any?
  private var terminateObserver: NSObjectProtocol?

  init(binaryMessenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: binaryMessenger
    )
    super.init()

    self.channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      self.handleMethodCall(call, result: result)
    }

    self.terminateObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.teardownStatusItem()
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
    if let observer = terminateObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    teardownStatusItem()
  }

  // MARK: - MethodChannel Dispatch

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    runOnMain { [weak self] in
      guard let self else {
        result(nil)
        return
      }

      switch call.method {
      case "initialize":
        let args = call.arguments as? [String: Any] ?? [:]
        self.applyPreferences(from: args)
        self.ensureStatusItemCreated()
        self.refreshAllViews()
        result(true)

      case "updateSnapshot":
        guard
          let args = call.arguments as? [String: Any],
          let snapshotJson = args["snapshotJson"] as? String
        else {
          result(
            FlutterError(
              code: "INVALID_ARGUMENTS",
              message: "Expected {snapshotJson: String, showLiveTitle: Bool, isDark: Bool, liquidGlassEnabled: Bool}.",
              details: nil
            )
          )
          return
        }

        self.applyPreferences(from: args)
        guard let jsonData = snapshotJson.data(using: .utf8) else {
          result(
            FlutterError(
              code: "INVALID_SNAPSHOT",
              message: "Unable to encode snapshotJson as UTF-8.",
              details: nil
            )
          )
          return
        }

        do {
          let decoded = try JSONDecoder().decode(GlanceSnapshot.self, from: jsonData)
          self.viewModel.snapshot = decoded
          self.viewModel.now = Date()
          self.viewModel.finishRefreshFeedback()
          if decoded.isEmptyMode {
            self.stopRefreshTimer()
          } else {
            self.startRefreshTimerIfNeeded()
          }
          self.refreshAllViews()
          result(true)
        } catch {
          result(
            FlutterError(
              code: "DECODE_FAILED",
              message: "Failed to decode GlanceSnapshot v1 JSON: \(error.localizedDescription)",
              details: nil
            )
          )
        }

      case "setPreferences":
        let args = call.arguments as? [String: Any] ?? [:]
        self.applyPreferences(from: args)
        self.refreshAllViews()
        result(true)

      case "clearSnapshot":
        self.viewModel.snapshot = nil
        self.viewModel.now = Date()
        self.viewModel.finishRefreshFeedback()
        self.stopRefreshTimer()
        self.refreshAllViews()
        result(true)

      case "dispose":
        self.teardownStatusItem()
        result(true)

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func applyPreferences(from args: [String: Any]) {
    if let showLiveTitle = args["showLiveTitle"] as? Bool {
      viewModel.showLiveTitle = showLiveTitle
    }
    if let isDark = args["isDark"] as? Bool {
      viewModel.isDark = isDark
    }
    if let liquidGlassEnabled = args["liquidGlassEnabled"] as? Bool {
      viewModel.liquidGlassEnabled = liquidGlassEnabled
    }
  }

  // MARK: - NSStatusItem Lifecycle

  private func ensureStatusItemCreated() {
    if statusItem != nil {
      return
    }

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let button = item.button {
      button.image = Self.loadTemplateStatusIcon()
      button.imagePosition = .imageOnly
      button.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
      button.target = self
      button.action = #selector(handleStatusItemClick(_:))
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
      button.toolTip = "CourseLens"
    }
    self.statusItem = item
  }

  private func teardownStatusItem() {
    stopRefreshTimer()
    closePopover()
    removeGlobalClickMonitor()
    if let item = statusItem {
      NSStatusBar.system.removeStatusItem(item)
      statusItem = nil
    }
    popover = nil
    popoverViewController = nil
  }

  private static func loadTemplateStatusIcon() -> NSImage? {
    let candidateURLs: [URL?] = [
      Bundle.main.url(forResource: "tray_icon", withExtension: "png"),
      Bundle.main.privateFrameworksURL?
        .appendingPathComponent("App.framework/Resources/flutter_assets/assets/brand/tray_icon.png"),
      Bundle(identifier: "io.flutter.flutter.app")?
        .url(forResource: "tray_icon", withExtension: "png", subdirectory: "flutter_assets/assets/brand"),
      Bundle.main.resourceURL?
        .appendingPathComponent("flutter_assets/assets/brand/tray_icon.png"),
    ]

    for url in candidateURLs.compactMap({ $0 }) {
      if FileManager.default.fileExists(atPath: url.path),
         let image = NSImage(contentsOf: url) {
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
      }
    }

    if let fallback = NSImage(systemSymbolName: "calendar", accessibilityDescription: "CourseLens") {
      fallback.isTemplate = true
      return fallback
    }
    return nil
  }

  // MARK: - Live Timer & Title Refresh

  private func startRefreshTimerIfNeeded() {
    if refreshTimer != nil {
      return
    }
    let timer = Timer(timeInterval: 30.0, repeats: true) { [weak self] _ in
      self?.handleTimerTick()
    }
    timer.tolerance = 2.0
    RunLoop.main.add(timer, forMode: .common)
    refreshTimer = timer
  }

  private func stopRefreshTimer() {
    refreshTimer?.invalidate()
    refreshTimer = nil
  }

  private func handleTimerTick() {
    viewModel.now = Date()
    refreshStatusItemTitle()
  }

  private func refreshAllViews() {
    refreshStatusItemTitle()
    syncPopoverAppearanceAndGlass()
  }

  private func refreshStatusItemTitle() {
    guard let button = statusItem?.button else { return }
    let title = viewModel.computedMenuBarTitle()
    if title.isEmpty {
      button.title = ""
      button.imagePosition = .imageOnly
    } else {
      button.title = title
      button.imagePosition = .imageLeading
    }
  }

  // MARK: - Click Handling (Left -> Popover, Right -> NSMenu)

  @objc private func handleStatusItemClick(_ sender: Any?) {
    guard let event = NSApp.currentEvent else {
      togglePopover()
      return
    }

    let isRightClick = event.type == .rightMouseUp
      || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

    if isRightClick {
      showContextMenu()
    } else {
      togglePopover()
    }
  }

  private func showContextMenu() {
    closePopover()
    guard let statusItem, let button = statusItem.button else { return }

    let menu = NSMenu()
    menu.delegate = self

    let openItem = NSMenuItem(
      title: "打开 CourseLens",
      action: #selector(handleMenuOpenMainWindow(_:)),
      keyEquivalent: ""
    )
    openItem.target = self
    menu.addItem(openItem)

    let toggleTitleItem = NSMenuItem(
      title: "菜单栏显示下节课文字",
      action: #selector(handleMenuToggleLiveTitle(_:)),
      keyEquivalent: ""
    )
    toggleTitleItem.target = self
    toggleTitleItem.state = viewModel.showLiveTitle ? .on : .off
    menu.addItem(toggleTitleItem)

    menu.addItem(.separator())

    let quitItem = NSMenuItem(
      title: "彻底退出 CourseLens",
      action: #selector(handleMenuQuit(_:)),
      keyEquivalent: ""
    )
    quitItem.target = self
    menu.addItem(quitItem)

    statusItem.menu = menu
    button.performClick(nil)
  }

  func menuDidClose(_ menu: NSMenu) {
    statusItem?.menu = nil
  }

  @objc private func handleMenuOpenMainWindow(_ sender: Any?) {
    openWindow(tab: "schedule")
  }

  @objc private func handleMenuToggleLiveTitle(_ sender: Any?) {
    toggleShowLiveTitle()
  }

  @objc private func handleMenuQuit(_ sender: Any?) {
    requestQuit()
  }

  // MARK: - Popover Lifecycle

  private func ensurePopoverCreated() -> NSPopover {
    if let existing = popover {
      return existing
    }

    let actions = MenuBarPopoverActions(
      onOpenWindow: { [weak self] tab in
        self?.openWindow(tab: tab)
      },
      onRefresh: { [weak self] in
        self?.requestRefresh()
      },
      onToggleLiveTitle: { [weak self] in
        self?.toggleShowLiveTitle()
      },
      onQuit: { [weak self] in
        self?.requestQuit()
      }
    )

    let hostController = MenuBarPopoverHostViewController(
      viewModel: viewModel,
      actions: actions
    )
    self.popoverViewController = hostController

    let pop = NSPopover()
    pop.contentSize = MenuBarPopoverHostViewController.popoverSize
    pop.behavior = .transient
    pop.animates = true
    pop.delegate = self
    pop.contentViewController = hostController
    self.popover = pop

    syncPopoverAppearanceAndGlass()
    return pop
  }

  private func togglePopover() {
    if let popover, popover.isShown {
      closePopover()
      return
    }
    showPopover()
  }

  private func showPopover() {
    guard let button = statusItem?.button else { return }

    viewModel.now = Date()
    refreshStatusItemTitle()

    let pop = ensurePopoverCreated()
    syncPopoverAppearanceAndGlass()

    pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    pop.contentViewController?.view.window?.makeKey()
    installGlobalClickMonitor()
  }

  private func closePopover() {
    removeGlobalClickMonitor()
    if let popover, popover.isShown {
      popover.performClose(nil)
    }
  }

  private func syncPopoverAppearanceAndGlass() {
    let appearance = MainFlutterWindow.resolvedAppearance(isDark: viewModel.isDark)
    popover?.appearance = appearance
    popoverViewController?.updateBackdrop(
      liquidGlassEnabled: viewModel.liquidGlassEnabled,
      appearance: appearance
    )
  }

  func popoverDidClose(_ notification: Notification) {
    removeGlobalClickMonitor()
  }

  private func installGlobalClickMonitor() {
    removeGlobalClickMonitor()
    globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] _ in
      self?.closePopover()
    }
  }

  private func removeGlobalClickMonitor() {
    if let monitor = globalClickMonitor {
      NSEvent.removeMonitor(monitor)
      globalClickMonitor = nil
    }
  }

  // MARK: - Swift -> Dart Callbacks

  private func openWindow(tab: String) {
    closePopover()
    if #available(macOS 14.0, *) {
      NSApp.activate()
    } else {
      NSApp.activate(ignoringOtherApps: true)
    }
    channel.invokeMethod("onOpenWindow", arguments: ["tab": tab])
  }

  private func requestRefresh() {
    viewModel.triggerRefreshFeedback()
    channel.invokeMethod("onRefreshRequested", arguments: nil)
  }

  private func toggleShowLiveTitle() {
    let nextValue = !viewModel.showLiveTitle
    viewModel.showLiveTitle = nextValue
    refreshStatusItemTitle()
    channel.invokeMethod("onToggleShowLiveTitle", arguments: ["enabled": nextValue])
  }

  private func requestQuit() {
    closePopover()
    channel.invokeMethod("onQuitRequested", arguments: nil)
  }

  private func runOnMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }
}

// MARK: - Liquid Glass + VisualEffect Popover Host Controller

private struct MenuBarPopoverActions {
  let onOpenWindow: (String) -> Void
  let onRefresh: () -> Void
  let onToggleLiveTitle: () -> Void
  let onQuit: () -> Void
}

private final class MenuBarPopoverHostViewController: NSViewController {
  static let popoverSize = NSSize(width: 332, height: 440)

  private let viewModel: MenuBarPopoverViewModel
  private let actions: MenuBarPopoverActions
  private lazy var hostingView: NSHostingView<MenuBarPopoverRootView> = {
    let view = NSHostingView(
      rootView: MenuBarPopoverRootView(viewModel: viewModel, actions: actions)
    )
    view.autoresizingMask = [.width, .height]
    return view
  }()

  private var backdropContainer: NSView?
  private var usingNativeGlass: Bool?

  init(viewModel: MenuBarPopoverViewModel, actions: MenuBarPopoverActions) {
    self.viewModel = viewModel
    self.actions = actions
    super.init(nibName: nil, bundle: nil)
    self.preferredContentSize = Self.popoverSize
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    let root = NSView(frame: NSRect(origin: .zero, size: Self.popoverSize))
    root.autoresizingMask = [.width, .height]
    self.view = root
    updateBackdrop(
      liquidGlassEnabled: viewModel.liquidGlassEnabled,
      appearance: MainFlutterWindow.resolvedAppearance(isDark: viewModel.isDark)
    )
  }

  func updateBackdrop(liquidGlassEnabled: Bool, appearance: NSAppearance?) {
    guard isViewLoaded else { return }

    let shouldUseGlass = Self.canUseNativeGlass && liquidGlassEnabled
    if usingNativeGlass != shouldUseGlass || backdropContainer == nil {
      rebuildBackdrop(useNativeGlass: shouldUseGlass, appearance: appearance)
    } else {
      backdropContainer?.appearance = appearance
      self.view.appearance = appearance
    }
  }

  private static var canUseNativeGlass: Bool {
    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        return true
      }
    #endif
    return false
  }

  private func rebuildBackdrop(useNativeGlass: Bool, appearance: NSAppearance?) {
    hostingView.removeFromSuperview()
    backdropContainer?.removeFromSuperview()
    backdropContainer = nil

    self.view.appearance = appearance

    #if compiler(>=6.2)
      if #available(macOS 26.0, *), useNativeGlass {
        let glassView = NSGlassEffectView(frame: self.view.bounds)
        glassView.autoresizingMask = [.width, .height]
        glassView.style = .regular
        glassView.cornerRadius = 14
        glassView.appearance = appearance

        hostingView.frame = glassView.bounds
        glassView.contentView = hostingView

        self.view.addSubview(glassView)
        self.backdropContainer = glassView
        self.usingNativeGlass = true
        return
      }
    #endif

    let effectView = NSVisualEffectView(frame: self.view.bounds)
    effectView.autoresizingMask = [.width, .height]
    effectView.material = .popover
    effectView.blendingMode = .behindWindow
    effectView.state = .active
    effectView.appearance = appearance

    hostingView.frame = effectView.bounds
    effectView.addSubview(hostingView)

    self.view.addSubview(effectView)
    self.backdropContainer = effectView
    self.usingNativeGlass = false
  }
}

// MARK: - SwiftUI Popover Content

private struct MenuBarPopoverRootView: View {
  @ObservedObject var viewModel: MenuBarPopoverViewModel
  let actions: MenuBarPopoverActions

  var body: some View {
    VStack(spacing: 0) {
      headerSection
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)

      if let grab = viewModel.snapshot?.grabStatus, grab.running {
        grabRunningBanner(grab: grab)
          .padding(.horizontal, 14)
          .padding(.bottom, 8)
      }

      heroCardSection
        .padding(.horizontal, 14)
        .padding(.bottom, 10)

      if let section = viewModel.timelineSection {
        timelineListSection(section: section)
      } else {
        Spacer(minLength: 0)
      }

      if let examSummary = viewModel.nearestUpcomingExam {
        examStrip(summary: examSummary)
          .padding(.horizontal, 14)
          .padding(.top, 8)
          .padding(.bottom, 10)
      }

      Divider()
        .opacity(viewModel.isDark ? 0.25 : 0.45)

      footerToolbar
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
    .frame(
      width: MenuBarPopoverHostViewController.popoverSize.width,
      height: MenuBarPopoverHostViewController.popoverSize.height
    )
    .preferredColorScheme(viewModel.isDark ? .dark : .light)
  }

  // MARK: Header

  private var headerSection: some View {
    HStack(alignment: .center, spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(viewModel.headerDateText)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)

          if let weekBadge = viewModel.teachingWeekBadge {
            Text(weekBadge)
              .font(.system(size: 10.5, weight: .medium))
              .foregroundColor(.accentColor)
              .padding(.horizontal, 6)
              .padding(.vertical, 1.5)
              .background(
                Capsule()
                  .fill(Color.accentColor.opacity(viewModel.isDark ? 0.22 : 0.13))
              )
          }
        }

        Text(viewModel.subtitleText)
          .font(.system(size: 11))
          .foregroundColor(.secondary)
          .lineLimit(1)
          .truncationMode(.tail)
      }

      Spacer(minLength: 4)

      HoverIconButton(
        systemName: "arrow.clockwise",
        tooltip: "同步刷新课表",
        isSpinning: viewModel.isRefreshing,
        isDark: viewModel.isDark,
        action: actions.onRefresh
      )
    }
  }

  // MARK: Grab Running Banner

  private func grabRunningBanner(grab: GlanceGrabStatus) -> some View {
    let accent = Color(red: 0.710, green: 0.420, blue: 0.078) // Ochre (#B56B14)
    return Button(action: { actions.onOpenWindow("grab") }) {
      HStack(spacing: 8) {
        Image(systemName: "bolt.fill")
          .font(.system(size: 11, weight: .bold))
          .foregroundColor(accent)
          .frame(width: 20, height: 20)
          .background(Circle().fill(accent.opacity(0.18)))

        VStack(alignment: .leading, spacing: 1) {
          Text(grab.activeCount > 0 ? "抢课队列运行中（\(grab.activeCount) 门）" : "抢课队列运行中")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.primary)
            .lineLimit(1)

          if !grab.summary.isEmpty {
            Text(grab.summary)
              .font(.system(size: 10.5))
              .foregroundColor(.secondary)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }

        Spacer(minLength: 4)

        Image(systemName: "chevron.right")
          .font(.system(size: 10, weight: .semibold))
          .foregroundColor(.secondary)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(accent.opacity(viewModel.isDark ? 0.16 : 0.12))
          .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
              .strokeBorder(accent.opacity(0.32), lineWidth: 0.75)
          )
      )
    }
    .buttonStyle(.plain)
  }

  // MARK: Hero Pulse Card

  @ViewBuilder
  private var heroCardSection: some View {
    switch viewModel.heroState {
    case let .ongoing(course, remainingMinutes, progress):
      let accent = MenuBarPopoverViewModel.courseAccentColor(for: course.colorIndex)
      Button(action: { actions.onOpenWindow("schedule") }) {
        VStack(alignment: .leading, spacing: 7) {
          HStack(spacing: 6) {
            Circle()
              .fill(accent)
              .frame(width: 7, height: 7)

            Text("正在上课")
              .font(.system(size: 11, weight: .semibold))
              .foregroundColor(accent)

            Spacer(minLength: 4)

            Text("剩 \(remainingMinutes) 分钟")
              .font(.system(size: 12, weight: .semibold).monospacedDigit())
              .foregroundColor(.primary)
          }

          Text(course.name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.primary)
            .lineLimit(1)
            .truncationMode(.tail)

          HStack(spacing: 8) {
            Label("\(course.startClock)–\(course.endClock)", systemImage: "clock")
              .font(.system(size: 11).monospacedDigit())
              .foregroundColor(.secondary)

            if !course.location.isEmpty {
              Label(course.location, systemImage: "mappin.and.ellipse")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            }
          }

          GeometryReader { geo in
            ZStack(alignment: .leading) {
              Capsule()
                .fill(Color.primary.opacity(viewModel.isDark ? 0.14 : 0.10))
              Capsule()
                .fill(accent)
                .frame(width: max(4, geo.size.width * CGFloat(max(0, min(1, progress)))))
            }
          }
          .frame(height: 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassCardBackground(accent: accent))
      }
      .buttonStyle(.plain)

    case let .upcoming(course, startsInMinutes):
      let accent = MenuBarPopoverViewModel.courseAccentColor(for: course.colorIndex)
      Button(action: { actions.onOpenWindow("schedule") }) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            Text("下一节")
              .font(.system(size: 10.5, weight: .semibold))
              .foregroundColor(accent)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Capsule().fill(accent.opacity(viewModel.isDark ? 0.22 : 0.13)))

            Text(course.periodBadgeText)
              .font(.system(size: 10.5))
              .foregroundColor(.secondary)

            Spacer(minLength: 4)

            Text(Self.formatStartsIn(minutes: startsInMinutes))
              .font(.system(size: 12, weight: .semibold).monospacedDigit())
              .foregroundColor(accent)
          }

          Text(course.name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.primary)
            .lineLimit(1)
            .truncationMode(.tail)

          HStack(spacing: 10) {
            Label("\(course.startClock)–\(course.endClock)", systemImage: "clock")
              .font(.system(size: 11.5).monospacedDigit())
              .foregroundColor(.secondary)

            if !course.location.isEmpty {
              Label(course.location, systemImage: "mappin.and.ellipse")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            }
          }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassCardBackground(accent: accent))
      }
      .buttonStyle(.plain)

    case let .finishedToday(completedCount, tomorrowCount):
      let accent = Color(red: 0.118, green: 0.478, blue: 0.337) // Jade (#1E7A56)
      Button(action: { actions.onOpenWindow("schedule") }) {
        HStack(spacing: 10) {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 22))
            .foregroundColor(accent)

          VStack(alignment: .leading, spacing: 2) {
            Text("今日课程已结束")
              .font(.system(size: 13.5, weight: .semibold))
              .foregroundColor(.primary)

            Text(
              tomorrowCount > 0
                ? "已完成 \(completedCount) 节 · 明日有 \(tomorrowCount) 节课"
                : "今日已完成 \(completedCount) 节 · 明日无课"
            )
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .lineLimit(1)
          }

          Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassCardBackground(accent: nil))
      }
      .buttonStyle(.plain)

    case let .noClassesToday(inTerm, tomorrowCount):
      let accent = Color(red: 0.173, green: 0.322, blue: 0.710) // Optical Cobalt (#2C52B5)
      Button(action: { actions.onOpenWindow("schedule") }) {
        HStack(spacing: 10) {
          Image(systemName: inTerm ? "sun.max.fill" : "calendar")
            .font(.system(size: 21))
            .foregroundColor(accent)

          VStack(alignment: .leading, spacing: 2) {
            Text(inTerm ? "今日无课" : "当前非教学周")
              .font(.system(size: 13.5, weight: .semibold))
              .foregroundColor(.primary)

            Text(
              tomorrowCount > 0
                ? "明日有 \(tomorrowCount) 节课，下方可提前预览"
                : "享受自由安排的一天"
            )
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .lineLimit(1)
          }

          Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glassCardBackground(accent: nil))
      }
      .buttonStyle(.plain)

    case .empty:
      VStack(spacing: 10) {
        Image(systemName: "calendar.badge.clock")
          .font(.system(size: 28, weight: .light))
          .foregroundColor(.secondary)

        VStack(spacing: 3) {
          Text("尚未同步课表")
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundColor(.primary)

          Text("打开 CourseLens 登录或体验演示课表后，这里将实时显示上课进度与考试倒计时")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }

        Button(action: { actions.onOpenWindow("schedule") }) {
          Text("打开 CourseLens")
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.accentColor))
        }
        .buttonStyle(.plain)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 20)
      .frame(maxWidth: .infinity)
      .background(glassCardBackground(accent: nil))
    }
  }

  // MARK: Timeline List

  private func timelineListSection(section: MenuBarTimelineSection) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(section.title)
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(.secondary)

        Spacer(minLength: 4)

        Text(section.trailingBadge)
          .font(.system(size: 10.5).monospacedDigit())
          .foregroundColor(.secondary)
      }
      .padding(.horizontal, 16)

      if section.classes.isEmpty {
        HStack(spacing: 8) {
          Image(systemName: "moon.stars")
            .font(.system(size: 13))
            .foregroundColor(.secondary)
          Text("近期暂无排课安排")
            .font(.system(size: 11.5))
            .foregroundColor(.secondary)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(glassCardBackground(accent: nil))
        .padding(.horizontal, 14)
        Spacer(minLength: 0)
      } else {
        ScrollView(.vertical, showsIndicators: false) {
          VStack(spacing: 5) {
            ForEach(section.classes) { cls in
              TimelineClassRow(
                course: cls,
                phase: viewModel.phase(for: cls, isToday: section.isToday),
                isDark: viewModel.isDark,
                onTap: { actions.onOpenWindow("schedule") }
              )
            }
          }
          .padding(.horizontal, 14)
          .padding(.bottom, 4)
        }
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
  }

  // MARK: Nearest Upcoming Exam Strip

  private static let embeddedDateRegex = try? NSRegularExpression(
    pattern: "(\\d{4})[-/.年](\\d{1,2})[-/.月](\\d{1,2})(?!\\d)"
  )

  private static func examTimeTextContainsDate(_ timeText: String, date: String) -> Bool {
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
    let matches = regex.matches(
      in: timeText,
      range: NSRange(location: 0, length: nsTime.length)
    )
    for match in matches where match.numberOfRanges == 4 {
      let year = Int(nsTime.substring(with: match.range(at: 1)))
      let month = Int(nsTime.substring(with: match.range(at: 2)))
      let day = Int(nsTime.substring(with: match.range(at: 3)))
      if year == targetYear && month == targetMonth && day == targetDay {
        return true
      }
    }
    return false
  }

  private func examStrip(summary: MenuBarUpcomingExamSummary) -> some View {
    let accent: Color = {
      if summary.daysLeft <= 3 {
        return Color(red: 0.769, green: 0.227, blue: 0.227) // Cinnabar (#C43A3A)
      } else if summary.daysLeft <= 14 {
        return Color(red: 0.710, green: 0.420, blue: 0.078) // Ochre (#B56B14)
      } else {
        return Color(red: 0.173, green: 0.322, blue: 0.710) // Optical Cobalt (#2C52B5)
      }
    }()

    let trimmedDate = summary.exam.date.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedTime = summary.exam.timeText.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedSeat = summary.exam.seat.trimmingCharacters(in: .whitespacesAndNewlines)
    let includeDate =
      !trimmedDate.isEmpty && !Self.examTimeTextContainsDate(trimmedTime, date: trimmedDate)

    let detailParts: [String] = [
      includeDate ? trimmedDate : "",
      trimmedTime,
      summary.exam.location,
      trimmedSeat.isEmpty ? "" : "座 \(trimmedSeat)",
    ]
    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    .filter { !$0.isEmpty }

    return Button(action: { actions.onOpenWindow("exams") }) {
      HStack(spacing: 8) {
        Image(systemName: "graduationcap.fill")
          .font(.system(size: 12))
          .foregroundColor(accent)
          .frame(width: 24, height: 24)
          .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
              .fill(accent.opacity(viewModel.isDark ? 0.20 : 0.13))
          )

        VStack(alignment: .leading, spacing: 1.5) {
          Text(summary.exam.name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.primary)
            .lineLimit(1)
            .truncationMode(.tail)

          if !detailParts.isEmpty {
            Text(detailParts.joined(separator: " · "))
              .font(.system(size: 10.5).monospacedDigit())
              .foregroundColor(.secondary)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }

        Spacer(minLength: 4)

        Text(summary.daysBadgeText)
          .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
          .foregroundColor(accent)
          .padding(.horizontal, 7)
          .padding(.vertical, 2.5)
          .background(Capsule().fill(accent.opacity(viewModel.isDark ? 0.20 : 0.13)))

        Image(systemName: "chevron.right")
          .font(.system(size: 9.5, weight: .semibold))
          .foregroundColor(.secondary)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
          .fill(
            viewModel.isDark
              ? Color.white.opacity(0.06)
              : Color.black.opacity(0.035)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
              .strokeBorder(accent.opacity(0.28), lineWidth: 0.75)
          )
      )
    }
    .buttonStyle(.plain)
  }

  // MARK: Footer Toolbar

  private var footerToolbar: some View {
    HStack(spacing: 6) {
      FooterPillButton(
        title: "打开主窗口",
        systemName: "macwindow",
        isDark: viewModel.isDark,
        action: { actions.onOpenWindow("schedule") }
      )

      Spacer(minLength: 4)

      HoverIconButton(
        systemName: "menubar.rectangle",
        tooltip: viewModel.showLiveTitle
          ? "隐藏菜单栏下节课文字"
          : "在菜单栏显示下节课文字",
        isActive: viewModel.showLiveTitle,
        isDark: viewModel.isDark,
        action: actions.onToggleLiveTitle
      )

      HoverIconButton(
        systemName: "gearshape",
        tooltip: "设置",
        isDark: viewModel.isDark,
        action: { actions.onOpenWindow("settings") }
      )

      HoverIconButton(
        systemName: "power",
        tooltip: "彻底退出 CourseLens",
        isDestructive: true,
        isDark: viewModel.isDark,
        action: actions.onQuit
      )
    }
  }

  // MARK: Styling Helpers

  private func glassCardBackground(accent: Color?) -> some View {
    let baseFill: Color = viewModel.isDark
      ? Color.white.opacity(0.075)
      : Color.white.opacity(0.55)
    let borderStroke: Color = {
      if let accent {
        return accent.opacity(viewModel.isDark ? 0.36 : 0.28)
      }
      return viewModel.isDark
        ? Color.white.opacity(0.12)
        : Color.black.opacity(0.08)
    }()

    return RoundedRectangle(cornerRadius: 13, style: .continuous)
      .fill(baseFill)
      .overlay(
        RoundedRectangle(cornerRadius: 13, style: .continuous)
          .strokeBorder(borderStroke, lineWidth: 0.75)
      )
  }

  private static func formatStartsIn(minutes: Int) -> String {
    if minutes < 60 {
      return "\(minutes) 分钟后"
    }
    let hours = minutes / 60
    let rem = minutes % 60
    if rem == 0 {
      return "\(hours) 小时后"
    }
    return "\(hours)h \(rem)m 后"
  }
}

// MARK: - Subcomponents

private struct TimelineClassRow: View {
  let course: GlanceClass
  let phase: TimelineClassPhase
  let isDark: Bool
  let onTap: () -> Void

  @State private var isHovering = false

  var body: some View {
    let accent = MenuBarPopoverViewModel.courseAccentColor(for: course.colorIndex)
    let isOngoing = phase == .ongoing
    let isCompleted = phase == .completed

    Button(action: onTap) {
      HStack(spacing: 9) {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
          .fill(isCompleted ? accent.opacity(0.45) : accent)
          .frame(width: 3, height: 28)

        VStack(alignment: .trailing, spacing: 1) {
          Text(course.startClock)
            .font(.system(size: 11.5, weight: isOngoing ? .semibold : .medium).monospacedDigit())
            .foregroundColor(.primary)
          Text(course.endClock)
            .font(.system(size: 9.5).monospacedDigit())
            .foregroundColor(.secondary)
        }
        .frame(width: 36, alignment: .trailing)

        VStack(alignment: .leading, spacing: 1.5) {
          Text(course.name)
            .font(.system(size: 12, weight: isOngoing ? .semibold : .medium))
            .foregroundColor(.primary)
            .lineLimit(1)
            .truncationMode(.tail)

          HStack(spacing: 5) {
            if !course.location.isEmpty {
              Text(course.location)
                .lineLimit(1)
                .truncationMode(.tail)
            }
            Text(course.periodBadgeText)
              .lineLimit(1)
          }
          .font(.system(size: 10.5))
          .foregroundColor(.secondary)
        }

        Spacer(minLength: 4)

        if isOngoing {
          Text("上课中")
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(accent.opacity(isDark ? 0.22 : 0.14)))
        } else if isCompleted {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 12))
            .foregroundColor(.secondary.opacity(0.75))
        }
      }
      .padding(.horizontal, 9)
      .padding(.vertical, 6.5)
      .background(rowBackground(accent: accent, isOngoing: isOngoing))
      .opacity(isCompleted ? 0.48 : 1.0)
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovering = hovering
    }
  }

  private func rowBackground(accent: Color, isOngoing: Bool) -> some View {
    let fill: Color
    if isOngoing {
      fill = accent.opacity(isDark ? 0.16 : 0.11)
    } else if isHovering {
      fill = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.05)
    } else {
      fill = isDark ? Color.white.opacity(0.04) : Color.white.opacity(0.35)
    }

    let stroke: Color = isOngoing
      ? accent.opacity(0.38)
      : (isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.05))

    return RoundedRectangle(cornerRadius: 10, style: .continuous)
      .fill(fill)
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(stroke, lineWidth: 0.6)
      )
  }
}

private struct FooterPillButton: View {
  let title: String
  let systemName: String
  let isDark: Bool
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        Image(systemName: systemName)
          .font(.system(size: 11.5, weight: .medium))
        Text(title)
          .font(.system(size: 11.5, weight: .medium))
      }
      .foregroundColor(.primary)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(
        Capsule()
          .fill(
            isHovering
              ? (isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.09))
              : (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.045))
          )
      )
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      isHovering = hovering
    }
  }
}

private struct HoverIconButton: View {
  let systemName: String
  let tooltip: String
  var isActive: Bool = false
  var isDestructive: Bool = false
  var isSpinning: Bool = false
  let isDark: Bool
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 12, weight: .medium))
        .foregroundColor(iconForeground)
        .rotationEffect(.degrees(isSpinning ? 360 : 0))
        .animation(
          isSpinning
            ? .linear(duration: 0.7).repeatForever(autoreverses: false)
            : .default,
          value: isSpinning
        )
        .frame(width: 26, height: 26)
        .background(
          Circle()
            .fill(circleBackground)
        )
    }
    .buttonStyle(.plain)
    .help(tooltip)
    .onHover { hovering in
      isHovering = hovering
    }
  }

  private var iconForeground: Color {
    if isDestructive && isHovering {
      return Color(red: 0.769, green: 0.227, blue: 0.227)
    }
    if isActive {
      return .accentColor
    }
    return isHovering ? .primary : .secondary
  }

  private var circleBackground: Color {
    if isDestructive && isHovering {
      return Color(red: 0.769, green: 0.227, blue: 0.227).opacity(isDark ? 0.22 : 0.14)
    }
    if isActive {
      return Color.accentColor.opacity(isHovering ? (isDark ? 0.28 : 0.20) : (isDark ? 0.20 : 0.13))
    }
    if isHovering {
      return isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.07)
    }
    return Color.clear
  }
}
