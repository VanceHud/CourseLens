import AppIntents
import Foundation

// MARK: - Interactive Live Activity Intent (Compiled in BOTH Runner & CourseLensWidgets)

#if canImport(ActivityKit)
  @available(iOS 17.0, *)
  struct AdvanceClassLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "切换到下一节课程"
    static var description = IntentDescription(
      "在锁屏或灵动岛中直接预览今日下一节课程，无需解锁或打开 CourseLens。"
    )
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
      await CourseLiveActivityController.advanceCourseActivity()
      return .result()
    }
  }
#endif

// MARK: - Shortcuts & Automation Intents (Compiled in Host App Runner Only)

#if !COURSELENS_WIDGET_EXTENSION

  @available(iOS 16.0, *)
  struct StartCourseLiveActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "启动今日课表灵动岛"
    static var description = IntentDescription(
      "读取 CourseLens 本地课表缓存并开启或刷新今日课表灵动岛（支持快捷指令每日定时自动化，零服务器零推送）。"
    )
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
      #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
          let outcome = await CourseLiveActivityController.startOrUpdateCourse(snapshotJson: nil)
          return .result(dialog: IntentDialog("\(outcome.dialogText)"))
        }
      #endif
      return .result(dialog: IntentDialog("课表灵动岛需要 iOS 16.2 及以上系统。"))
    }
  }

  @available(iOS 16.0, *)
  struct EndCourseLiveActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "关闭课表灵动岛"
    static var description = IntentDescription("立即结束当前运行中的 CourseLens 课表灵动岛实时活动。")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
      #if canImport(ActivityKit)
        if #available(iOS 16.2, *) {
          let hadActive = CourseLiveActivityController.isCourseActivityActive()
          await CourseLiveActivityController.endCourseActivities()
          let message = hadActive ? "已关闭 CourseLens 课表灵动岛。" : "当前没有运行中的课表灵动岛。"
          return .result(dialog: IntentDialog("\(message)"))
        }
      #endif
      return .result(dialog: IntentDialog("课表灵动岛需要 iOS 16.2 及以上系统。"))
    }
  }

  @available(iOS 16.0, *)
  struct GetNextCourseIntent: AppIntent {
    static var title: LocalizedStringResource = "查询下一节课"
    static var description = IntentDescription("查询 CourseLens 当前正在上的课程、下一节课或最近一场考试安排。")
    static var openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
      let snapshot = LiveActivityAppGroupStore.loadSnapshot()
      let summary = LiveActivitySpokenSummaryBuilder.buildNextCourseSummary(
        snapshot: snapshot,
        now: Date()
      )
      return .result(dialog: IntentDialog("\(summary)"))
    }
  }

  @available(iOS 16.0, *)
  struct CourseLensAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
      AppShortcut(
        intent: StartCourseLiveActivityIntent(),
        phrases: [
          "在 \(.applicationName) 启动课表灵动岛",
          "用 \(.applicationName) 启动今日课表灵动岛",
        ],
        shortTitle: "启动今日课表灵动岛",
        systemImageName: "calendar.badge.clock"
      )
      AppShortcut(
        intent: EndCourseLiveActivityIntent(),
        phrases: [
          "在 \(.applicationName) 关闭课表灵动岛",
          "用 \(.applicationName) 结束课表灵动岛",
        ],
        shortTitle: "关闭课表灵动岛",
        systemImageName: "xmark.circle"
      )
      AppShortcut(
        intent: GetNextCourseIntent(),
        phrases: [
          "用 \(.applicationName) 查下一节课",
          "在 \(.applicationName) 查下一节课",
        ],
        shortTitle: "查下一节课",
        systemImageName: "clock.badge.questionmark"
      )
    }

    static var shortcutTileColor: ShortcutTileColor = .blue
  }

#endif
