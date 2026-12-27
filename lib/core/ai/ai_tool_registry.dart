import '../feature_flags.dart';

/// 单个 OpenAI Function Calling 工具定义。
class AiToolDefinition {
  const AiToolDefinition({
    required this.name,
    required this.displayLabel,
    required this.description,
    required this.parametersSchema,
    this.isProposalTool = false,
    this.parallelSafe = false,
  });

  final String name;
  final String displayLabel;
  final String description;
  final Map<String, Object?> parametersSchema;
  final bool isProposalTool;

  /// 是否为可与同轮其他只读工具并发执行的无副作用查询
  /// （选课目录类检索与全部 `propose_*` 提案工具始终串行）。
  final bool parallelSafe;

  Map<String, Object?> toOpenAiJson() => <String, Object?>{
        'type': 'function',
        'function': <String, Object?>{
          'name': name,
          'description': description,
          'parameters': parametersSchema,
        },
      };
}

/// CourseLens AI 助手全套工具注册表（10 个只读查询工具 + 6 个受控写操作提案工具；
/// 抢课功能关闭时默认隐藏 `propose_enqueue_grab`，实际暴露 15 个工具）。
abstract final class AiToolRegistry {
  static const List<AiToolDefinition> allTools = <AiToolDefinition>[
    // ── 只读查询工具（自动执行，无副作用） ──
    AiToolDefinition(
      name: 'get_today_and_tomorrow_briefing',
      parallelSafe: true,
      displayLabel: '今日与明日日程',
      description: '获取今天与明天的课程安排、具体上下课时间、空闲时段以及近期未考考试倒计时。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{},
      },
    ),
    AiToolDefinition(
      name: 'get_schedule',
      parallelSafe: true,
      displayLabel: '课表与冲突检测',
      description: '查询指定教学周或整学期的全部课程（含教务排课、自定义课程、集中实践课与时间冲突列表）。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'week': <String, Object?>{
            'type': 'integer',
            'description': '可选，指定查询第几教学周（1-30）；不传则返回全学期课表概览与当前周课表。',
          },
          'day_of_week': <String, Object?>{
            'type': 'integer',
            'description': '可选，过滤星期几（1=周一 .. 7=周日）。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'get_grades_and_stats',
      parallelSafe: true,
      displayLabel: '成绩与绩点统计',
      description: '查询成绩单、加权平均分、总 GPA、必修绩点、成绩分布和分类学分。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'term': <String, Object?>{
            'type': 'string',
            'description': '可选，按学期标识过滤（例如 2025-2026-1）；为空则返回全部学期。',
          },
          'only_failed_or_low': <String, Object?>{
            'type': 'boolean',
            'description': '可选，设为 true 时仅返回不及格或低于 75 分的薄弱课程。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'simulate_gpa',
      parallelSafe: true,
      displayLabel: 'GPA 推演计算',
      description:
          '使用确定性算法精确计算 GPA 变化：可模拟新增/重修若干门假设课程后的总 GPA，或给定 target_gpa 与 planned_credits 反推未来课程所需的平均绩点。凡涉及 GPA 计算务必调用此工具。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'target_gpa': <String, Object?>{
            'type': 'number',
            'description': '可选，期望达到的目标总 GPA（例如 3.8）。',
          },
          'planned_credits': <String, Object?>{
            'type': 'number',
            'description': '可选，未来计划修读并计入绩点的总学分（例如 18）。',
          },
          'hypothetical_courses': <String, Object?>{
            'type': 'array',
            'description': '可选，拟加入推演的假设课程列表。',
            'items': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'name': <String, Object?>{'type': 'string'},
                'course_code': <String, Object?>{
                  'type': 'string',
                  'description':
                      '可选，模拟重修/补考时填写原成绩单中的课程代码（courseCode），系统将按最优有效成绩规则替换原尝试，避免重复计入学分；新修课程请留空。',
                },
                'is_retake': <String, Object?>{
                  'type': 'boolean',
                  'description': '可选，设为 true 表示重修/刷分模拟（优先按 course_code 匹配，缺省代码时按精确课程名匹配）。',
                },
                'credits': <String, Object?>{'type': 'number'},
                'gpa': <String, Object?>{
                  'type': 'number',
                  'description': '预期绩点（与 score 二选一）',
                },
                'score': <String, Object?>{
                  'type': 'number',
                  'description': '预期百分制分数（与 gpa 二选一）',
                },
              },
              'required': <String>['credits'],
            },
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'get_exams',
      parallelSafe: true,
      displayLabel: '考试安排查询',
      description: '查询考试时间、考场地点、座位号与剩余天数倒计时。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'only_upcoming': <String, Object?>{
            'type': 'boolean',
            'description': '可选，设为 true 仅返回尚未结束的考试。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'get_academic_progress',
      parallelSafe: true,
      displayLabel: '培养方案与学分进度',
      description: '查询培养方案总学分进度、各分类模块已修/应修/剩余学分，以及未修或未通过的计划课程明细。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'category_keyword': <String, Object?>{
            'type': 'string',
            'description': '可选，按模块名称关键词过滤（如「专业必修」「通识」）。',
          },
          'include_courses': <String, Object?>{
            'type': 'boolean',
            'description': '可选，是否附带模块下未修/在读/未通过的课程清单，默认 true。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'get_enrolled_courses',
      parallelSafe: true,
      displayLabel: '已选与置课名单',
      description: '查询指定或当前学期的全天候已选课程与置课名单（含教师、学分、上课时间与选课状态）。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'term': <String, Object?>{
            'type': 'string',
            'description': '可选，指定查询的学期标识（如 2025-2026-1）；留空则查询当前课表学期。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'search_selectable_courses',
      displayLabel: '可选课程与冲突检索',
      description: '在自主选课列表中搜索可选课程及其教学班余量，并自动检测每个教学班是否与当前课表存在时间冲突。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'keyword': <String, Object?>{
            'type': 'string',
            'description': '课程名或课程代码关键词（可选，空则返回当前列表）。',
          },
          'teacher': <String, Object?>{
            'type': 'string',
            'description': '任课教师姓名关键词（可选）。',
          },
          'only_available': <String, Object?>{
            'type': 'boolean',
            'description': '是否仅看仍有余量的教学班，默认 false。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'recommend_conflict_free_courses',
      displayLabel: '无冲突排课推荐',
      description:
          '结合当前课表、已选课程与培养方案学分缺口，按避早八、避晚课、优先有余量等偏好自动筛选彼此不冲突的推荐教学班组合。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'avoid_early_morning': <String, Object?>{
            'type': 'boolean',
            'description': '是否避开第 1-2 节早八课程，默认 false。',
          },
          'avoid_evening': <String, Object?>{
            'type': 'boolean',
            'description': '是否避开第 9 节及以后晚课，默认 false。',
          },
          'only_available': <String, Object?>{
            'type': 'boolean',
            'description': '是否仅推荐当前未满员课程，默认 false。',
          },
          'max_courses': <String, Object?>{
            'type': 'integer',
            'description': '最多推荐几门课（1-8），默认 5。',
          },
        },
      },
    ),
    AiToolDefinition(
      name: 'search_empty_classrooms',
      parallelSafe: true,
      displayLabel: '空教室查询',
      description: '查询指定教学周、星期与节次区间内的空闲教室列表（支持按校区与教学楼关键词筛选）。',
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'week': <String, Object?>{
            'type': 'integer',
            'description': '教学周次（1-30），默认当前教学周。',
          },
          'day_of_week': <String, Object?>{
            'type': 'integer',
            'description': '星期几（1=周一 .. 7=周日），默认今天。',
          },
          'start_period': <String, Object?>{
            'type': 'integer',
            'description': '起始节次（1-12），默认 1。',
          },
          'end_period': <String, Object?>{
            'type': 'integer',
            'description': '结束节次（1-12），默认 2。',
          },
          'campus_name': <String, Object?>{
            'type': 'string',
            'description': '可选，校区名称关键词（如「东校区」「崂山」）。',
          },
          'building': <String, Object?>{
            'type': 'string',
            'description': '可选，教学楼名称关键词。',
          },
        },
      },
    ),

    // ── 受控写操作提案工具（永不直接修改教务或本地数据，仅生成确认卡片） ──
    AiToolDefinition(
      name: 'propose_add_custom_course',
      displayLabel: '生成添加自定义课提案',
      description:
          '向用户提交一张「添加自定义课程到课表」确认卡片（含自动冲突预检）。适用于用户要求手动添课或粘贴补课/会议/活动通知转课表。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'name': <String, Object?>{'type': 'string', 'description': '课程或日程名称'},
          'day': <String, Object?>{
            'type': 'integer',
            'description': '星期几（1=周一 .. 7=周日）',
          },
          'start_period': <String, Object?>{
            'type': 'integer',
            'description': '起始节次（1-12）',
          },
          'end_period': <String, Object?>{
            'type': 'integer',
            'description': '结束节次（1-12）',
          },
          'weeks_text': <String, Object?>{
            'type': 'string',
            'description': '周次文本（例如 1-16周、5-8周、第6周），默认 1-16周',
          },
          'location': <String, Object?>{'type': 'string', 'description': '上课或活动地点'},
          'teacher': <String, Object?>{'type': 'string', 'description': '教师或主讲人'},
        },
        'required': <String>['name', 'day', 'start_period', 'end_period'],
      },
    ),
    AiToolDefinition(
      name: 'propose_batch_add_custom_courses',
      displayLabel: '生成批量导入日程提案',
      description:
          '向用户提交一张「批量导入多门自定义课程/实验排班」合并确认卡片（自动预检与现有课表及批次内部的冲突，零未确认写入）。当用户发送纸质实验课表照片、微信群排班截图或多条课程文本时，优先调用此工具一次性生成批量提案。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'batch_title': <String, Object?>{
            'type': 'string',
            'description': '可选，本批导入的标题（例如「大学物理实验排课」或「实训周排班」）。',
          },
          'courses': <String, Object?>{
            'type': 'array',
            'description': '待批量导入的自定义课程/实验排课条目列表（至少 1 条，最多 30 条）。',
            'items': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'name': <String, Object?>{
                  'type': 'string',
                  'description': '课程、实验项目或日程名称',
                },
                'day': <String, Object?>{
                  'type': 'integer',
                  'description': '星期几（1=周一 .. 7=周日）',
                },
                'start_period': <String, Object?>{
                  'type': 'integer',
                  'description': '起始节次（1-12）',
                },
                'end_period': <String, Object?>{
                  'type': 'integer',
                  'description': '结束节次（1-12）',
                },
                'weeks_text': <String, Object?>{
                  'type': 'string',
                  'description': '周次文本（例如 第5周、1-8周、3,5,7周），默认 1-16周',
                },
                'location': <String, Object?>{
                  'type': 'string',
                  'description': '实验室、教室或活动地点',
                },
                'teacher': <String, Object?>{
                  'type': 'string',
                  'description': '指导教师或主讲人',
                },
              },
              'required': <String>['name', 'day', 'start_period', 'end_period'],
            },
          },
        },
        'required': <String>['courses'],
      },
    ),
    AiToolDefinition(
      name: 'propose_select_course',
      displayLabel: '生成选课确认提案',
      description:
          '向用户提交一张「选课确认卡片」（严守安全硬红线，不会直接发包）。调用前应先用 search_selectable_courses 确认 course_id 与 section_id。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'course_id': <String, Object?>{'type': 'string', 'description': '课程 ID'},
          'section_id': <String, Object?>{
            'type': 'string',
            'description': '教学班 ID（留空时自动选用该课程首个教学班）',
          },
          'reason': <String, Object?>{'type': 'string', 'description': '简短推荐或选课备注'},
        },
        'required': <String>['course_id'],
      },
    ),
    AiToolDefinition(
      name: 'propose_drop_course',
      displayLabel: '生成退课确认提案',
      description: '向用户提交一张高危「退选已选课程确认卡片」（绝不直接退课）。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'course_id_or_name': <String, Object?>{
            'type': 'string',
            'description': '已选课程的 ID、教学班 ID 或课程名称',
          },
          'reason': <String, Object?>{'type': 'string', 'description': '退课说明'},
        },
        'required': <String>['course_id_or_name'],
      },
    ),
    AiToolDefinition(
      name: 'propose_enqueue_grab',
      displayLabel: '生成加入抢课队列提案',
      description:
          '向用户提交一张「加入抢课/捡漏队列确认卡片」。适合满员教学班捡漏（SCAVENGE）、立即执行（IMMEDIATE）或定时开抢（SCHEDULED）。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'course_id': <String, Object?>{'type': 'string', 'description': '课程 ID'},
          'section_id': <String, Object?>{'type': 'string', 'description': '教学班 ID'},
          'mode': <String, Object?>{
            'type': 'string',
            'enum': <String>['SCAVENGE', 'IMMEDIATE', 'SCHEDULED'],
            'description': '抢课模式：SCAVENGE（满员捡漏，默认）、IMMEDIATE（立即）、SCHEDULED（定时）',
          },
          'start_at_iso': <String, Object?>{
            'type': 'string',
            'description':
                '定时模式（SCHEDULED）必填，必须为晚于当前时间的有效 ISO-8601 时间（如 2026-09-01T09:00:00）；非定时模式请勿填写。',
          },
        },
        'required': <String>['course_id'],
      },
    ),
    AiToolDefinition(
      name: 'propose_export_ics',
      displayLabel: '生成导出日历提案',
      description: '向用户提交一张「导出当前课表为 .ics 日历文件」快捷动作卡片。',
      isProposalTool: true,
      parametersSchema: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'note': <String, Object?>{'type': 'string', 'description': '导出备注说明'},
        },
      },
    ),
  ];

  static List<AiToolDefinition> tools({
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) =>
      grabCourseEnabled
          ? allTools
          : allTools
              .where((t) => t.name != 'propose_enqueue_grab')
              .toList(growable: false);

  static List<Map<String, Object?>> toOpenAiToolsJson({
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) =>
      tools(grabCourseEnabled: grabCourseEnabled)
          .map((t) => t.toOpenAiJson())
          .toList(growable: false);

  static String labelFor(String toolName) {
    for (final tool in allTools) {
      if (tool.name == toolName) return tool.displayLabel;
    }
    return toolName;
  }

  static bool isProposalTool(String toolName) {
    for (final tool in allTools) {
      if (tool.name == toolName) return tool.isProposalTool;
    }
    return false;
  }

  static bool isParallelSafe(String toolName) {
    for (final tool in allTools) {
      if (tool.name == toolName) return tool.parallelSafe;
    }
    return false;
  }
}
