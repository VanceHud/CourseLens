import 'dart:convert';

import '../core/courselens_core.dart';
import '../data/http/worker_gateway_models.dart';
import 'cli_args.dart';
import 'cli_worker_calendar.dart';
import 'store/cli_session_record.dart';

/// 单堂课在 `today` 日报中的紧凑视图。
class CliDailyClassView {
  const CliDailyClassView({
    required this.courseName,
    required this.teacher,
    required this.location,
    required this.day,
    required this.startPeriod,
    required this.endPeriod,
    required this.startTime,
    required this.endTime,
    required this.weeksText,
  });

  final String courseName;
  final String teacher;
  final String location;
  final int day;
  final int startPeriod;
  final int endPeriod;
  final String startTime;
  final String endTime;
  final String weeksText;

  String get periodLabel => startPeriod == endPeriod
      ? '第$startPeriod节'
      : '第$startPeriod-$endPeriod节';

  String get timeRange =>
      (startTime.isNotEmpty && endTime.isNotEmpty) ? '$startTime-$endTime' : '';

  Map<String, Object?> toJson() => <String, Object?>{
        'name': courseName,
        'teacher': teacher,
        'location': location,
        'day': day,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'startTime': startTime,
        'endTime': endTime,
        'weeksText': weeksText,
      };
}

/// 考试倒计时条目视图。
class CliExamCountdownView {
  const CliExamCountdownView({
    required this.entry,
    required this.daysUntil,
    required this.countdownText,
  });

  final ExamEntry entry;
  final int? daysUntil;
  final String countdownText;

  Map<String, Object?> toJson() => <String, Object?>{
        'name': entry.name,
        'examName': entry.examName,
        'time': entry.time,
        'examDate': entry.examDate,
        'startTime': entry.startTime,
        'endTime': entry.endTime,
        'campus': entry.campus,
        'location': entry.location,
        'seat': entry.seat,
        'teacher': entry.teacher,
        'termId': entry.termId,
        'daysUntil': daysUntil,
        'countdown': countdownText,
      };
}

/// 课表时间冲突可读描述。
class CliConflictDetail {
  const CliConflictDetail({
    required this.day,
    required this.firstCourse,
    required this.secondCourse,
    required this.startPeriod,
    required this.endPeriod,
    required this.weeks,
  });

  final int day;
  final String firstCourse;
  final String secondCourse;
  final int startPeriod;
  final int endPeriod;
  final List<int> weeks;

  String get summary =>
      '${CliFormatters.weekdayLabel(day)} 第$startPeriod-$endPeriod节：$firstCourse 与 $secondCourse 冲突（第${weeks.join("、")}周）';

  Map<String, Object?> toJson() => <String, Object?>{
        'day': day,
        'weekday': CliFormatters.weekdayLabel(day),
        'firstCourse': firstCourse,
        'secondCourse': secondCourse,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'weeks': weeks,
        'summary': summary,
      };
}

/// 紧凑 Markdown / 结构化 JSON 双模输出格式化器。
class CliFormatters {
  const CliFormatters._();

  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  static String encodeJson(Object? data) => _prettyJson.convert(data);

  static String weekdayLabel(int day) => switch (day) {
        1 => '周一',
        2 => '周二',
        3 => '周三',
        4 => '周四',
        5 => '周五',
        6 => '周六',
        7 => '周日',
        _ => '周$day',
      };

