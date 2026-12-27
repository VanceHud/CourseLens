import SwiftUI
import WidgetKit

/// Entry point for the CourseLens iOS WidgetKit & Live Activities Extension.
@main
struct CourseLensWidgetsBundle: WidgetBundle {
  var body: some Widget {
    NextClassWidget()
    TodayScheduleWidget()
    WeekGridWidget()
    ExamCountdownWidget()
    #if canImport(ActivityKit)
      CourseScheduleLiveActivity()
      CourseGrabLiveActivity()
    #endif
  }
}
