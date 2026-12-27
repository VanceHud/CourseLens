/// CourseLens 全局源码功能开关（纯 Dart，供 Flutter App 与原生 CLI 共同读取）。
abstract final class CourseLensFeatures {
  /// 抢课功能总开关（默认关闭）。
  ///
  /// 控制范围：
  /// - Flutter App：底栏/侧栏「抢课」页、选课页「加入抢课/满员捡漏」、选课沙盘转抢课、
  ///   AI 助手 `propose_enqueue_grab`、云端任务中心抢课区、设置页抢课灵动岛与 Webhook 选项；
  /// - 原生 CLI：`worker grab` 命令族与 `worker tasks` 下的 `grab:*` 任务；
  /// - 不影响普通单次手动选课/退课。
  ///
  /// 开启方式（二选一）：
  /// 1. 直接将下方 `defaultValue` 改为 `true`；
  /// 2. 构建、运行或测试时传入 `--dart-define=ENABLE_GRAB_COURSE=true`。
  static const bool grabCourseEnabled = bool.fromEnvironment(
    'ENABLE_GRAB_COURSE',
    defaultValue: false,
  );
}