  static String _cell(String text) {
    final cleaned = text
        .replaceAll('\r\n', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('|', r'\|')
        .trim();
    return cleaned.isEmpty ? '-' : cleaned;
  }

  static Map<String, Object?> studentToJson(StudentIdentity identity) =>
      <String, Object?>{
        'name': identity.name,
        'studentId': identity.studentId,
        'department': identity.department,
        'major': identity.major,
        'className': identity.className,
        'grade': identity.grade,
      };

  static String formatVersion({required bool json}) {
    if (json) {
      return encodeJson(<String, Object?>{
        'name': 'courselens',
        'version': CliArgs.cliVersion,
      });
    }
    return 'courselens ${CliArgs.cliVersion}';
  }

  static String formatHelp({
    String? topic,
    required bool json,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) {
    final normalizedTopic =
        (topic ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (normalizedTopic == 'worker calendar' ||
        normalizedTopic.startsWith('worker calendar ')) {
      return _formatWorkerCalendarHelp(topic: topic, json: json);
    }

    if (json) {
      return encodeJson(<String, Object?>{
        'name': 'courselens',
        'version': CliArgs.cliVersion,
        'topic': topic,
        'grabCourseEnabled': grabCourseEnabled,
        'globalFlags': const <String>[
          '--demo',
          '--json',
          '--no-cache',
          '--term <term>',
          '--relay <url>',
          '--worker <name|workerUrl>',
          '--store <auto|keychain|file|env>',
          '--session-file <path>',
          '-h, --help',
          '--version',
        ],
        'commands': <Map<String, String>>[
          const {
            'command': 'whoami / auth status [--offline]',
            'description': '查看存储后端、教务地址、系统类型、学生信息与在线探活状态',
          },
          const {
            'command':
                'auth login --url <baseUrl> --user <id> [--password-stdin | --password-env <VAR>] [--system <auto|ZF|ZF_OLD|QZ|QZ_OLD>]',
            'description': '安全登录教务系统并持久化会话（严禁 --password 明文参数）',
          },
          const {
            'command':
                'auth worker (--url <workerUrl> [--name <alias>] [--api-key-stdin | --api-key-env <VAR>] [--no-verify] | --list | --use <name|url> | --remove <name|url>)',
            'description': '绑定、保存、列出或切换有状态 Cloudflare Worker 会话网关（API Key 鉴权）',
          },
          const {
            'command':
                'auth import-cookie --url <baseUrl> (--cookie <header> | --cookie-stdin | --har <file.har>) [--user <id>] [--system <auto|...>] [--no-verify]',
            'description': '从 Cookie 头或 .har 抓包导入会话并可选在线验证',
          },
          const {
            'command': 'auth logout [--keep-workers]',
            'description': '执行 session.retire() 封口内存 CookieJar 并清理本地会话存储（--keep-workers 保留已存网关）',
          },
          const {
            'command':
                'worker tasks [list | show <taskId> | enable <taskId> [--interval <sec>] | disable <taskId> | run <taskId> [--confirm] | delete <taskId>]',
            'description': '查看云端任务列表、任务详情、独立定时开关（默认全部关闭）与即时执行',
          },
          if (grabCourseEnabled)
            const {
              'command':
                  'worker grab [status | add --course-id <id> [--class-id <jxbId>] [--mode <IMMEDIATE|SCAVENGE|SCHEDULED>] | start [--confirm] | pause | step [--confirm] | clear]',
              'description': '管理云端 Durable Object 无人值守抢课队列与启停（写操作强制 --confirm 门控）',
            },
          const {
            'command':
                'worker push-cookies (--cookie <header> | --cookie-stdin | --har <file.har>) [--url <portalUrl>] [--user <id>] [--system <auto|...>] [--interval <sec>]',
            'description': '向有状态 Worker 动态注入扫码/CAS/SSO 会话 Cookie',
          },
          {
            'command':
                'worker webhook [status | set --url <https://...> [--provider <auto|bark|feishu|dingtalk|wecom|telegram|generic>] [--secret-stdin | --secret-env <VAR>] | test | clear]',
            'description': grabCourseEnabled
                ? '配置云端抢课成功与成绩/考试变动的多通道 Webhook 通知'
                : '配置云端成绩/考试/课表变动的多通道 Webhook 通知',
          },
          const {
            'command':
                'worker monitor [status | set [--grades <on|off>] [--exams <on|off>] [--schedule <on|off>] [--interval <sec>] [--reset-baseline] | check [--kind <all|grades|exams|schedule>]]',
            'description': '查看或配置云端成绩/考试/课表调课定时巡检（默认全部关闭，零干扰懒保活）',
          },
          const {
            'command':
                'worker calendar [status | enable | rotate | sync [--no-alarms | --lead <0..120>] [--include-exams | --no-exams] [--name <title>] | disable]',
            'description':
                '管理云端只读 WebCAL 日历订阅（独立可吊销 feed token、脱敏课表/考试快照同步与一键吊销）',
          },
          const {
            'command': 'today [--date YYYY-MM-DD]',
            'description': '高密度单次聚合日报：教学周、今日/明日课程与近期考试倒计时',
          },
          const {
            'command':
                'schedule [--week <1..30>] [--ics <out.ics>] [--include-exams | --no-exams] [--alarms | --no-alarms] [--lead <0..120>]',
            'description': '查询周课表、实践课与冲突预警，支持导出含考试与 VALARM 提醒的 RFC 5545 .ics 日历',
          },
          const {
            'command': 'grades [--stats]',
            'description': '查询成绩单与加权均分、必修 GPA、分类学分统计',
          },
          const {
            'command': 'exams',
            'description': '查询考试安排、校区考场、座位号与倒计时',
          },
          const {
            'command': 'plan',
            'description': '查询培养方案与学业修读进度树（N105515）',
          },
          const {
            'command':
                'rooms [--campus <id>] [--day <1..7>] [--weeks <spec>] [--sections <spec>]',
            'description': '查询空闲教室（N2155，支持 1-16 或 1,3,5 规格）',
          },
          const {
            'command': 'courses [--query <kw>]',
            'description': '查询全天候已选课程名单（N255010）与可选课程列表',
          },
          const {
            'command':
                'select --course-id <id> [--class-id <jxbId>] [--confirm]',
            'description': '两步确认制选课（不带 --confirm 仅零写包预检并返回退出码 2）',
          },
          const {
            'command': 'drop --course-id <id> [--class-id <jxbId>] [--confirm]',
            'description': '两步确认制退课（不带 --confirm 仅零写包预检并返回退出码 2）',
          },
        ],
        'exitCodes': <String, String>{
          '0': '执行成功',
          '1': '参数错误、未登录/过期、STORAGE_UNAVAILABLE 或网络/业务失败',
          '2': grabCourseEnabled
              ? 'select/drop 或云端抢课干跑预检完成（未传 --confirm，零写网络发包）'
              : 'select/drop 干跑预检完成（未传 --confirm，零写网络发包）',
        },
      });
    }

    final workerTasksListDesc = grabCourseEnabled
        ? '查看云端任务列表（抢课任务 + 默认关闭的成绩/考试巡检与主动心跳）'
        : '查看云端任务列表（默认关闭的成绩/考试/课表巡检与主动心跳）';
    final workerTasksDeleteDesc = grabCourseEnabled
        ? '立即触发单次任务（grab:<id> 必须带 --confirm）或删除抢课任务'
        : '立即触发单次定时检测或重置任务状态';
    final workerGrabSection = grabCourseEnabled
        ? '\n  worker grab [status | add | start | pause | step | clear]\n'
            '                                      管理云端无人值守抢课队列（start/step 未带 --confirm 返回退出码 2）'
        : '';

    return '''
CourseLens Native CLI (v${CliArgs.cliVersion}) — 高校教务命令行与 AI Agent 工具

用法:
  courselens [全局参数] <命令> [子命令参数]

全局参数 (可在任意位置传入):
  --demo                              离线运行内置脱敏演示夹具（无需网络或本地配置）
  --json                              向 stdout 输出纯净 JSON（诊断与错误输出至 stderr）
  --no-cache                          无视会话、HTTP 代理与有状态 Worker 缓存直连教务上游
  --term <term>                       指定学年学期（如 2025-2026-1）
  --relay <url>                       指定无状态 HTTP 转发网关地址
  --worker <name|workerUrl>           指定已保存网关别名或有状态 Cloudflare Worker 地址
  --store <auto|keychain|file|env>    指定会话存储后端（默认 auto）
  --session-file <path>               指定 0600 会话文件路径（启用 file 后端）
  -h, --help                          显示帮助说明
  --version                           显示版本号

身份与会话命令:
  whoami                              auth status 的顶层快捷别名
  auth status [--offline]             查看存储后端、教务地址、系统类型、学籍与会话存活状态
  auth login --url <baseUrl> --user <id> [--password-stdin | --password-env <VAR>] [--system <auto|ZF|ZF_OLD|QZ|QZ_OLD>]
                                      安全登录并保存会话（拒绝 --password 明文参数以防 ps 泄露）
  auth worker --url <workerUrl> [--name <alias>] [--api-key-stdin | --api-key-env <VAR>] [--no-verify]
  auth worker --list | --use <name|url> | --remove <name|url>
                                      保存、查看、切换或移除有状态 Cloudflare Worker 网关与 API Key
  auth import-cookie --url <baseUrl> (--cookie <header> | --cookie-stdin | --har <file.har>) [--user <id>] [--system <auto|...>] [--no-verify]
                                      从 Cookie 或 .har 抓包导入会话
  auth logout [--keep-workers]        调用 session.retire() 封口会话并清理已存凭据（--keep-workers 保留已保存网关）

云端有状态 Worker 网关控制命令:
  worker tasks [list]                 $workerTasksListDesc
  worker tasks show <taskId>          查看单个云端任务详情、指标、变动记录与执行日志
  worker tasks enable <taskId> [--interval <sec>] [--reset-baseline]
  worker tasks disable <taskId>       单独开启或关闭云端任务（关闭时零后台唤醒，不影响懒保活）
  worker tasks run <taskId> [--confirm]
  worker tasks delete <taskId>        $workerTasksDeleteDesc$workerGrabSection
  worker push-cookies (--cookie <hdr> | --cookie-stdin | --har <file.har>) [--url <portalUrl>]
                                      向云端 Durable Object 动态推送扫码/CAS/SSO 登录后的 Cookie
  worker webhook [status | set | test | clear]
                                      配置 Bark/飞书/钉钉/企微/Telegram/通用 JSON 推送通知
  worker monitor [status | set | check]
                                      配置云端成绩/考试/课表调课巡检开关（默认关闭）或手动执行一次巡检
  worker calendar [status | enable | rotate | sync | disable]
                                      管理云端只读 WebCAL 日历订阅与脱敏课表/考试快照同步（运行 `courselens help worker calendar` 查看详情）

只读教务查询命令:
  today [--date YYYY-MM-DD]           单次聚合日报：教学周、今日与明日课表、近期考试倒计时
  schedule [--week <1..30>] [--ics <out.ics>] [--include-exams | --no-exams] [--alarms | --no-alarms] [--lead <0..120>]
                                      周课表、实践课与撞课冲突检测（可选导出含考试与 VALARM 提醒的 RFC 5545 .ics）
  grades [--stats]                    成绩单列表及加权均分 / 必修 GPA / 分类学分汇总
  exams                               考试时间、考场地点、座位号与倒计时
  plan                                学业修读进度与培养方案学分树（N105515）
  rooms [--campus <id>] [--day <1..7>] [--weeks <spec>] [--sections <spec>]
                                      空教室查询（N2155，支持 1-16 或 1,3,5）
  courses [--query <kw>]              已选课程名单（N255010）与可选课程查询

受控写操作命令 (红线 #2 & #3):
  select --course-id <id> [--class-id <jxbId>] [--confirm]
  drop   --course-id <id> [--class-id <jxbId>] [--confirm]
    * 未传 --confirm：零写网络发包，执行冲突与目标预检，打印确认命令并以退出码 2 退出
    * 传入 --confirm：发送单次写请求；若遇 RESULT_UNKNOWN 超时绝不盲目重发，自动只读核实已选名单''';
  }

  static String _formatWorkerCalendarHelp({
    String? topic,
    required bool json,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'name': 'courselens',
        'version': CliArgs.cliVersion,
        'topic': topic ?? 'worker calendar',
        'summary': '管理有状态 Cloudflare Worker 云端只读 WebCAL (.ics) 日历订阅',
        'subcommands': const <Map<String, String>>[
          {
            'command': 'courselens worker calendar status',
            'endpoint': 'GET /v1/calendar/config',
            'description':
                '查看 WebCAL 启用状态、脱敏令牌摘要、快照更新时间、课程/考试条目数、云端考试巡检合并数与 ETag',
          },
          {
            'command': 'courselens worker calendar enable',
            'endpoint': 'POST /v1/calendar/token/rotate',
            'description':
                '启用云端 WebCAL 并签发只读订阅令牌（cl_cal_...），打印 all/classes/exams 三路 webcal:// 与 https:// 地址',
          },
          {
            'command': 'courselens worker calendar rotate',
            'endpoint': 'POST /v1/calendar/token/rotate',
            'description': '轮换只读订阅令牌，旧订阅链接立即失效（HTTP 404）并打印新链接',
          },
          {
            'command':
                'courselens worker calendar sync [--no-alarms | --lead <0..120>] [--include-exams | --no-exams] [--name <title>] [--term <term>]',
            'endpoint': 'PUT /v1/calendar/snapshot',
            'description':
                '通过当前 Worker 会话拉取课表、考试与作息时间，构建脱敏 CalendarSyncPayload 并上传至云端 Durable Object',
          },
          {
            'command': 'courselens worker calendar disable',
            'endpoint': 'DELETE /v1/calendar',
            'description': '吊销订阅令牌并彻底清空云端日历快照（旧链接立即返回 404）',
          },
        ],
        'feedQueryParams': const <String, String>{
          'include': 'all（默认）| classes | exams',
          'alarms': '1（开启 VALARM）| 0（关闭提醒）；未指定时默认遵循快照 defaultAlarmsEnabled',
          'lead': '0..120 课前提醒提前分钟数（默认使用快照 defaultAlarmMinutes）',
        },
        'securityNote':
            '只读 WebCAL 订阅令牌（cl_cal_...）与主 COURSELENS_API_KEY 完全隔离：仅在签发/轮换时明文展示一次，云端仅保存 SHA-256 摘要，无法代理教务或访问学号/密码/Cookie。',
      });
    }

    return '''
CourseLens `worker calendar` — 云端只读 WebCAL (.ics) 日历订阅管理

用法:
  courselens [全局参数] worker calendar <子命令> [选项]

子命令:
  status                              查询订阅开关、脱敏 tokenHint、快照时间、课表/考试计数与 ETag (GET /v1/calendar/config)
  enable                              启用并签发只读 WebCAL 令牌，输出 all/classes/exams 的 webcal:// 与 https:// 订阅链接 (POST /v1/calendar/token/rotate)
  rotate                              轮换只读 WebCAL 令牌，旧链接立即失效并输出新链接 (POST /v1/calendar/token/rotate)
  sync [选项]                         从当前 Worker 会话拉取课表与考试并同步脱敏快照到云端 (PUT /v1/calendar/snapshot)
  disable                             吊销订阅令牌并清空云端日历快照 (DELETE /v1/calendar)

`worker calendar sync` 可选参数:
  --no-alarms                         关闭云端默认提醒（将 defaultAlarmsEnabled 设为 false，默认不生成 VALARM；可用 ?alarms=1 覆盖）
  --alarms                            显式开启默认课前提醒（默认开启，提前 15 分钟）
  --lead <0..120>                     指定默认课前提醒提前分钟数（与 --no-alarms 互斥）
  --include-exams / --no-exams        是否在云端快照中包含当前学期考试（默认包含）
  --name <title>                      自定义日历名称（默认 CourseLens 课表）
  --term <term>                       全局参数：覆盖同步的目标学年学期

订阅链接查询参数 (GET /v1/calendar/<token>.ics):
  ?include=all|classes|exams          过滤综合日历 / 仅课表 / 仅考试
  ?alarms=1|0                         控制是否在订阅流中生成 VALARM 提醒（未指定时遵循快照 defaultAlarmsEnabled）
  ?lead=<0..120>                      覆盖课前提醒分钟数

安全说明:
  - 订阅令牌 (cl_cal_...) 仅在 enable/rotate 时明文显示一次，云端仅存 SHA-256 摘要；
  - 令牌为严格只读低权限凭证，与主 COURSELENS_API_KEY 完全隔离，且快照严禁包含学号/密码/Cookie 等 PII；
  - 订阅拉取零教务上游请求、零 Durable Object Alarm 唤醒，并自动合并云端考试巡检结果。''';
  }

  static String formatError({
    required String code,
    required String message,
  }) =>
      encodeJson(<String, Object?>{
        'ok': false,
        'error': message,
        'code': code,
      });

  static String formatAuthStatus({
    required bool json,
    required bool demo,
    required String storeBackend,
    required bool authenticated,
    required bool offline,
    required bool? alive,
    required String? baseUrl,
    required String? systemType,
    required String? username,
    required StudentIdentity identity,
    required int cookieCount,
    required String? relayUrl,
    String? workerUrl,
    required DateTime? updatedAt,
    required String message,
  }) {
    final normalizedSys = (systemType == null || systemType.trim().isEmpty)
        ? null
        : systemType.trim().toUpperCase();
    final hasWorker = workerUrl != null && workerUrl.trim().isNotEmpty;
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': authenticated && (alive != false),
        'demo': demo,
        'authenticated': authenticated,
        'offline': offline,
        'alive': alive,
        'mode': hasWorker ? 'worker' : (demo ? 'demo' : 'local'),
        'storeBackend': storeBackend,
        'baseUrl': baseUrl,
        'systemType': normalizedSys,
        'username': username,
        'student': studentToJson(identity),
        'cookieCount': cookieCount,
        'relayUrl': relayUrl,
        if (hasWorker) 'workerUrl': workerUrl,
        'updatedAt': updatedAt?.toUtc().toIso8601String(),
        'message': message,
      });
    }

    final livenessLabel = !authenticated
        ? '未登录 (UNAUTHENTICATED)'
        : offline
            ? '离线跳过探活 (--offline)'
            : (alive == true
                ? '在线有效 (ACTIVE)'
                : (alive == false ? '已失效 (SESSION_EXPIRED)' : '未验证'));
    final buf = StringBuffer()
      ..writeln('# CourseLens 会话状态')
      ..writeln('- **存储后端**: $storeBackend')
      ..writeln('- **会话状态**: $livenessLabel')
      ..writeln('- **教务地址**: ${(baseUrl != null && baseUrl.isNotEmpty) ? baseUrl : "-"}')
      ..writeln('- **系统类型**: ${normalizedSys ?? "-"}')
      ..writeln('- **账号/学号**: ${identity.studentId.isNotEmpty ? identity.studentId : (username ?? "-")}')
      ..writeln('- **学生姓名**: ${identity.name.isNotEmpty ? identity.name : "-"}');
    if (identity.department.isNotEmpty || identity.className.isNotEmpty) {
      buf.writeln(
        '- **院系班级**: ${[identity.department, identity.className].where((s) => s.isNotEmpty).join(" / ")}',
      );
    }
    if (hasWorker) {
      buf.writeln('- **有状态 Worker**: $workerUrl (API Key 托管，本地零 Cookie)');
    }
    if (relayUrl != null && relayUrl.isNotEmpty) {
      buf.writeln('- **转发网关**: $relayUrl');
    }
    buf.write('- **摘要**: $message');
    return buf.toString();
  }

  static String formatAuthSaved({
    required bool json,
    required String title,
    required String storeBackend,
    required String baseUrl,
    required String? systemType,
    required String? username,
    required StudentIdentity identity,
    required int cookieCount,
    required bool verified,
    String? workerUrl,
    required String message,
  }) {
    final normalizedSys = (systemType == null || systemType.trim().isEmpty)
        ? 'AUTO'
        : systemType.trim().toUpperCase();
    final hasWorker = workerUrl != null && workerUrl.trim().isNotEmpty;
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'verified': verified,
        'mode': hasWorker ? 'worker' : 'local',
        'storeBackend': storeBackend,
        'baseUrl': baseUrl,
        if (hasWorker) 'workerUrl': workerUrl,
        'systemType': normalizedSys,
        'username': username,
        'student': studentToJson(identity),
        'cookieCount': cookieCount,
        'message': message,
      });
    }
    final buf = StringBuffer()
      ..writeln('# $title')
      ..writeln('- **存储后端**: $storeBackend');
    if (hasWorker) {
      buf.writeln('- **有状态 Worker**: $workerUrl');
    }
    buf
      ..writeln('- **教务地址**: ${baseUrl.isNotEmpty ? baseUrl : "-"}')
      ..writeln('- **系统类型**: $normalizedSys')
      ..writeln('- **账号/学号**: ${identity.studentId.isNotEmpty ? identity.studentId : (username ?? "-")}')
      ..writeln('- **学生姓名**: ${identity.name.isNotEmpty ? identity.name : "-"}');
    if (!hasWorker) {
      buf.writeln('- **Cookie 数**: $cookieCount');
    }
    buf
      ..writeln('- **在线核验**: ${verified ? "已通过" : "已跳过 (--no-verify)"}')
      ..write('- **结果**: $message');
    return buf.toString();
  }

  static String formatAuthLogout({
    required bool json,
    required String storeBackend,
    required bool sessionRetired,
    required String message,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'retired': sessionRetired,
        'storeBackend': storeBackend,
        'message': message,
      });
    }
    return '# 已安全退出会话\n'
        '- **存储后端**: $storeBackend\n'
        '- **内存会话封口**: ${sessionRetired ? "已执行 session.retire()" : "无活动会话"}\n'
        '- **结果**: $message';
  }

  static String formatToday({
    required bool json,
    required String date,
    required int weekday,
    required String term,
    required int? academicWeek,
    required String tomorrowDate,
    required int tomorrowWeekday,
    required int? tomorrowAcademicWeek,
    required List<CliDailyClassView> todayClasses,
    required List<CliDailyClassView> tomorrowClasses,
    required List<CliExamCountdownView> upcomingExams,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'date': date,
        'weekday': weekdayLabel(weekday),
        'dayOfWeek': weekday,
        'term': term,
        'academicWeek': academicWeek,
        'inSession': academicWeek != null,
        'todayClasses': todayClasses.map((c) => c.toJson()).toList(),
        'tomorrowDate': tomorrowDate,
        'tomorrowWeekday': weekdayLabel(tomorrowWeekday),
        'tomorrowDayOfWeek': tomorrowWeekday,
        'tomorrowAcademicWeek': tomorrowAcademicWeek,
        'tomorrowClasses': tomorrowClasses.map((c) => c.toJson()).toList(),
        'upcomingExams': upcomingExams.map((e) => e.toJson()).toList(),
      });
    }

    final weekText = academicWeek != null ? '第 $academicWeek 周' : '非教学周/假期';
    final tmrWeekText = tomorrowAcademicWeek != null
        ? '第 $tomorrowAcademicWeek 周'
        : '非教学周/假期';

    final buf = StringBuffer()
      ..writeln(
        '# 今日教务概览 ($date ${weekdayLabel(weekday)} · ${term.isEmpty ? "当前学期" : term} · $weekText)',
      )
      ..writeln()
      ..writeln('## 今日课程 ($date ${weekdayLabel(weekday)} · ${todayClasses.length} 门)');
    _appendDailyClassTable(buf, todayClasses);

    buf
      ..writeln()
      ..writeln(
        '## 明日课程 ($tomorrowDate ${weekdayLabel(tomorrowWeekday)} · $tmrWeekText · ${tomorrowClasses.length} 门)',
      );
    _appendDailyClassTable(buf, tomorrowClasses);

    buf
      ..writeln()
      ..writeln('## 考试倒计时 (${upcomingExams.length} 场)');
    if (upcomingExams.isEmpty) {
      buf.write('暂无近期考试安排。');
    } else {
      buf
        ..writeln('| 倒计时 | 课程 | 时间 | 考场 | 座位 |')
        ..writeln('| --- | --- | --- | --- | --- |');
      for (final exam in upcomingExams) {
        final venue = [exam.entry.campus, exam.entry.location]
            .where((s) => s.trim().isNotEmpty)
            .join(' ');
        buf.writeln(
          '| ${_cell(exam.countdownText)} | ${_cell(exam.entry.name)} | ${_cell(exam.entry.time)} | ${_cell(venue)} | ${_cell(exam.entry.seat)} |',
        );
      }
    }
    return buf.toString().trimRight();
  }

  static void _appendDailyClassTable(
    StringBuffer buf,
    List<CliDailyClassView> classes,
  ) {
    if (classes.isEmpty) {
      buf.writeln('无排课。');
      return;
    }
    buf
      ..writeln('| 节次 | 时间 | 课程 | 教师 | 教室 |')
      ..writeln('| --- | --- | --- | --- | --- |');
    for (final c in classes) {
      buf.writeln(
        '| ${_cell(c.periodLabel)} | ${_cell(c.timeRange)} | ${_cell(c.courseName)} | ${_cell(c.teacher)} | ${_cell(c.location)} |',
      );
    }
  }

  static String formatSchedule({
    required bool json,
    required String term,
    required int? weekFilter,
    required int totalWeeks,
    required SemesterStart semesterStart,
    required List<ScheduleEntry> entries,
    required List<PracticalCourse> practicalCourses,
    required List<CliConflictDetail> conflicts,
    required List<PeriodTime> periodTimes,
    String? icsPath,
    bool icsIncludeExams = false,
    bool icsIncludeAlarms = false,
    int icsAlarmLeadMinutes = 15,
    int icsClassEventCount = 0,
    int icsExamEventCount = 0,
  }) {
    final periodMap = <int, PeriodTime>{
      for (final p in periodTimes) p.period: p,
    };

    if (json) {
      return encodeJson(<String, Object?>{
        'term': term,
        'week': weekFilter,
        'totalWeeks': totalWeeks,
        'semesterStart': semesterStart.toString(),
        'count': entries.length,
        'entries': entries
            .map(
              (e) => <String, Object?>{
                'name': e.name,
                'courseCode': e.courseCode,
                'teachingClass': e.teachingClass,
                'teacher': e.teacher,
                'location': e.location,
                'campus': e.campus,
                'day': e.day,
                'weekday': weekdayLabel(e.day),
                'startPeriod': e.period.start,
                'endPeriod': e.period.end,
                'startTime': periodMap[e.period.start]?.start ?? '',
                'endTime': periodMap[e.period.end]?.end ?? '',
                'weeks': (e.weeks.weeks.toList()..sort()),
                'weeksText': e.weeks.text,
                'credits': e.credits,
                'category': e.courseCategory,
              },
            )
            .toList(),
        'practicalCourses': practicalCourses
            .map(
              (p) => <String, Object?>{
                'name': p.name,
                'courseCode': p.courseCode,
                'teacher': p.teacher,
                'credits': p.credits,
                'weeksText': p.weeksText,
                'category': p.category,
                'summary': p.summary,
              },
            )
            .toList(),
        'conflicts': conflicts.map((c) => c.toJson()).toList(),
        'icsPath': ?icsPath,
        if (icsPath != null)
          'icsExport': <String, Object?>{
            'path': icsPath,
            'includeExams': icsIncludeExams,
            'includeAlarms': icsIncludeAlarms,
            'classAlarmLeadMinutes': icsIncludeAlarms ? icsAlarmLeadMinutes : 0,
            'classEventCount': icsClassEventCount,
            'examEventCount': icsExamEventCount,
            'totalEventCount': icsClassEventCount + icsExamEventCount,
          },
      });
    }

    final scopeLabel = weekFilter != null ? '第 $weekFilter 周' : '全学期';
    final buf = StringBuffer()
      ..writeln(
        '# 课表 (${term.isEmpty ? "当前学期" : term} · $scopeLabel · 开学周一 $semesterStart)',
      )
      ..writeln();

    if (entries.isEmpty) {
      buf.writeln('当前范围内暂无常规排课。');
    } else {
      buf
        ..writeln('| 星期 | 节次 | 时间 | 课程 | 教师 | 教室 | 周次 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final e in entries) {
        final pStart = periodMap[e.period.start]?.start ?? '';
        final pEnd = periodMap[e.period.end]?.end ?? '';
        final timeRange =
            (pStart.isNotEmpty && pEnd.isNotEmpty) ? '$pStart-$pEnd' : '-';
        buf.writeln(
          '| ${weekdayLabel(e.day)} | ${e.period.start}-${e.period.end}节 | ${_cell(timeRange)} | ${_cell(e.name)} | ${_cell(e.teacher)} | ${_cell(e.location)} | ${_cell(e.weeks.text)} |',
        );
      }
    }

    if (practicalCourses.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 实践与集中环节 (${practicalCourses.length} 门)')
        ..writeln('| 课程 | 教师 | 学分 | 周次 | 说明 |')
        ..writeln('| --- | --- | --- | --- | --- |');
      for (final p in practicalCourses) {
        buf.writeln(
          '| ${_cell(p.name)} | ${_cell(p.teacher)} | ${_cell(p.credits)} | ${_cell(p.weeksText)} | ${_cell(p.summary)} |',
        );
      }
    }

    if (conflicts.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 课表冲突预警 (${conflicts.length} 处)');
      for (final c in conflicts) {
        buf.writeln('- [CONFLICT] ${c.summary}');
      }
    }

    if (icsPath != null) {
      final totalEvents = icsClassEventCount + icsExamEventCount;
      final examSummary = icsIncludeExams
          ? '考试日程 $icsExamEventCount 场'
          : '不含考试 (--no-exams)';
      final alarmSummary = icsIncludeAlarms
          ? (icsAlarmLeadMinutes > 0
              ? '含 VALARM 提醒（课前 ${icsAlarmLeadMinutes}m / 考前 1d & 1h）'
              : '含考前 VALARM 提醒（课前提醒 0m）')
          : '无 VALARM 提醒 (--no-alarms)';
      buf
        ..writeln()
        ..writeln(
          '> 已导出 RFC 5545 日历文件: `$icsPath`（课程日程 $icsClassEventCount 条 · $examSummary · 共 $totalEvents 条 · $alarmSummary）',
        );
    }

    return buf.toString().trimRight();
  }

  static String formatGrades({
    required bool json,
    required String? termFilter,
    required GradeReport report,
    required GradeSummary summary,
    required bool includeStats,
  }) {
    final byTerm = <String, List<GradeEntry>>{};
    for (final g in report.grades) {
      final key = g.term.trim().isEmpty ? '未标注学期' : g.term.trim();
      (byTerm[key] ??= <GradeEntry>[]).add(g);
    }
    final termStats = <String, Map<String, Object?>>{};
    final sortedTerms = byTerm.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final t in sortedTerms) {
      final subSummary = GradeMath.summarize(GradeReport(grades: byTerm[t]!));
      termStats[t] = <String, Object?>{
        'gpa': subSummary.gpaText,
        'weightedAverageScore': subSummary.weightedAverageScore,
        'compulsoryGpa': subSummary.compulsoryGpa,
        'earnedCredits': subSummary.earnedCredits,
        'attemptedCredits': subSummary.attemptedCredits,
        'courseCount': subSummary.courseCount,
      };
    }

    if (json) {
      return encodeJson(<String, Object?>{
        'term': termFilter,
        'count': report.grades.length,
        'summary': <String, Object?>{
          'gpa': summary.gpaText,
          'credits': summary.creditsText,
          'weightedAverageScore': summary.weightedAverageScore,
          'compulsoryGpa': summary.compulsoryGpa,
          'earnedCredits': summary.earnedCredits,
          'attemptedCredits': summary.attemptedCredits,
          'courseCount': summary.courseCount,
          if (includeStats) ...<String, Object?>{
            'distribution': <String, int>{
              'excellent': summary.excellent,
              'good': summary.good,
              'medium': summary.medium,
              'pass': summary.pass,
              'failing': summary.failing,
            },
            'creditsByCategory': summary.creditsByCategory,
            'byTerm': termStats,
          },
        },
        'grades': report.grades
            .map(
              (g) => <String, Object?>{
                'name': g.name,
                'courseCode': g.courseCode,
                'score': g.score,
                'numericScore': g.numericScore,
                'credits': g.credits,
                'gradePoint': g.gradePoint,
                'term': g.term,
                'category': g.category,
                'examNature': g.examNature,
                'teacher': g.teacher,
                'passed': GradeMath.isPassed(g),
              },
            )
            .toList(),
      });
    }

    final scope = (termFilter != null && termFilter.isNotEmpty)
        ? termFilter
        : '全部学期';
    final buf = StringBuffer()
      ..writeln('# 成绩单 ($scope · 共 ${report.grades.length} 条记录)')
      ..writeln(
        '- **平均学分绩点 (GPA)**: ${summary.gpaText} | **加权平均分**: ${summary.weightedAverageScore} | **必修 GPA**: ${summary.compulsoryGpa} | **已获/修读学分**: ${summary.creditsText} / ${GradeMath.formatFixed(summary.attemptedCredits, 1)}',
      );

    if (includeStats) {
      buf.writeln(
        '- **成绩分布 (去重 ${summary.courseCount} 门)**: 优(>=90) ${summary.excellent} · 良(80-89) ${summary.good} · 中(70-79) ${summary.medium} · 及格(60-69) ${summary.pass} · 未通过 ${summary.failing}',
      );
      if (summary.creditsByCategory.isNotEmpty) {
        final cats = summary.creditsByCategory.entries
            .map((e) => '${e.key}: ${GradeMath.formatFixed(e.value, 1)}')
            .join(' | ');
        buf.writeln('- **分类已获学分**: $cats');
      }
      if (sortedTerms.length > 1) {
        buf
          ..writeln()
          ..writeln('## 分学期统计')
          ..writeln('| 学期 | 门数 | GPA | 加权均分 | 必修 GPA | 已获学分 |')
          ..writeln('| --- | --- | --- | --- | --- | --- |');
        for (final t in sortedTerms) {
          final ts = termStats[t]!;
          buf.writeln(
            '| ${_cell(t)} | ${ts["courseCount"]} | ${ts["gpa"]} | ${ts["weightedAverageScore"]} | ${ts["compulsoryGpa"]} | ${GradeMath.formatFixed(ts["earnedCredits"] as double, 1)} |',
          );
        }
      }
    }

    buf.writeln();
    if (report.grades.isEmpty) {
      buf.writeln('暂无成绩记录。');
    } else {
      buf
        ..writeln('| 学期 | 课程名称 | 成绩 | 绩点 | 学分 | 性质 | 备注 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final g in report.grades) {
        buf.writeln(
          '| ${_cell(g.term)} | ${_cell(g.name)} | ${_cell(g.score)} | ${_cell(g.gradePoint)} | ${_cell(g.credits)} | ${_cell(g.category)} | ${_cell(g.examNature)} |',
        );
      }
    }
    return buf.toString().trimRight();
  }

  static String formatExams({
    required bool json,
    required String? termFilter,
    required String referenceDate,
    required List<CliExamCountdownView> exams,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'term': termFilter,
        'referenceDate': referenceDate,
        'count': exams.length,
        'exams': exams.map((e) => e.toJson()).toList(),
      });
    }

    final scope = (termFilter != null && termFilter.isNotEmpty)
        ? termFilter
        : '当前/全部学期';
    final buf = StringBuffer()
      ..writeln('# 考试安排 ($scope · 基准日 $referenceDate · ${exams.length} 场)')
      ..writeln();

    if (exams.isEmpty) {
      buf.writeln('暂无考试安排。');
    } else {
      buf
        ..writeln('| 倒计时 | 课程 | 场次 | 考试时间 | 校区/考场 | 座位 | 教师 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final item in exams) {
        final e = item.entry;
        final venue = [e.campus, e.location]
            .where((s) => s.trim().isNotEmpty)
            .join(' ');
        buf.writeln(
          '| ${_cell(item.countdownText)} | ${_cell(e.name)} | ${_cell(e.examName)} | ${_cell(e.time)} | ${_cell(venue)} | ${_cell(e.seat)} | ${_cell(e.teacher)} |',
        );
      }
    }
    return buf.toString().trimRight();
  }

  static String formatPlan({
    required bool json,
    required AcademicProgressReport report,
    required Map<String, List<PlanCourseEntry>> coursesByCategory,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'officialGpa': report.officialGpa,
        'studentId': report.studentId,
        'totalCourses': report.totalCourses,
        'passedCourses': report.passedCourses,
        'inProgressCourses': report.inProgressCourses,
        'failedCourses': report.failedCourses,
        'unstudiedCourses': report.unstudiedCourses,
        'outsidePlanPassedCourses': report.outsidePlanPassedCourses,
        'categories': report.categories
            .map(
              (c) => <String, Object?>{
                'id': c.id,
                'parentId': c.parentId,
                'name': c.name,
                'isLeaf': c.isLeaf,
                'earnedCredits': c.earnedCredits,
                'requiredCredits': c.requiredCredits,
                'remainingCredits': c.remainingCredits,
                'passed': c.passed,
                'completionRatio': c.completionRatio,
                'courses': (coursesByCategory[c.id] ?? const <PlanCourseEntry>[])
                    .map(
                      (p) => <String, Object?>{
                        'courseCode': p.courseCode,
                        'courseName': p.courseName,
                        'credits': p.credits,
                        'category': p.category,
                        'courseType': p.courseType,
                        'status': p.status.name,
                        'statusLabel': p.status.label,
                        'recommendedTerm': p.recommendedTerm,
                        'maxScore': p.maxScore,
                        'score': p.score,
                        'gpa': p.gpa,
                      },
                    )
                    .toList(),
              },
            )
            .toList(),
      });
    }

    final buf = StringBuffer()
      ..writeln('# 培养方案与学业修读进度')
      ..writeln(
        '- **学校权威 GPA**: ${report.officialGpa.isEmpty ? "-" : report.officialGpa} | **总计划门数**: ${report.totalCourses} (已通过 ${report.passedCourses} · 在读 ${report.inProgressCourses} · 未修 ${report.unstudiedCourses} · 未通过 ${report.failedCourses})',
      )
      ..writeln()
      ..writeln('## 模块学分树')
      ..writeln('| 模块分类 | 已获学分 | 要求学分 | 差额 | 状态 |')
      ..writeln('| --- | --- | --- | --- | --- |');

    final childrenByParent = <String, List<CreditCategoryNode>>{};
    final nodeIds = report.categories.map((c) => c.id).toSet();
    for (final node in report.categories) {
      final parentKey =
          (node.parentId.isEmpty || !nodeIds.contains(node.parentId))
              ? ''
              : node.parentId;
      (childrenByParent[parentKey] ??= <CreditCategoryNode>[]).add(node);
    }

    void renderTree(String parentId, int depth) {
      final list = childrenByParent[parentId];
      if (list == null) return;
      for (final node in list) {
        final indent = depth > 0 ? '${"  " * depth}└─ ' : '';
        final earned = node.earnedCredits?.toStringAsFixed(1) ?? '-';
        final req = node.requiredCredits?.toStringAsFixed(1) ?? '-';
        final rem = node.remainingCredits?.toStringAsFixed(1) ?? '-';
        final status = node.passed ||
                (node.remainingCredits != null && node.remainingCredits! <= 0)
            ? '已达标'
            : '修读中';
        buf.writeln(
          '| ${_cell("$indent${node.name}")} | $earned | $req | $rem | $status |',
        );
        renderTree(node.id, depth + 1);
      }
    }

    renderTree('', 0);

    for (final leaf in report.leafCategories) {
      final courses = coursesByCategory[leaf.id] ?? const <PlanCourseEntry>[];
      if (courses.isEmpty) continue;
      buf
        ..writeln()
        ..writeln('### ${leaf.name} (${courses.length} 门)')
        ..writeln('| 课程号 | 课程名称 | 学分 | 状态 | 建议学期 | 成绩/绩点 |')
        ..writeln('| --- | --- | --- | --- | --- | --- |');
      for (final c in courses) {
        final scorePart = c.maxScore.isNotEmpty
            ? c.maxScore
            : (c.score.isNotEmpty ? c.score : '');
        final scoreGpa = [scorePart, if (c.gpa.isNotEmpty) 'GPA ${c.gpa}']
            .where((s) => s.isNotEmpty)
            .join(' / ');
        buf.writeln(
          '| ${_cell(c.courseCode)} | ${_cell(c.courseName)} | ${_cell(c.credits)} | ${c.status.label} | ${_cell(c.recommendedTerm)} | ${_cell(scoreGpa)} |',
        );
      }
    }
    return buf.toString().trimRight();
  }

  static String formatRooms({
    required bool json,
    required String campusId,
    required int day,
    required List<int> weeks,
    required List<int> sections,
    required String zcdBitmask,
    required String jcdBitmask,
    required List<EmptyClassroom> rooms,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'query': <String, Object?>{
          'campus': campusId,
          'day': day,
          'weekday': weekdayLabel(day),
          'weeks': weeks,
          'sections': sections,
          'zcd': zcdBitmask,
          'jcd': jcdBitmask,
        },
        'count': rooms.length,
        'rooms': rooms
            .map(
              (r) => <String, Object?>{
                'id': r.id,
                'code': r.code,
                'name': r.name,
                'building': r.building,
                'type': r.type,
                'seats': r.seats,
                'examSeats': r.examSeats,
                'campus': r.campus,
                'department': r.department,
              },
            )
            .toList(),
      });
    }

    final buf = StringBuffer()
      ..writeln(
        '# 空闲教室查询 (校区 $campusId · ${weekdayLabel(day)} · 第${weeks.join(",")}周 · 第${sections.join(",")}节 · 共 ${rooms.length} 间)',
      )
      ..writeln();
    if (rooms.isEmpty) {
      buf.writeln('未找到符合条件的空闲教室。');
    } else {
      buf
        ..writeln('| 编号 | 教室名称 | 楼宇 | 类型 | 座位数 | 考试座位数 | 校区 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final r in rooms) {
        buf.writeln(
          '| ${_cell(r.code)} | ${_cell(r.name)} | ${_cell(r.building)} | ${_cell(r.type)} | ${r.seats ?? "-"} | ${r.examSeats ?? "-"} | ${_cell(r.campus)} |',
        );
      }
    }
    return buf.toString().trimRight();
  }

  static String formatCourses({
    required bool json,
    required String term,
    required String? query,
    required bool selectionRoundOpen,
    required String selectionClosedMessage,
    required List<EnrolledCourseEntry> enrolledCourses,
    required List<SelectedCourse> selectedCourses,
    required List<CourseOffer> selectableOffers,
    required Map<String, List<CourseSection>> sectionsByCourse,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'term': term,
        'query': query,
        'selectionRoundOpen': selectionRoundOpen,
        'selectionClosedMessage': selectionClosedMessage,
        'enrolledCourses': enrolledCourses
            .map(
              (e) => <String, Object?>{
                'courseCode': e.courseCode,
                'courseName': e.courseName,
                'teachingClass': e.teachingClass,
                'jxbId': e.jxbId,
                'teacher': e.teacher,
                'credits': e.credits,
                'scheduleText': e.scheduleText,
                'location': e.location,
                'category': e.category,
                'selectionStatus': e.selectionStatus,
                'termId': e.termId,
              },
            )
            .toList(),
        'selectedCourses': selectedCourses
            .map(
              (s) => <String, Object?>{
                'id': s.id,
                'courseId': s.courseId,
                'sectionId': s.sectionId,
                'name': s.name,
                'teacher': s.teacher,
                'time': s.time,
                'location': s.location,
              },
            )
            .toList(),
        'selectableCourses': selectableOffers
            .map(
              (o) => <String, Object?>{
                'id': o.id,
                'name': o.name,
                'teacher': o.teacher,
                'time': o.time,
                'location': o.location,
                'credit': o.credit,
                'capacity': o.capacity,
                'selected': o.selected,
                'remaining': o.remaining,
                'scopeId': o.scopeId,
                'sections':
                    (sectionsByCourse[o.id] ?? const <CourseSection>[])
                        .map(
                          (sec) => <String, Object?>{
                            'id': sec.id,
                            'courseId': sec.courseId,
                            'name': sec.name,
                            'teacher': sec.teacher,
                            'time': sec.time,
                            'location': sec.location,
                            'capacity': sec.capacity,
                            'selected': sec.selected,
                            'remaining': sec.remaining,
                          },
                        )
                        .toList(),
              },
            )
            .toList(),
      });
    }

    final queryLabel =
        (query != null && query.isNotEmpty) ? ' · 筛选 "$query"' : '';
    final buf = StringBuffer()
      ..writeln('# 课程名单与选课查询 (${term.isEmpty ? "当前学期" : term}$queryLabel)')
      ..writeln()
      ..writeln('## 已选课程名单 N255010 (${enrolledCourses.length} 门)');

    if (enrolledCourses.isEmpty) {
      buf.writeln('暂无已选课程名单记录。');
    } else {
      buf
        ..writeln('| 课程号 | 课程名称 | 教学班/ID | 教师 | 学分 | 上课时间 | 地点 | 状态 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- | --- |');
      for (final c in enrolledCourses) {
        final cls = [c.teachingClass, if (c.jxbId.isNotEmpty) '(${c.jxbId})']
            .where((s) => s.isNotEmpty)
            .join(' ');
        buf.writeln(
          '| ${_cell(c.courseCode)} | ${_cell(c.courseName)} | ${_cell(cls)} | ${_cell(c.teacher)} | ${_cell(c.credits)} | ${_cell(c.scheduleText)} | ${_cell(c.location)} | ${_cell(c.selectionStatus)} |',
        );
      }
    }

    buf
      ..writeln()
      ..writeln('## 自主选课可选课程 (${selectableOffers.length} 门)');
    if (!selectionRoundOpen) {
      buf.writeln(
        '> 当前未处于自主选课开放阶段：${selectionClosedMessage.isEmpty ? "ROUND_CLOSED" : selectionClosedMessage}',
      );
    } else if (selectableOffers.isEmpty) {
      buf.writeln('未匹配到可选课程。');
    } else {
      buf
        ..writeln('| 课程号 | 课程名称 | 教学班 ID | 教师 | 学分 | 上课时间 | 余量/容量 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final o in selectableOffers) {
        final secs = sectionsByCourse[o.id] ?? const <CourseSection>[];
        if (secs.isEmpty) {
          final cap = (o.remaining != null && o.capacity != null)
              ? '${o.remaining}/${o.capacity}'
              : o.remainingText;
          buf.writeln(
            '| ${_cell(o.id)} | ${_cell(o.name)} | - | ${_cell(o.teacher)} | ${_cell(o.credit)} | ${_cell(o.time)} | ${_cell(cap)} |',
          );
        } else {
          for (final sec in secs) {
            final cap = (sec.remaining != null && sec.capacity != null)
                ? '${sec.remaining}/${sec.capacity}'
                : sec.remainingText;
            buf.writeln(
              '| ${_cell(o.id)} | ${_cell(o.name)} | ${_cell(sec.id)} | ${_cell(sec.teacher)} | ${_cell(o.credit)} | ${_cell(sec.time)} | ${_cell(cap)} |',
            );
          }
        }
      }
    }
    return buf.toString().trimRight();
  }

  static String formatMutationPreview({
    required bool json,
    required String action,
    required String courseId,
    required String? resolvedClassId,
    required String courseName,
    required String sectionName,
    required String teacher,
    required String time,
    required String location,
    required int? capacity,
    required int? selected,
    required int? remaining,
    required bool alreadySelected,
    required List<CliConflictDetail> conflicts,
    required List<CourseSection> candidateSections,
    required String confirmCommand,
    required String message,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'action': action,
        'confirmed': false,
        'previewOnly': true,
        'status': 'PREVIEW_ONLY',
        'courseId': courseId,
        'classId': resolvedClassId,
        'courseName': courseName,
        'sectionName': sectionName,
        'teacher': teacher,
        'time': time,
        'location': location,
        'capacity': capacity,
        'selected': selected,
        'remaining': remaining,
        'alreadySelected': alreadySelected,
        'conflicts': conflicts.map((c) => c.toJson()).toList(),
        'candidateSections': candidateSections
            .map(
              (s) => <String, Object?>{
                'id': s.id,
                'name': s.name,
                'teacher': s.teacher,
                'time': s.time,
                'location': s.location,
                'capacity': s.capacity,
                'selected': s.selected,
                'remaining': s.remaining,
              },
            )
            .toList(),
        'confirmCommand': confirmCommand,
        'message': message,
      });
    }

    final actionLabel = action == 'select' ? '选课' : '退课';
    final buf = StringBuffer()
      ..writeln('# $actionLabel干跑预检 (PREVIEW ONLY · 零写网络发包)')
      ..writeln('- **目标课程**: ${courseName.isEmpty ? courseId : "$courseName ($courseId)"}')
      ..writeln('- **目标教学班**: ${resolvedClassId ?? "请通过 --class-id 指定"}${sectionName.isNotEmpty ? " ($sectionName)" : ""}')
      ..writeln('- **授课教师**: ${teacher.isEmpty ? "-" : teacher}')
      ..writeln('- **上课时间**: ${time.isEmpty ? "-" : time}')
      ..writeln('- **上课地点**: ${location.isEmpty ? "-" : location}');
    if (capacity != null || remaining != null) {
      buf.writeln('- **名额余量**: ${remaining ?? "-"} / ${capacity ?? "-"}');
    }
    buf.writeln('- **当前已选状态**: ${alreadySelected ? "已在已选列表中" : "尚未选入"}');

    if (conflicts.isEmpty) {
      buf.writeln('- **课表冲突检测**: 无时间冲突');
    } else {
      buf.writeln('- **课表冲突检测**: 发现 ${conflicts.length} 处冲突！');
      for (final c in conflicts) {
        buf.writeln('  - [CONFLICT] ${c.summary}');
      }
    }

    if (candidateSections.length > 1) {
      buf
        ..writeln()
        ..writeln('## 可选教学班列表')
        ..writeln('| 教学班 ID | 班级名称 | 教师 | 时间 | 余量/容量 |')
        ..writeln('| --- | --- | --- | --- | --- |');
      for (final s in candidateSections) {
        final cap = (s.remaining != null && s.capacity != null)
            ? '${s.remaining}/${s.capacity}'
            : s.remainingText;
        buf.writeln(
          '| ${_cell(s.id)} | ${_cell(s.name)} | ${_cell(s.teacher)} | ${_cell(s.time)} | ${_cell(cap)} |',
        );
      }
    }

    buf
      ..writeln()
      ..writeln('> $message')
      ..writeln('> 确认执行命令:')
      ..write('`$confirmCommand`');
    return buf.toString();
  }

  static String formatMutationResult({
    required bool json,
    required bool ok,
    required String action,
    required AcademicStatus status,
    required String courseId,
    required String? classId,
    required String courseName,
    required String verificationState,
    required bool verifiedByReadOnlyCheck,
    required String message,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': ok,
        'action': action,
        'confirmed': true,
        'previewOnly': false,
        'status': status.name,
        'verificationState': verificationState,
        'verifiedByReadOnlyCheck': verifiedByReadOnlyCheck,
        'courseId': courseId,
        'classId': classId,
        'courseName': courseName,
        'message': message,
      });
    }

    final actionLabel = action == 'select' ? '选课' : '退课';
    final buf = StringBuffer()
      ..writeln('# $actionLabel执行结果 (${status.name})')
      ..writeln('- **课程**: ${courseName.isEmpty ? courseId : "$courseName ($courseId)"}')
      ..writeln('- **教学班**: ${classId ?? "-"}')
      ..writeln('- **核验状态**: $verificationState${verifiedByReadOnlyCheck ? " (经只读已选列表核实，零重复发包)" : ""}')
      ..write('- **详情**: $message');
    return buf.toString();
  }

  // ---------------------------------------------------------------------------
  // 有状态 Worker 多网关管理与云端任务/抢课/推送/巡检格式化
  // ---------------------------------------------------------------------------

  static String formatSavedWorkersList({
    required bool json,
    required String storeBackend,
    required String? activeWorkerUrl,
    required List<CliSavedWorkerProfile> workers,
  }) {
    final normalizedActive = (activeWorkerUrl ?? '').trim().toLowerCase();
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'store': storeBackend,
        'activeWorkerUrl': activeWorkerUrl,
        'count': workers.length,
        'workers': workers
            .map(
              (w) => w.toPublicJson(
                active: normalizedActive.isNotEmpty &&
                    w.workerUrl.trim().toLowerCase() == normalizedActive,
              ),
            )
            .toList(),
      });
    }

    final buf = StringBuffer()
      ..writeln('# 已保存的有状态 Worker 网关 (${workers.length})')
      ..writeln('- **存储后端**: $storeBackend')
      ..writeln('- **当前激活网关**: ${activeWorkerUrl ?? "(未激活)"}');
    if (workers.isEmpty) {
      buf
        ..writeln()
        ..write('> 尚未保存任何有状态 Worker 网关。运行 `courselens auth worker --url <https://...> --name <alias>` 添加。');
      return buf.toString();
    }
    buf
      ..writeln()
      ..writeln('| 状态 | 别名 | Worker 地址 | 密钥尾号 | 教务账号 | 系统 |')
      ..writeln('| --- | --- | --- | --- | --- | --- |');
    for (final w in workers) {
      final isActive = normalizedActive.isNotEmpty &&
          w.workerUrl.trim().toLowerCase() == normalizedActive;
      buf.writeln(
        '| ${isActive ? "ACTIVE" : "-"} | ${_cell(w.name)} | ${_cell(w.workerUrl)} | ${_cell(w.keyHint)} | ${_cell(w.username ?? "-")} | ${_cell(w.systemType ?? "-")} |',
      );
    }
    return buf.toString().trimRight();
  }

  static String formatCloudTasksList({
    required bool json,
    required String workerUrl,
    required CloudTaskListSnapshot snapshot,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) {
    final visibleTasks = grabCourseEnabled
        ? snapshot.tasks
        : snapshot.tasks.where((t) => !t.isGrabTask).toList(growable: false);
    if (json) {
      final map = Map<String, Object?>.from(snapshot.toJson());
      if (!grabCourseEnabled) {
        map['tasks'] = visibleTasks.map((t) => t.toJson()).toList();
        map['grabRunning'] = false;
        map['grabStopped'] = false;
        map['grabStopReason'] = '';
      }
      return encodeJson(<String, Object?>{
        'workerUrl': workerUrl,
        ...map,
      });
    }

    final buf = StringBuffer()
      ..writeln('# 云端任务列表 (${visibleTasks.length} 项 · 激活 ${snapshot.activeTaskCount} 项)')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln(
        '- **按需懒保活**: ${snapshot.lazyKeepaliveActive ? "已就绪（不受定时任务关闭影响）" : "仅缓存会话模式（可通过 push-cookies 更新）"}',
      );
    if (grabCourseEnabled) {
      buf.writeln(
        '- **云端抢课引擎**: ${snapshot.grabRunning ? "RUNNING" : (snapshot.grabStopped ? "STOPPED (${snapshot.grabStopReason})" : "PAUSED/IDLE")}',
      );
    }
    buf
      ..writeln('- **Webhook 推送**: ${snapshot.webhookConfigured ? "已配置" : "未配置"}')
      ..writeln('- **下次后台唤醒**: ${snapshot.nextAlarmAt ?? "无定时唤醒（零后台开销）"}');

    if (visibleTasks.isEmpty) {
      buf
        ..writeln()
        ..write('> 当前没有云端任务。');
      return buf.toString();
    }

    buf
      ..writeln()
      ..writeln('| 任务 ID | 名称 | 类型 | 开关 | 状态 | 周期(秒) | 最近摘要 |')
      ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
    for (final t in visibleTasks) {
      buf.writeln(
        '| ${_cell(t.taskId)} | ${_cell(t.title)} | ${_cell(t.type)} | ${t.enabled ? "ON" : "OFF"} | ${_cell(t.status)} | ${t.intervalSec > 0 ? t.intervalSec : "-"} | ${_cell(t.lastSummary)} |',
      );
    }
    buf
      ..writeln()
      ..write('> 查看单个任务详情与日志：`courselens worker tasks show <taskId>`');
    return buf.toString();
  }

  static String formatCloudTaskDetail({
    required bool json,
    required String workerUrl,
    required CloudTaskDetail detail,
    String? heading,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'workerUrl': workerUrl,
        ...detail.toJson(),
      });
    }

    final s = detail.summary;
    final m = detail.metrics;
    final buf = StringBuffer()
      ..writeln('# ${heading ?? "云端任务详情"}: ${s.title} (${s.taskId})')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **任务类型**: ${s.type} · **模式**: ${s.mode}')
      ..writeln('- **独立开关**: ${s.enabled ? "ON (已开启)" : "OFF (默认关闭，零后台唤醒)"} · **状态**: ${s.status}')
      ..writeln('- **调度周期**: ${s.intervalSec > 0 ? "${s.intervalSec} 秒" : "-"}')
      ..writeln('- **上次运行**: ${s.lastRunAt ?? "-"} · **下次唤醒**: ${s.nextWakeAt ?? "未计划"}')
      ..writeln('- **运行指标**: 累计 ${m.totalRuns} 次 · 追踪 ${m.trackedItemCount} 项 · 变动 ${m.changeCount} 次${m.lastDurationMs != null ? " · 耗时 ${m.lastDurationMs} ms" : ""}')
      ..writeln('- **最新摘要**: ${s.lastSummary.isEmpty ? "-" : s.lastSummary}');
    if (m.lastError.isNotEmpty) {
      buf.writeln('- **最近错误**: ${m.lastError}');
    }

    if (detail.sessionInfo != null) {
      final si = detail.sessionInfo!;
      buf
        ..writeln()
        ..writeln('## 会话诊断')
        ..writeln('- **已建立 Cookie**: ${si.authenticated ? "是 (${si.cookieCount} 项)" : "否"}')
        ..writeln('- **按需懒保活**: ${si.lazyKeepaliveActive ? "可用（云端已配置账号密码，主动心跳关闭不影响懒重登）" : "未配置云端密码"}')
        ..writeln('- **上次验活**: ${si.lastVerifiedAt ?? "-"}');
    }

    if (detail.targets.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 抢课候选志愿 (${detail.targets.length})')
        ..writeln('| 优先级 | 课程代码 | 教学班 | 状态 | 尝试/核验 | 最新反馈 |')
        ..writeln('| --- | --- | --- | --- | --- | --- |');
      for (final t in detail.targets) {
        buf.writeln(
          '| P${t.priority} | ${_cell(t.courseCode)} | ${_cell(t.teachingClassId)} | ${_cell(t.outcome)} | ${t.attempts}/${t.confirmations} | ${_cell(t.lastMessage)} |',
        );
      }
    }

    if (detail.recentChanges.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 最近检测到的变动 (${detail.recentChanges.length})');
      for (final c in detail.recentChanges) {
        buf.writeln('- **[${c.changeType}]** ${c.summaryLine}');
      }
    }

    if (detail.logs.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 最近执行日志 (${detail.logs.length})');
      for (final l in detail.logs) {
        final ts = l.at ?? '-';
        final dur = l.durationMs != null ? ' (${l.durationMs}ms)' : '';
        buf.writeln('- `$ts` **[${l.status}]**$dur ${l.message}');
      }
    }

    return buf.toString().trimRight();
  }

  static String formatCloudGrabPreview({
    required bool json,
    required String action,
    required String workerUrl,
    required CloudGrabSnapshot snapshot,
    required String confirmCommand,
  }) {
    const message =
        '安全策略（红线 #2）：云端抢课会向教务系统发送真实选课写请求。当前为干跑预检（零写网络发包），核对无误后请追加 --confirm 执行。';
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': false,
        'previewOnly': true,
        'confirmed': false,
        'action': action,
        'workerUrl': workerUrl,
        'taskCount': snapshot.taskCount,
        'tasks': snapshot.tasks.map((t) => t.toJson()).toList(),
        'confirmCommand': confirmCommand,
        'message': message,
      });
    }

    final buf = StringBuffer()
      ..writeln('# 云端抢课干跑预检 (PREVIEW ONLY · 零写网络发包)')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **待执行动作**: $action')
      ..writeln('- **云端队列任务数**: ${snapshot.taskCount}');
    if (snapshot.tasks.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('| 任务 ID | 课程名称 | 模式 | 候选志愿数 | 当前摘要 |')
        ..writeln('| --- | --- | --- | --- | --- |');
      for (final t in snapshot.tasks) {
        buf.writeln(
          '| ${_cell(t.taskId)} | ${_cell(t.name)} | ${_cell(t.mode)} | ${t.targets.length} | ${_cell(t.lastSummary)} |',
        );
      }
    }
    buf
      ..writeln()
      ..writeln('> $message')
      ..writeln('> 确认执行命令:')
      ..write('`$confirmCommand`');
    return buf.toString();
  }

  static String formatCloudGrabSnapshot({
    required bool json,
    required String workerUrl,
    required CloudGrabSnapshot snapshot,
    String heading = '云端无人值守抢课状态',
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'workerUrl': workerUrl,
        ...snapshot.toJson(),
      });
    }

    final stateLabel = snapshot.running
        ? 'RUNNING (运行中)'
        : (snapshot.stopped ? 'STOPPED (${snapshot.stopReason})' : 'PAUSED / IDLE');
    final buf = StringBuffer()
      ..writeln('# $heading')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **引擎状态**: $stateLabel')
      ..writeln('- **轮询间隔**: 常规 ${snapshot.pollIntervalSec}s · 捡漏 ${snapshot.scavengeIntervalSec}s')
      ..writeln('- **累计节拍**: ${snapshot.totalTicks} · **下次唤醒**: ${snapshot.nextWakeAt ?? "未计划"}')
      ..writeln('- **队列任务数**: ${snapshot.taskCount}');

    if (snapshot.tasks.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 抢课任务队列')
        ..writeln('| 任务 ID | 名称 | 模式 | 开关 | 完成 | 志愿数 | 最新摘要 |')
        ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
      for (final t in snapshot.tasks) {
        buf.writeln(
          '| ${_cell(t.taskId)} | ${_cell(t.name)} | ${_cell(t.mode)} | ${t.enabled ? "ON" : "OFF"} | ${t.done ? "YES" : "NO"} | ${t.targets.length} | ${_cell(t.lastSummary)} |',
        );
      }
    }

    if (snapshot.logs.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 最近抢课日志');
      for (final l in snapshot.logs.take(10)) {
        buf.writeln('- `${l.at ?? "-"}` **[${l.status}]** ${l.message}');
      }
    }
    return buf.toString().trimRight();
  }

  static String formatWorkerWebhookConfig({
    required bool json,
    required String workerUrl,
    required WorkerWebhookConfig config,
    String heading = '云端 Webhook 推送通知配置',
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'workerUrl': workerUrl,
        'webhook': config.toJson(),
      });
    }

    final buf = StringBuffer()
      ..writeln('# $heading')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **配置状态**: ${config.configured ? (config.enabled ? "已启用" : "已配置但禁用") : "未配置"}')
      ..writeln('- **推送通道**: ${config.provider} (识别为 ${config.resolvedProvider})')
      ..writeln('- **脱敏地址**: ${config.maskedUrl.isEmpty ? "-" : config.maskedUrl}')
      ..writeln('- **HMAC 签名密钥**: ${config.hasSecret ? "已加密保存" : "未设置"}')
      ..writeln('- **上次发送**: ${config.lastSentAt ?? "-"}');
    if (config.lastError.isNotEmpty) {
      buf.writeln('- **最近错误**: ${config.lastError}');
    }
    return buf.toString().trimRight();
  }

  static String formatWorkerMonitorStatus({
    required bool json,
    required String workerUrl,
    required WorkerMonitorStatus status,
    String heading = '云端成绩、考试与课表巡检状态',
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'workerUrl': workerUrl,
        ...status.toJson(),
      });
    }

    String describeItem(String label, WorkerSingleMonitorView item) {
      return '- **$label (${item.taskId})**: ${item.enabled ? "ON (每 ${item.intervalSec}s)" : "OFF (默认关闭，零后台唤醒)"} · 已追踪 ${item.trackedItemCount} 项 · 变动 ${item.changeCount} 次 · ${item.lastSummary}';
    }

    final buf = StringBuffer()
      ..writeln('# $heading')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln(describeItem('出分变动巡检', status.grades))
      ..writeln(describeItem('考场安排巡检', status.exams))
      ..write(describeItem('课表调课巡检', status.schedule));
    return buf.toString();
  }

  static const String _calendarTokenSecurityNote =
      '安全提示：该订阅令牌 (cl_cal_...) 仅此一次完整显示，云端仅保存其 SHA-256 摘要；令牌为严格只读低权限凭证，与主 COURSELENS_API_KEY 完全隔离（仅可拉取脱敏课表与考试 .ics，无法代理教务或读取学号/密码/Cookie）。若链接不慎泄露，请立即运行 `courselens worker calendar rotate` 轮换或 `courselens worker calendar disable` 吊销。';

  static String formatWorkerCalendarConfig({
    required bool json,
    required String workerUrl,
    required CliWorkerCalendarConfig config,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'workerUrl': workerUrl,
        ...config.toJson(),
      });
    }

    final buf = StringBuffer()
      ..writeln('# 云端 WebCAL 只读日历订阅状态')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln(
        '- **订阅状态**: ${config.enabled ? "已启用 (ENABLED)" : "未启用 (DISABLED)"}',
      )
      ..writeln(
        '- **令牌摘要 (tokenHint)**: ${config.tokenHint.isEmpty ? "未签发（运行 `courselens worker calendar enable` 启用）" : config.tokenHint}',
      )
      ..writeln(
        '- **日历名称**: ${config.calendarName.isEmpty ? "CourseLens 课表" : config.calendarName}',
      )
      ..writeln(
        '- **同步学期 (termId)**: ${config.termId.isEmpty ? "-" : config.termId}',
      )
      ..writeln(
        '- **快照更新时间**: ${config.snapshotUpdatedAt ?? "尚未同步（运行 `courselens worker calendar sync` 上传课表与考试）"}',
      )
      ..writeln(
        '- **日程计数**: 课程 ${config.classCount} 门 · 快照考试 ${config.examCount} 场 · 云端巡检合并考试 ${config.mergedMonitorExamCount} 场',
      )
      ..write(
        '- **当前 ETag**: ${config.etag.isEmpty ? "-" : config.etag}',
      );
    return buf.toString();
  }

  static String formatWorkerCalendarToken({
    required bool json,
    required String workerUrl,
    required String action,
    required CliWorkerCalendarTokenResult result,
  }) {
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'action': action,
        'workerUrl': workerUrl,
        ...result.toJson(),
        'securityNote': _calendarTokenSecurityNote,
      });
    }

    final heading = action == 'rotate'
        ? '已轮换云端 WebCAL 只读订阅令牌（旧链接已立即失效）'
        : '已启用云端 WebCAL 只读日历订阅';
    final buf = StringBuffer()
      ..writeln('# $heading')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **令牌摘要**: ${result.tokenHint}')
      ..writeln()
      ..writeln('## Apple / 系统日历一键订阅 (`webcal://`)')
      ..writeln('- **综合（课表 + 考试）**: `${result.webcalUrls.all}`')
      ..writeln('- **仅课表 (`classes`)**: `${result.webcalUrls.classes}`')
      ..writeln('- **仅考试 (`exams`)**: `${result.webcalUrls.exams}`')
      ..writeln()
      ..writeln('## 通用日历订阅地址 (`https://` · Google / Outlook / 飞书等)')
      ..writeln('- **综合（课表 + 考试）**: `${result.urls.all}`')
      ..writeln('- **仅课表 (`classes`)**: `${result.urls.classes}`')
      ..writeln('- **仅考试 (`exams`)**: `${result.urls.exams}`')
      ..writeln()
      ..writeln('> $_calendarTokenSecurityNote')
      ..write('> 如尚未同步课表快照，请接着运行 `courselens worker calendar sync`。');
    return buf.toString();
  }

  static String formatWorkerCalendarSync({
    required bool json,
    required String workerUrl,
    required CalendarSyncPayload payload,
    required CliWorkerCalendarSyncResult result,
    required bool includeExams,
  }) {
    final alarmsEnabled = payload.defaultAlarmsEnabled;
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'workerUrl': workerUrl,
        'calendarName': payload.calendarName,
        'termId': payload.termId,
        'semesterStart': payload.semesterStart.toString(),
        'totalWeeks': payload.totalWeeks,
        'defaultAlarmsEnabled': payload.defaultAlarmsEnabled,
        'defaultAlarmMinutes': payload.defaultAlarmMinutes,
        'alarmsEnabled': alarmsEnabled,
        'includeExams': includeExams,
        ...result.toJson(),
      });
    }

    final alarmDesc = alarmsEnabled
        ? '课前 ${payload.defaultAlarmMinutes} 分钟（考试默认提前 1 天 + 1 小时）'
        : '已关闭默认提醒 (defaultAlarmsEnabled=false，可用 ?alarms=1 临时覆盖)';
    final buf = StringBuffer()
      ..writeln('# 已同步脱敏日历快照至云端 WebCAL')
      ..writeln('- **Worker 网关**: $workerUrl')
      ..writeln('- **日历名称**: ${payload.calendarName}')
      ..writeln(
        '- **同步学期**: ${payload.termId.isEmpty ? "-" : payload.termId} · 开学周一 ${payload.semesterStart} · 共 ${payload.totalWeeks} 周',
      )
      ..writeln(
        '- **同步内容**: 课程 ${result.classCount} 门 · 快照考试 ${result.examCount} 场${includeExams ? "" : " (--no-exams)"} · 云端巡检合并考试 ${result.mergedMonitorExamCount} 场',
      )
      ..writeln('- **默认提醒**: $alarmDesc')
      ..writeln('- **更新时间**: ${result.updatedAt ?? "-"}')
      ..write('- **ETag**: ${result.etag.isEmpty ? "-" : result.etag}');
    return buf.toString();
  }

  static String formatWorkerCalendarDisabled({
    required bool json,
    required String workerUrl,
    required CliWorkerCalendarDeleteResult result,
  }) {
    const message = '已吊销云端 WebCAL 只读订阅令牌并清空日历快照，旧订阅链接已立即失效（HTTP 404）；主 API Key 与教务会话不受影响。';
    if (json) {
      return encodeJson(<String, Object?>{
        'ok': true,
        'workerUrl': workerUrl,
        'enabled': false,
        'cleared': result.cleared,
        'message': message,
      });
    }

    return '# 已关闭云端 WebCAL 日历订阅\n'
        '- **Worker 网关**: $workerUrl\n'
        '- **清理状态**: ${result.cleared ? "已吊销令牌并清空云端快照" : "已完成"}\n'
        '- **说明**: $message';
  }
}
