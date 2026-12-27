import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/schedule/course_reminder_planner.dart';

/// 固定 UTC+8（Asia/Shanghai）时区定义。
///
/// CourseLens 仅面向中国大陆高校课表（自 1991 年起无夏令时，全年固定 UTC+8），
/// 直接构造静态 [tz.Location] 即可替代 `package:timezone/data/latest_all.dart`
///（避免全端打入 ~1.9 MB 的全球历史时区表与启动初始化耗时）。
tz.Location _buildShanghaiLocation() => tz.Location(
      'Asia/Shanghai',
      const <int>[tz.minTime],
      const <int>[0],
      const <tz.TimeZone>[
        tz.TimeZone(
          Duration(hours: 8),
          isDst: false,
          abbreviation: 'CST',
        ),
      ],
    );

/// 五端统一的本地通知调度器（课前提醒上限 60 条 + 抢课结果即时提醒）。
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  late tz.Location _shanghai;

  static const int _courseSlotBaseId = 10000;
  static const int _maxCourseSlots = 60;
  static const int _grabOutcomeId = 20001;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _shanghai = _buildShanghaiLocation();
    tz.setLocalLocation(_shanghai);

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const windowsSettings = WindowsInitializationSettings(
      appName: 'CourseLens',
      appUserModelId: 'dev.courselens.app',
      guid: '81d80172-7c90-4a9b-83b5-4c8d1f3f2c11',
    );

    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
          macOS: darwinSettings,
          windows: windowsSettings,
        ),
      );
    } catch (_) {
      // 在无插件环境的单元测试中静默降级为无操作。
    }
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    await ensureInitialized();
    try {
      if (kIsWeb) return true;
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          final android = _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
          return (await android?.requestNotificationsPermission()) ?? false;
        case TargetPlatform.iOS:
          final ios = _plugin.resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
          return (await ios?.requestPermissions(
                alert: true,
                badge: true,
                sound: true,
              )) ??
              false;
        case TargetPlatform.macOS:
          final macos = _plugin.resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin>();
          return (await macos?.requestPermissions(
                alert: true,
                badge: true,
                sound: true,
              )) ??
              false;
        default:
          return true;
      }
    } catch (_) {
      return false;
    }
  }

  NotificationDetails _defaultDetails() => const NotificationDetails(
        android: AndroidNotificationDetails(
          'courselens_schedule',
          '课前与抢课提醒',
          channelDescription: '上课前提醒与选课队列状态通知',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
        windows: WindowsNotificationDetails(),
      );

  /// 清空旧的课前提醒槽位并重新排布最多 60 条未来提醒（严守 iOS 64 条系统上限）。
  Future<int> syncCourseReminders(List<CourseReminder> reminders) async {
    await ensureInitialized();
    await clearCourseReminders();
    if (reminders.isEmpty) return 0;

    final details = _defaultDetails();
    final capped = reminders.take(_maxCourseSlots).toList(growable: false);
    var scheduledCount = 0;

    for (var index = 0; index < capped.length; index++) {
      final item = capped[index];
      final fireAt = tz.TZDateTime.fromMillisecondsSinceEpoch(
        _shanghai,
        item.fireAtEpochSeconds * 1000,
      );
      if (!fireAt.isAfter(tz.TZDateTime.now(_shanghai))) continue;
      try {
        await _plugin.zonedSchedule(
          id: _courseSlotBaseId + index,
          title: item.title,
          body: item.body,
          scheduledDate: fireAt,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: item.id,
        );
        scheduledCount++;
      } catch (_) {
        // 某条在不支持定时通知的环境（如部分桌面/Web 测试）失败时不中断整体流程。
      }
    }
    return scheduledCount;
  }

  Future<void> clearCourseReminders() async {
    await ensureInitialized();
    for (var index = 0; index < _maxCourseSlots; index++) {
      try {
        await _plugin.cancel(id: _courseSlotBaseId + index);
      } catch (_) {
        break;
      }
    }
  }

  Future<void> notifyGrabOutcome({
    required String title,
    required String body,
  }) async {
    await ensureInitialized();
    try {
      await _plugin.show(
        id: _grabOutcomeId,
        title: title,
        body: body,
        notificationDetails: _defaultDetails(),
      );
    } catch (_) {
      // 忽略测试环境异常
    }
  }
}
