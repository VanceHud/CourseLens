import '../../core/schedule/course_reminder_planner.dart';

/// Web 端轻量通知服务桩实现。
///
/// 浏览器端不依赖原生本地定时通知插件与 `timezone` 时区数据库，避免在 Web
/// 包体积中引入 ~1.9 MB 的全球时区表及无关插件代码。
class NotificationService {
  NotificationService([Object? _]);

  Future<void> ensureInitialized() async {}

  Future<bool> requestPermission() async => true;

  /// 清空旧的课前提醒槽位并重新排布最多 60 条未来提醒（Web 端为空操作）。
  Future<int> syncCourseReminders(List<CourseReminder> reminders) async => 0;

  Future<void> clearCourseReminders() async {}

  Future<void> notifyGrabOutcome({
    required String title,
    required String body,
  }) async {}
}
