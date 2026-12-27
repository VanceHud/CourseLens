import 'dart:convert';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import 'app_controller.dart';

/// 动作提案确认后的执行结果。
class AiActionExecutionResult {
  const AiActionExecutionResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

/// 将纯 Dart AI 工具协议桥接到 [AppController] 的真实/演示教务能力。
///
/// 严守安全硬红线 2：
/// - `executeTool` 中所有 `propose_*` 工具仅校验参数与预检冲突，生成待确认的
///   [AiActionProposal]，绝不直接发起选课/退课/抢课/修改课表写操作；
/// - 只有用户在 UI 卡片（及实连选退课二次弹窗）显式点击确认后，才调用
///   [executeConfirmedProposal]。
class AiAcademicToolBridge implements AiToolExecutor {
  AiAcademicToolBridge(this._app);

  final AppController _app;
  int _idSeq = 0;
  int? _lastOfflineProbeAtMs;
  final Map<String, CourseOffer> _knownOffersById = <String, CourseOffer>{};

  Future<void> _ensureModuleLoadedIfReachable({
    required bool alreadyLoaded,
    required Future<void> Function() loader,
  }) async {
    if (alreadyLoaded || _app.isOfflineReadOnly) return;
    final nowMs = _app.now.millisecondsSinceEpoch;
    if (_app.isServerUnreachable &&
        _lastOfflineProbeAtMs != null &&
        nowMs - _lastOfflineProbeAtMs! < 10000) {
      return;
    }
    await loader();
    if (_app.isServerUnreachable) {
      _lastOfflineProbeAtMs = _app.now.millisecondsSinceEpoch;
    } else {
      _lastOfflineProbeAtMs = null;
    }
  }

  Map<String, Object?> _buildSourceMetadata({
    required bool hasLoaded,
    AcademicCacheKind? cacheKind,
    String? subKey,
  }) {
    if (_app.isDemoMode) {
      return const <String, Object?>{'dataSource': 'demo'};
    }
    final ageLabel = cacheKind == null
        ? null
        : _app.formatCacheAgeLabel(cacheKind, subKey: subKey);
    if (_app.isOfflineReadOnly || _app.isServerUnreachable) {
      if (hasLoaded) {
        return <String, Object?>{
          'dataSource': 'local_cache',
          'cacheAge': ?ageLabel,
          'offlineNotice':
              '当前无法连接学校教务系统，以下结果来自本机已保存的离线缓存快照${ageLabel != null ? "（$ageLabel）" : ""}。',
        };
      }
      return const <String, Object?>{
        'dataSource': 'offline_uncached',
        'offlineNotice':
            '当前无法连接学校教务系统（离线或未接入校园网 VPN），且本机尚无该模块的离线缓存数据；请如实告知用户当前离线无法拉取，切勿误答“没有课程/没有成绩/没有考试”。',
      };
    }
    return <String, Object?>{
      'dataSource': 'live',
      'cacheAge': ?ageLabel,
    };
  }

  String _nextUniqueId(String prefix, [String salt = '']) {
    _idSeq += 1;
    final ts = _app.now.millisecondsSinceEpoch;
    final cleanSalt = salt.trim();
    if (cleanSalt.isEmpty) {
      return '$prefix-$ts-$_idSeq';
    }
    final hash = AiEndpointProfile.deriveId('$ts|$_idSeq|$cleanSalt')
        .replaceFirst('ai_', '');
    return '$prefix-$ts-$_idSeq-$hash';
  }

  void _rememberOffers(Iterable<CourseOffer> offers) {
    for (final offer in offers) {
      _knownOffersById[offer.id] = offer;
    }
  }

  CourseOffer? _findOffer(String courseIdOrName) {
    final key = courseIdOrName.trim();
    if (key.isEmpty) return null;
    final fromPage = _app.courseOffers
        .where((o) => o.id == key || o.name == key)
        .firstOrNull;
    if (fromPage != null) return fromPage;
    return _knownOffersById[key] ??
        _knownOffersById.values.where((o) => o.name == key).firstOrNull;
  }

  @override
  Future<AiToolExecutionResult> executeTool(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return switch (name) {
      'get_today_and_tomorrow_briefing' => _getDailyBriefing(),
      'get_schedule' => _getSchedule(arguments),
      'get_grades_and_stats' => _getGrades(arguments),
      'simulate_gpa' => _simulateGpa(arguments),
      'get_exams' => _getExams(arguments),
      'get_academic_progress' => _getAcademicProgress(arguments),
      'get_enrolled_courses' => _getEnrolledCourses(arguments),
      'search_selectable_courses' => _searchSelectableCourses(arguments),
      'recommend_conflict_free_courses' =>
        _recommendConflictFreeCourses(arguments),
      'search_empty_classrooms' => _searchEmptyClassrooms(arguments),
      'propose_add_custom_course' => _proposeAddCustomCourse(arguments),
      'propose_batch_add_custom_courses' =>
        _proposeBatchAddCustomCourses(arguments),
      'propose_select_course' => _proposeSelectCourse(arguments),
      'propose_drop_course' => _proposeDropCourse(arguments),
      'propose_enqueue_grab' => _proposeEnqueueGrab(arguments),
      'propose_export_ics' => _proposeExportIcs(arguments),
      _ => AiToolExecutionResult(
          outputJson: jsonEncode(<String, Object?>{
            'error': '未知工具：$name',
          }),
          summary: '未知工具 $name',
          isError: true,
        ),
    };
  }

  @override
  Future<String> buildFallbackContextSnapshot() async {
    if (!_app.hasLoadedSchedule && !_app.isDemoMode) {
      await _ensureModuleLoadedIfReachable(
        alreadyLoaded: _app.hasLoadedSchedule,
        loader: _app.loadSchedule,
      );
    }
    final briefing = AiAcademicAnalytics.buildDailyBriefing(
      now: _app.now,
      semesterStart: _app.semesterStart,
      totalWeeks: _app.totalWeeks,
      allEntries: _app.displayIcsEntries,
      periodTimes: _app.periodTimes,
      exams: _app.exams,
      dateOverrides: _app.scheduleOverrides,
    );
    final snapshot = <String, Object?>{
      ..._buildSourceMetadata(
        hasLoaded: _app.hasLoadedSchedule || _app.customCourses.isNotEmpty,
        cacheKind: AcademicCacheKind.schedule,
        subKey: _app.scheduleTermId,
      ),
      'briefing': briefing,
      'gradeSummary': <String, Object?>{
        'gpa': _app.gradeSummary.gpaText,
        'weightedAverageScore': _app.gradeSummary.weightedAverageScore,
        'compulsoryGpa': _app.gradeSummary.compulsoryGpa,
        'earnedCredits': _app.gradeSummary.creditsText,
        'courseCount': _app.gradeSummary.courseCount,
      },
      'scheduleCourseCount': _app.schedule.entries.length,
      'customCourseCount': _app.customCourses.length,
    };
    return jsonEncode(snapshot);
  }

  Future<AiToolExecutionResult> _getDailyBriefing() async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedSchedule,
      loader: _app.loadSchedule,
    );
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedExams,
      loader: _app.loadExams,
    );
    final data = <String, Object?>{
      ..._buildSourceMetadata(
        hasLoaded: _app.hasLoadedSchedule || _app.customCourses.isNotEmpty,
        cacheKind: AcademicCacheKind.schedule,
        subKey: _app.scheduleTermId,
      ),
      ...AiAcademicAnalytics.buildDailyBriefing(
        now: _app.now,
        semesterStart: _app.semesterStart,
        totalWeeks: _app.totalWeeks,
        allEntries: _app.displayIcsEntries,
        periodTimes: _app.periodTimes,
        exams: _app.exams,
        dateOverrides: _app.scheduleOverrides,
      ),
    };
    final today = data['today'] as Map<String, Object?>;
    final tomorrow = data['tomorrow'] as Map<String, Object?>;
    final exams = data['upcomingExams'] as List<Object?>;
    return AiToolExecutionResult(
      outputJson: jsonEncode(data),
      summary:
          '今日 ${today['classCount']} 节课 · 明日 ${tomorrow['classCount']} 节课 · 近期考试 ${exams.length} 场',
    );
  }

  Future<AiToolExecutionResult> _getSchedule(Map<String, dynamic> args) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedSchedule,
      loader: _app.loadSchedule,
    );
    final reqWeek = (args['week'] as num?)?.toInt();
    final reqDay = (args['day_of_week'] as num?)?.toInt();
    final allIcs = _app.displayIcsEntries;
    final periodMap = <int, PeriodTime>{
      for (final p in _app.periodTimes) p.period: p,
    };

    final filtered = allIcs.where((e) {
      if (reqWeek != null && !e.weeks.contains(reqWeek)) return false;
      if (reqDay != null && e.day != reqDay) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        final d = a.day.compareTo(b.day);
        return d != 0 ? d : a.startPeriod.compareTo(b.startPeriod);
      });

    final conflicts = ScheduleConflicts.find(allIcs);
    final conflictTexts = <String>[
      for (final c in conflicts)
        '${AiAcademicAnalytics.weekdayLabels[(c.day - 1).clamp(0, 6)]}：'
            '「${allIcs[c.firstIndex].name}」与「${allIcs[c.secondIndex].name}」在 ${c.weeksText} 冲突',
    ];

    final payload = <String, Object?>{
      ..._buildSourceMetadata(
        hasLoaded: _app.hasLoadedSchedule || _app.customCourses.isNotEmpty,
        cacheKind: AcademicCacheKind.schedule,
        subKey: _app.scheduleTermId,
      ),
      'termId': _app.scheduleTermId,
      'currentWeek': _app.actualCurrentWeek ?? _app.currentWeek,
      'totalWeeks': _app.totalWeeks,
      'filterWeek': reqWeek,
      'filterDay': reqDay,
      'courseCount': filtered.length,
      'courses': <Map<String, Object?>>[
        for (final e in filtered)
          <String, Object?>{
            'name': e.name,
            'day': AiAcademicAnalytics.weekdayLabels[(e.day - 1).clamp(0, 6)],
            'dayNumber': e.day,
            'periods': '${e.startPeriod}-${e.endPeriod}节',
            'clock': _clockSpan(e.startPeriod, e.endPeriod, periodMap),
            'weeks': e.weeksText.isEmpty ? e.weeks.join(',') : e.weeksText,
            'location': e.location,
            'teacher': e.teacher,
          },
      ],
      'practicalCourses': <Map<String, Object?>>[
        for (final p in _app.practicalCourses)
          <String, Object?>{
            'name': p.name,
            'teacher': p.teacher,
            'credits': p.credits,
            'weeksText': p.weeksText,
            'summary': p.summary,
          },
      ],
      'customCourseCount': _app.customCourses.length,
      'conflicts': conflictTexts,
    };

    return AiToolExecutionResult(
      outputJson: jsonEncode(payload),
      summary: reqWeek != null
          ? '第 $reqWeek 周共 ${filtered.length} 条排课，冲突 ${conflictTexts.length} 处'
          : '全学期共 ${filtered.length} 条排课、${_app.practicalCourses.length} 门实践课',
    );
  }

  Future<AiToolExecutionResult> _getGrades(Map<String, dynamic> args) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedGrades,
      loader: _app.loadGrades,
    );
    final termFilter = (args['term'] as String? ?? '').trim();
    final onlyLow = args['only_failed_or_low'] == true;

    final rawGrades = _app.gradeReport.grades.where((g) {
      if (termFilter.isNotEmpty && g.term.trim() != termFilter) return false;
      if (onlyLow) {
        final s = GradeMath.effectiveScore(g);
        if (s != null && s >= 75.0 && GradeMath.isPassed(g)) return false;
      }
      return true;
    }).toList(growable: false);

    final scopedReport = termFilter.isEmpty
        ? _app.gradeReport
        : GradeReport(grades: rawGrades);
    final summary = GradeMath.summarize(scopedReport);

    final payload = <String, Object?>{
      ..._buildSourceMetadata(
        hasLoaded: _app.hasLoadedGrades,
        cacheKind: AcademicCacheKind.grades,
      ),
      'termFilter': termFilter.isEmpty ? '全部学期' : termFilter,
      'summary': <String, Object?>{
        'gpa': summary.gpaText,
        'weightedAverageScore': summary.weightedAverageScore,
        'compulsoryGpa': summary.compulsoryGpa,
        'earnedCredits': summary.creditsText,
        'attemptedCredits': GradeMath.formatFixed(summary.attemptedCredits, 1),
        'courseCount': summary.courseCount,
        'distribution': <String, int>{
          'excellent90Plus': summary.excellent,
          'good80To89': summary.good,
          'medium70To79': summary.medium,
          'pass60To69': summary.pass,
          'failing': summary.failing,
        },
        'creditsByCategory': summary.creditsByCategory,
      },
      'grades': <Map<String, Object?>>[
        for (final g in rawGrades)
          <String, Object?>{
            'name': g.name,
            'courseCode': g.courseCode,
            'term': g.term,
            'score': g.score,
            'credits': g.credits,
            'gradePoint': g.gradePoint,
            'category': g.category,
            'examNature': g.examNature,
            if (g.subItems.isNotEmpty)
              'subItems': <Map<String, String>>[
                for (final sub in g.subItems)
                  <String, String>{'name': sub.name, 'score': sub.score},
              ],
          },
      ],
    };

    return AiToolExecutionResult(
      outputJson: jsonEncode(payload),
      summary: '共 ${rawGrades.length} 条成绩，GPA ${summary.gpaText}，已获学分 ${summary.creditsText}',
    );
  }

  Future<AiToolExecutionResult> _simulateGpa(Map<String, dynamic> args) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedGrades,
      loader: _app.loadGrades,
    );
    final targetGpa = (args['target_gpa'] as num?)?.toDouble();
    final plannedCredits = (args['planned_credits'] as num?)?.toDouble();
    final rawHypo = args['hypothetical_courses'];
    final courses = <GpaSimulationCourse>[];
    if (rawHypo is List) {
      for (final item in rawHypo) {
        if (item is! Map) continue;
        final credits = (item['credits'] as num?)?.toDouble() ?? 0.0;
        final courseCode = (item['course_code'] as String? ?? '').trim();
        final isRetake = item['is_retake'] == true;
        if (credits <= 0 && courseCode.isEmpty && !isRetake) continue;
        courses.add(
          GpaSimulationCourse(
            name: (item['name'] as String? ?? '假设课程').trim(),
            credits: credits,
            gpa: (item['gpa'] as num?)?.toDouble(),
            score: (item['score'] as num?)?.toDouble(),
            courseCode: courseCode.isEmpty ? null : courseCode,
            isRetake: isRetake,
          ),
        );
      }
    }

    final result = AiAcademicAnalytics.simulateGpa(
      report: _app.gradeReport,
      hypotheticalCourses: courses,
      targetGpa: targetGpa,
      plannedCredits: plannedCredits,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(result.toJson()),
      summary:
          '当前 GPA ${GradeMath.formatFixed(result.currentGpa, 2)} -> 推演 ${GradeMath.formatFixed(result.simulatedGpa, 2)}',
    );
  }

  Future<AiToolExecutionResult> _getExams(Map<String, dynamic> args) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedExams,
      loader: _app.loadExams,
    );
    final onlyUpcoming = args['only_upcoming'] == true;
    final today = _app.now;
    final todayDays =
        CivilDate.daysFromCivil(today.year, today.month, today.day);

    final list = <Map<String, Object?>>[];
    for (final exam in _app.exams) {
      final parsed = ExamDates.of(exam);
      final daysLeft = parsed == null
          ? null
          : CivilDate.daysFromCivil(parsed.$1, parsed.$2, parsed.$3) -
              todayDays;
      if (onlyUpcoming && daysLeft != null && daysLeft < 0) continue;
      list.add(<String, Object?>{
        'name': exam.name,
        'time': exam.time,
        'location': exam.location,
        'seat': exam.seat,
        'campus': exam.campus,
        'termId': exam.termId,
        'examMethod': exam.examMethod,
        'daysLeft': daysLeft,
      });
    }
    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        ..._buildSourceMetadata(
          hasLoaded: _app.hasLoadedExams,
          cacheKind: AcademicCacheKind.exams,
        ),
        'count': list.length,
        'exams': list,
      }),
      summary: '共查到 ${list.length} 场考试安排',
    );
  }

  Future<AiToolExecutionResult> _getAcademicProgress(
    Map<String, dynamic> args,
  ) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedAcademicProgress,
      loader: _app.loadAcademicProgress,
    );
    final progress = _app.academicProgress;
    if (progress == null) {
      final isOffline = _app.isOfflineReadOnly || _app.isServerUnreachable;
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          ..._buildSourceMetadata(
            hasLoaded: false,
            cacheKind: AcademicCacheKind.academicProgress,
          ),
          'available': false,
          'message': isOffline
              ? '当前处于离线或无法连接教务系统状态，且本机尚未缓存学业修读进度数据；请提示用户联网后再查询。'
              : '当前学校或账号暂无培养方案与学业进度数据（仅支持新正方 N105515 模块或演示模式）。',
        }),
        summary: isOffline ? '离线且无学业进度缓存' : '暂无培养方案数据',
      );
    }

    final keyword = (args['category_keyword'] as String? ?? '').trim();
    final includeCourses = args['include_courses'] != false;

    final matchedCats = progress.categories.where((c) {
      if (keyword.isEmpty) return true;
      return c.name.contains(keyword);
    }).toList(growable: false);

    // 针对最多 4 个命中的叶子模块按需懒加载计划课程明细（离线时跳过网络等待）。
    if (includeCourses && !_app.isOfflineReadOnly && !_app.isServerUnreachable) {
      var fetchedCount = 0;
      for (final cat in matchedCats) {
        if (!cat.isLeaf) continue;
        if (_app.planCoursesByCategory.containsKey(cat.id)) continue;
        if (fetchedCount >= 4) break;
        fetchedCount += 1;
        await _app.loadAcademicProgressCourses(cat.id);
        if (_app.isServerUnreachable) break;
      }
    }

    final payload = <String, Object?>{
      ..._buildSourceMetadata(
        hasLoaded: true,
        cacheKind: AcademicCacheKind.academicProgress,
      ),
      'officialGpa': progress.officialGpa,
      'totalCourses': progress.totalCourses,
      'passedCourses': progress.passedCourses,
      'inProgressCourses': progress.inProgressCourses,
      'unstudiedCourses': progress.unstudiedCourses,
      'failedCourses': progress.failedCourses,
      'categories': <Map<String, Object?>>[
        for (final cat in matchedCats)
          <String, Object?>{
            'id': cat.id,
            'name': cat.name,
            'isLeaf': cat.isLeaf,
            'earnedCredits': cat.earnedCredits,
            'requiredCredits': cat.requiredCredits,
            'remainingCredits': cat.remainingCredits,
            'passed': cat.passed,
            if (includeCourses && _app.planCoursesByCategory.containsKey(cat.id))
              'courses': <Map<String, Object?>>[
                for (final c in _app.planCoursesByCategory[cat.id]!)
                  <String, Object?>{
                    'courseCode': c.courseCode,
                    'courseName': c.courseName,
                    'credits': c.credits,
                    'status': c.status.label,
                    'recommendedTerm': c.recommendedTerm,
                    if (c.maxScore.isNotEmpty) 'maxScore': c.maxScore,
                    if (c.gpa.isNotEmpty) 'gpa': c.gpa,
                  },
              ],
          },
      ],
    };

    return AiToolExecutionResult(
      outputJson: jsonEncode(payload),
      summary:
          '已通过 ${progress.passedCourses}/${progress.totalCourses} 门，未修 ${progress.unstudiedCourses} 门',
    );
  }

  Future<AiToolExecutionResult> _getEnrolledCourses(
    Map<String, dynamic> args,
  ) async {
    final requestedTerm = (args['term'] as String? ?? '').trim();
    final queried = await _app.queryEnrolledCoursesForAi(
      termId: requestedTerm.isEmpty ? null : requestedTerm,
    );
    final list = queried.courses;
    final actualTerm = queried.termId;
    final hasCachedOrLoaded = list.isNotEmpty || _app.hasLoadedEnrolledCourses;
    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        ..._buildSourceMetadata(
          hasLoaded: hasCachedOrLoaded,
          cacheKind: AcademicCacheKind.enrolledCourses,
          subKey: actualTerm,
        ),
        'termId': actualTerm,
        'count': list.length,
        'enrolledCourses': <Map<String, Object?>>[
          for (final c in list)
            <String, Object?>{
              'courseCode': c.courseCode,
              'courseName': c.courseName,
              'teachingClass': c.teachingClass,
              'teacher': c.teacher,
              'credits': c.credits,
              'scheduleText': c.scheduleText,
              'location': c.location,
              'category': c.category,
              'selectionStatus': c.selectionStatus,
            },
        ],
      }),
      summary:
          '${actualTerm.isEmpty ? "当前学期" : actualTerm} 已选/置课共 ${list.length} 门',
    );
  }

  Future<AiToolExecutionResult> _searchSelectableCourses(
    Map<String, dynamic> args,
  ) async {
    await _ensureModuleLoadedIfReachable(
      alreadyLoaded: _app.hasLoadedCourseCatalog,
      loader: _app.ensureCourseCatalogLoaded,
    );
    if (!_app.hasLoadedCourseCatalog &&
        (_app.isOfflineReadOnly || _app.isServerUnreachable)) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'dataSource': 'offline_uncached',
          'available': false,
          'message':
              '当前处于离线状态或无法连接教务选课服务器，无法检索实时可选课程与余量；但你可以调用 get_enrolled_courses 查看本地已缓存的已选课程名单。',
        }),
        summary: '当前离线，无法获取实时可选课程目录',
      );
    }
    if (_app.selectionRoundClosed) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'selectionRoundClosed': true,
          'message': _app.selectionClosedMessage.isEmpty
              ? '当前不在选课开放阶段，暂无可选课程列表。'
              : _app.selectionClosedMessage,
        }),
        summary: '当前选课通道未开放',
      );
    }

    final keyword = (args['keyword'] as String? ?? '').trim();
    final teacher = (args['teacher'] as String? ?? '').trim();
    final onlyAvailable = args['only_available'] == true;

    final fetchedOffers = await _app.querySelectableCoursesForAi(
      keyword: keyword,
      teacher: teacher,
      onlyAvailable: onlyAvailable,
    );
    _rememberOffers(fetchedOffers);

    final existingSchedule = _app.displayIcsEntries;

    // 结果上限按过滤后的课程计数，使满员课程不会挤占名额；
    // 教学班明细拉取另设上限以控制教务请求量，并按教学班粒度应用 only_available。
    const maxResults = 12;
    const maxSectionFetches = 8;
    var sectionFetches = 0;
    var checkedOffers = 0;
    final results = <Map<String, Object?>>[];
    for (final offer in fetchedOffers) {
      if (results.length >= maxResults) break;
      checkedOffers += 1;
      var sections = _app.sectionsByCourse[offer.id];
      // 仅当拿到非空教学班列表时才视为已核实；跳过拉取或教务返回空列表时，
      // 不得以课程 ID 冒充教学班 ID 输出。
      var lookupSkipped = false;
      if (sections == null || sections.isEmpty) {
        if (sectionFetches < maxSectionFetches) {
          sectionFetches += 1;
          sections = await _app.loadSectionsForCourse(offer.id);
        } else {
          lookupSkipped = true;
        }
      }
      final sectionsVerified = sections != null && sections.isNotEmpty;
      final effectiveSections = (sections != null && sections.isNotEmpty)
          ? sections
          : <CourseSection>[
              CourseSection(
                id: offer.id,
                courseId: offer.id,
                name: offer.name,
                teacher: offer.teacher,
                time: offer.time,
                location: offer.location,
                capacity: offer.capacity,
                selected: offer.selected,
              ),
            ];
      final inspected = <SectionConflictReport>[
        for (final sec in effectiveSections)
          AiAcademicAnalytics.inspectSection(
            offer: offer,
            section: sec,
            existingSchedule: existingSchedule,
            defaultTotalWeeks: _app.totalWeeks,
          ),
      ];
      final filteredSections = onlyAvailable
          ? inspected.where((r) => !r.isFull).toList(growable: false)
          : inspected;
      if (onlyAvailable && filteredSections.isEmpty) {
        continue;
      }
      results.add(<String, Object?>{
        'courseId': offer.id,
        'courseName': offer.name,
        'credits': offer.credit,
        'sectionsVerified': sectionsVerified,
        if (!sectionsVerified)
          'sectionLookup': lookupSkipped ? 'skipped' : 'empty',
        if (sectionsVerified)
          'sections': filteredSections
              .map((r) => r.toJson())
              .toList(growable: false)
        else
          'courseLevelInfo': filteredSections.first.toJson()
            ..remove('sectionId')
            ..remove('sectionName'),
      });
    }

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'count': results.length,
        'matchedCandidates': fetchedOffers.length,
        'checkedCandidates': checkedOffers,
        'truncated': checkedOffers < fetchedOffers.length,
        if (results.any((r) => r['sectionsVerified'] == false))
          'unverifiedNote': _app.isGrabFeatureEnabled
              ? 'sectionsVerified=false 的课程仅有课程级信息且无教学班 ID：'
                  'sectionLookup=skipped 表示超出本次拉取上限，如需选课/抢课请以该课程名或编号作为 keyword 重新检索以获取真实教学班 ID；'
                  'sectionLookup=empty 表示教务未返回任何教学班，暂无法为其生成选课/抢课提案。'
              : 'sectionsVerified=false 的课程仅有课程级信息且无教学班 ID：'
                  'sectionLookup=skipped 表示超出本次拉取上限，如需选课请以该课程名或编号作为 keyword 重新检索以获取真实教学班 ID；'
                  'sectionLookup=empty 表示教务未返回任何教学班，暂无法为其生成选课提案。',
        'selectedCourses': <Map<String, String>>[
          for (final s in _app.selectedCourses)
            <String, String>{
              'id': s.id,
              'courseId': s.courseId,
              'sectionId': s.sectionId,
              'name': s.name,
              'teacher': s.teacher,
              'time': s.time,
            },
        ],
        'courses': results,
      }),
      summary: '检索到 ${results.length} 门可选课程并完成课表冲突检测',
    );
  }

  Future<AiToolExecutionResult> _recommendConflictFreeCourses(
    Map<String, dynamic> args,
  ) async {
    if (!_app.hasLoadedSchedule) {
      await _app.loadSchedule();
    }
    await _app.ensureCourseCatalogLoaded();
    if (!_app.hasLoadedAcademicProgress) {
      await _app.loadAcademicProgress();
    }
    if (_app.selectionRoundClosed) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'selectionRoundClosed': true,
          'message': _app.selectionClosedMessage.isEmpty
              ? '当前不在选课开放阶段，无法拉取实时可选教学班。'
              : _app.selectionClosedMessage,
        }),
        summary: '当前不在选课阶段',
      );
    }

    // 在实连首次调用时同步补齐尚未缓存的培养方案末级模块课程清单，确保推荐排序准确识别未修学分缺口。
    final progress = _app.academicProgress;
    Set<String>? unmetLeafIds;
    if (progress != null) {
      final unmetLeaves = progress.categories
          .where((c) => c.isLeaf && (!c.passed || (c.remainingCredits ?? 0) > 0))
          .toList(growable: false);
      unmetLeafIds = <String>{for (final c in unmetLeaves) c.id};
      final otherLeaves = progress.categories
          .where((c) => c.isLeaf && c.passed && (c.remainingCredits ?? 0) <= 0)
          .toList(growable: false);
      final orderedLeaves = <CreditCategoryNode>[
        ...unmetLeaves,
        ...otherLeaves,
      ];
      var fetchedCategories = 0;
      for (final cat in orderedLeaves) {
        if (_app.planCoursesByCategory.containsKey(cat.id)) continue;
        if (fetchedCategories >= 12) break;
        fetchedCategories += 1;
        await _app.loadAcademicProgressCourses(cat.id);
      }
    }

    final avoidEarly = args['avoid_early_morning'] == true;
    final avoidEvening = args['avoid_evening'] == true;
    final onlyAvailable = args['only_available'] == true;
    final maxCourses = ((args['max_courses'] as num?)?.toInt() ?? 5).clamp(1, 8);

    final candidateOffers = await _app.querySelectableCoursesForAi();
    _rememberOffers(candidateOffers);

    // 拉取前 10 门候选课的教学班详情以便精准冲突分析。
    final sectionsMap = <String, List<CourseSection>>{
      ..._app.sectionsByCourse,
    };
    for (final offer in candidateOffers.take(10)) {
      if ((sectionsMap[offer.id] ?? const <CourseSection>[]).isEmpty) {
        final loaded = await _app.loadSectionsForCourse(offer.id);
        if (loaded.isNotEmpty) {
          sectionsMap[offer.id] = loaded;
        }
      }
    }

    final selectedIds = <String>{
      for (final s in _app.selectedCourses)
        if (s.courseId.isNotEmpty) s.courseId,
    };

    // 学分缺口加分只计入未满足的末级模块课程，已达标模块中的未修选修课仅作普通候选。
    final gapIds = unmetLeafIds;
    final gapPlanCourses = gapIds == null
        ? _app.planCoursesByCategory
        : <String, List<PlanCourseEntry>>{
            for (final e in _app.planCoursesByCategory.entries)
              if (gapIds.contains(e.key)) e.key: e.value,
          };

    final recommended = AiAcademicAnalytics.recommendConflictFreeCourses(
      offers: candidateOffers,
      sectionsByCourse: sectionsMap,
      existingSchedule: _app.displayIcsEntries,
      planCoursesByCategory: gapPlanCourses,
      alreadySelectedCourseIds: selectedIds,
      avoidEarlyMorning: avoidEarly,
      avoidEvening: avoidEvening,
      onlyAvailable: onlyAvailable,
      maxRecommendations: maxCourses,
      defaultTotalWeeks: _app.totalWeeks,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'preferences': <String, Object?>{
          'avoidEarlyMorning': avoidEarly,
          'avoidEvening': avoidEvening,
          'onlyAvailable': onlyAvailable,
        },
        'recommendedCount': recommended.length,
        'recommendations':
            recommended.map((r) => r.toJson()).toList(growable: false),
      }),
      summary: '已筛出 ${recommended.length} 门彼此无冲突的推荐教学班',
    );
  }

  Future<AiToolExecutionResult> _searchEmptyClassrooms(
    Map<String, dynamic> args,
  ) async {
    if (_app.isOfflineReadOnly) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(const <String, Object?>{
          'dataSource': 'offline_uncached',
          'available': false,
          'message': '当前处于离线只读缓存模式，空闲教室属于教务实时动态数据，需连接教务系统后才能查询。',
        }),
        summary: '离线模式无法实时查询空教室',
      );
    }
    await _app.loadEmptyClassroomFilters();
    final week = ((args['week'] as num?)?.toInt() ??
            _app.actualCurrentWeek ??
            _app.currentWeek)
        .clamp(1, 30);
    final day = ((args['day_of_week'] as num?)?.toInt() ?? _app.now.weekday)
        .clamp(1, 7);
    final startPeriod = ((args['start_period'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final endPeriod =
        ((args['end_period'] as num?)?.toInt() ?? (startPeriod + 1))
            .clamp(startPeriod, 12);
    final campusName = (args['campus_name'] as String? ?? '').trim();
    final building = (args['building'] as String? ?? '').trim();

    var campusId = '';
    if (campusName.isNotEmpty) {
      final matched = _app.effectiveCampuses
          .where((c) => c.name.contains(campusName))
          .firstOrNull;
      if (matched != null) campusId = matched.id;
    }

    final rooms = await _app.searchEmptyClassrooms(
      EmptyClassroomQuery(
        campusId: campusId,
        week: week,
        dayOfWeek: day,
        startPeriod: startPeriod,
        endPeriod: endPeriod,
        building: building,
      ),
    );

    if (!_app.isDemoMode && _app.isServerUnreachable && rooms.isEmpty) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(const <String, Object?>{
          'dataSource': 'offline_uncached',
          'available': false,
          'message': '当前无法连接学校教务系统查询实时空闲教室，请检查网络或校园网 VPN 后重试。',
        }),
        summary: '无法连接教务查询空教室',
      );
    }

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'query': <String, Object?>{
          'week': week,
          'day': AiAcademicAnalytics.weekdayLabels[(day - 1).clamp(0, 6)],
          'periods': '$startPeriod-$endPeriod节',
          'campus': campusName.isEmpty ? '全部校区' : campusName,
          'building': building,
        },
        'count': rooms.length,
        'classrooms': <Map<String, Object?>>[
          for (final r in rooms.take(25))
            <String, Object?>{
              'name': r.name,
              'building': r.building,
              'campus': r.campus,
              'type': r.type,
              'seats': r.seats,
            },
        ],
      }),
      summary: '第 $week 周${AiAcademicAnalytics.weekdayLabels[day - 1]} $startPeriod-$endPeriod 节共 ${rooms.length} 间空教室',
    );
  }

  // ── 受控写操作提案工具（零直接副作用） ──

  AiToolExecutionResult _proposeAddCustomCourse(Map<String, dynamic> args) {
    final name = (args['name'] as String? ?? '').trim();
    if (name.isEmpty) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{'error': '缺少课程名称 name'}),
        summary: '参数不完整：缺少课程名称',
        isError: true,
      );
    }
    final day = ((args['day'] as num?)?.toInt() ?? 1).clamp(1, 7);
    final startPeriod = ((args['start_period'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final endPeriod =
        ((args['end_period'] as num?)?.toInt() ?? startPeriod).clamp(startPeriod, 12);
    final weeksText = (args['weeks_text'] as String? ?? '').trim().isEmpty
        ? '1-16周'
        : (args['weeks_text'] as String).trim();
    final location = (args['location'] as String? ?? '').trim();
    final teacher = (args['teacher'] as String? ?? '').trim();

    final id = _nextUniqueId(
      'ai-custom',
      '$name|$day|$startPeriod|$endPeriod|$weeksText|$location',
    );
    final draft = CustomCourseItem(
      id: id,
      name: name,
      teacher: teacher,
      location: location,
      day: day,
      startPeriod: startPeriod,
      endPeriod: endPeriod,
      weeksText: weeksText,
    );
    final conflicts = _app.previewCustomCourseConflicts(draft);
    final warnings = <String>[
      if (conflicts.isNotEmpty) '与当前课表存在 ${conflicts.length} 处时间重叠，请确认后再添加',
    ];
    final dayLabel = AiAcademicAnalytics.weekdayLabels[day - 1];
    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-custom', '$name|$id'),
      kind: AiActionKind.addCustomCourse,
      title: '添加自定义课程：$name',
      subtitle: '$dayLabel 第$startPeriod-$endPeriod节 · $weeksText',
      details: <String, String>{
        '课程名称': name,
        '上课时间': '$dayLabel 第$startPeriod-$endPeriod节',
        '周次': weeksText,
        if (location.isNotEmpty) '地点': location,
        if (teacher.isNotEmpty) '教师/主讲': teacher,
      },
      payload: draft.toJson(),
      warnings: warnings,
    );
    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'conflictCount': conflicts.length,
        'note': '已生成「添加自定义课程」确认卡片，请提示用户点击卡片上的确认按钮后生效。',
      }),
      summary: '已生成「添加 $name」确认卡片',
      proposal: proposal,
    );
  }

  AiToolExecutionResult _proposeBatchAddCustomCourses(
    Map<String, dynamic> args,
  ) {
    final rawCourses = args['courses'];
    if (rawCourses is! List || rawCourses.isEmpty) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '参数 courses 必须是非空数组（至少包含 1 条课程或实验排班）。',
        }),
        summary: '批量导入参数为空',
        isError: true,
      );
    }

    final batchTitle = (args['batch_title'] as String? ?? '').trim();
    final drafts = <CustomCourseItem>[];
    for (final raw in rawCourses.take(30)) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final name = (item['name'] as String? ?? '').trim();
      if (name.isEmpty) continue;
      final day = ((item['day'] as num?)?.toInt() ?? 1).clamp(1, 7);
      final startP = ((item['start_period'] as num?)?.toInt() ?? 1).clamp(1, 12);
      final endP = ((item['end_period'] as num?)?.toInt() ?? startP)
          .clamp(startP, 12);
      final weeksRaw = (item['weeks_text'] as String? ?? '').trim();
      final weeksText = weeksRaw.isEmpty ? '1-16周' : weeksRaw;
      final location = (item['location'] as String? ?? '').trim();
      final teacher = (item['teacher'] as String? ?? '').trim();
      final id = _nextUniqueId(
        'ai-batch-custom',
        '$name|$day|$startP|$endP|$weeksText|$location',
      );
      drafts.add(
        CustomCourseItem(
          id: id,
          name: name,
          teacher: teacher,
          location: location,
          day: day,
          startPeriod: startP,
          endPeriod: endP,
          weeksText: weeksText,
        ),
      );
    }

    if (drafts.isEmpty) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '未能从 courses 中解析出任何有效的课程条目（请确保包含 name、day、start_period、end_period）。',
        }),
        summary: '未解析到有效课程条目',
        isError: true,
      );
    }

    final conflicts = _app.previewBatchCustomCourseConflicts(drafts);
    final warnings = <String>[
      if (conflicts.isNotEmpty)
        '检测到 ${conflicts.length} 处时间冲突（含现有课表或批次内部重叠），可在下方逐条核对/微调后再确认导入',
    ];
    final effectiveTitle = batchTitle.isNotEmpty
        ? '批量导入：$batchTitle'
        : '批量导入 ${drafts.length} 条课程/实验日程';
    final previewNames = drafts.take(3).map((d) => d.name).join('、');
    final subtitle = drafts.length > 3
        ? '共 ${drafts.length} 条排课（$previewNames 等）'
        : '共 ${drafts.length} 条排课（$previewNames）';

    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-batch-custom', '$effectiveTitle|${drafts.length}'),
      kind: AiActionKind.batchAddCustomCourses,
      title: effectiveTitle,
      subtitle: subtitle,
      details: <String, String>{
        '识别条数': '${drafts.length} 条',
        '冲突预检': conflicts.isEmpty ? '无冲突' : '${conflicts.length} 处冲突',
      },
      payload: <String, Object?>{
        if (batchTitle.isNotEmpty) 'batchTitle': batchTitle,
        'courses': drafts.map((d) => d.toJson()).toList(growable: false),
      },
      warnings: warnings,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'courseCount': drafts.length,
        'conflictCount': conflicts.length,
        'note': '已生成「批量导入自定义课程/实验排班」合并确认卡片（尚未写入课表），请提示用户核对卡片明细并点击确认按钮。',
      }),
      summary: '已生成共 ${drafts.length} 条排课的批量导入确认卡片',
      proposal: proposal,
    );
  }

  Future<AiToolExecutionResult> _proposeSelectCourse(
    Map<String, dynamic> args,
  ) async {
    await _app.ensureCourseCatalogLoaded();
    final courseId = (args['course_id'] as String? ?? '').trim();
    final sectionId = (args['section_id'] as String? ?? '').trim();
    final reason = (args['reason'] as String? ?? '').trim();

    final offer = _findOffer(courseId);
    if (offer == null) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '未在当前可选课程列表中找到「$courseId」，请先调用 search_selectable_courses 确认课程 ID。',
        }),
        summary: '未找到可选课程 $courseId',
        isError: true,
      );
    }

    var sections = _app.sectionsByCourse[offer.id];
    if (sections == null || sections.isEmpty) {
      sections = await _app.loadSectionsForCourse(offer.id);
    }
    final section = sectionId.isEmpty
        ? (sections.isNotEmpty
            ? sections.first
            : CourseSection(
                id: offer.id,
                courseId: offer.id,
                name: offer.name,
                teacher: offer.teacher,
                time: offer.time,
                location: offer.location,
                capacity: offer.capacity,
                selected: offer.selected,
              ))
        : sections
            .where((s) => s.id == sectionId || s.name == sectionId)
            .firstOrNull;

    if (section == null) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '课程「${offer.name}」下未找到教学班「$sectionId」。',
        }),
        summary: '未找到教学班 $sectionId',
        isError: true,
      );
    }

    final report = AiAcademicAnalytics.inspectSection(
      offer: offer,
      section: section,
      existingSchedule: _app.displayIcsEntries,
      defaultTotalWeeks: _app.totalWeeks,
    );

    final warnings = <String>[
      ...report.conflictDescriptions,
      if (report.isFull)
        _app.isGrabFeatureEnabled
            ? '该教学班当前已满员，直接选课可能失败，建议改为加入捡漏抢课队列'
            : '该教学班当前已满员，直接选课可能失败',
      if (!_app.isDemoMode) '实连模式：确认后将经二次弹窗向学校教务系统正式提交选课请求',
    ];

    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-select', '${offer.id}|${section.id}'),
      kind: AiActionKind.selectCourse,
      title: '提交选课：${offer.name}',
      subtitle:
          '${section.name.isEmpty ? section.id : section.name} · ${report.teacher}',
      details: <String, String>{
        '课程': '${offer.name} (${offer.id})',
        '教学班': section.name.isEmpty ? section.id : section.name,
        if (report.teacher.isNotEmpty) '教师': report.teacher,
        if (report.time.isNotEmpty) '时间': report.time,
        if (report.location.isNotEmpty) '地点': report.location,
        '余量': report.remaining == null
            ? '未知'
            : '${report.remaining}/${report.capacity ?? "?"}',
        if (reason.isNotEmpty) '备注': reason,
      },
      payload: <String, Object?>{
        'courseId': offer.id,
        'sectionId': section.id,
      },
      warnings: warnings,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'hasConflict': report.hasConflict,
        'isFull': report.isFull,
        'note': '已生成选课确认卡片（未向教务发包），请提醒用户点击卡片确认。',
      }),
      summary: '已生成「选课 ${offer.name}」确认卡片',
      proposal: proposal,
    );
  }

  Future<AiToolExecutionResult> _proposeDropCourse(
    Map<String, dynamic> args,
  ) async {
    await _app.ensureCourseCatalogLoaded();
    final key = (args['course_id_or_name'] as String? ?? '').trim();
    final reason = (args['reason'] as String? ?? '').trim();

    final matched = _app.selectedCourses.where((s) {
      return s.id == key ||
          s.courseId == key ||
          s.sectionId == key ||
          s.name == key ||
          s.name.contains(key);
    }).firstOrNull;

    if (matched == null) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '未在当前可退选的已选课程中找到「$key」。',
        }),
        summary: '未找到已选课程 $key',
        isError: true,
      );
    }

    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-drop', matched.id),
      kind: AiActionKind.dropCourse,
      title: '退选课程：${matched.name}',
      subtitle: matched.teacher.isEmpty ? matched.sectionId : matched.teacher,
      details: <String, String>{
        '课程': matched.name,
        if (matched.teacher.isNotEmpty) '教师': matched.teacher,
        if (matched.time.isNotEmpty) '时间': matched.time,
        if (matched.location.isNotEmpty) '地点': matched.location,
        if (reason.isNotEmpty) '备注': reason,
      },
      payload: <String, Object?>{
        'selectedId': matched.id,
        'courseId': matched.courseId,
        'sectionId': matched.sectionId,
      },
      warnings: const <String>[
        '高危操作：热门课程退选后名额可能立刻被他人抢占且无法恢复，请谨慎确认！',
      ],
      requiresDestructiveConfirm: true,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'note': '已生成高危退课确认卡片（未向教务发包），必须由用户手动点击卡片确认。',
      }),
      summary: '已生成「退选 ${matched.name}」高危确认卡片',
      proposal: proposal,
    );
  }

  static final RegExp _strictIsoDateTime = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})'
    r'(?::(\d{2})(?:[.,]\d{1,6})?)?(Z|[+-](\d{2}):?(\d{2}))?$',
  );

  /// 严格解析 ISO-8601 日期时间：拒绝 `DateTime.tryParse` 会自动进位的越界字段（如 4 月 31 日、25 点）。
  static DateTime? _parseStrictIsoDateTime(String raw) {
    final m = _strictIsoDateTime.firstMatch(raw);
    if (m == null) return null;
    final year = int.parse(m[1]!);
    final month = int.parse(m[2]!);
    final day = int.parse(m[3]!);
    final hour = int.parse(m[4]!);
    final minute = int.parse(m[5]!);
    final second = m[6] == null ? 0 : int.parse(m[6]!);
    if (month < 1 || month > 12) return null;
    final daysInMonth = DateTime.utc(year, month + 1, 0).day;
    if (day < 1 || day > daysInMonth) return null;
    if (hour > 23 || minute > 59 || second > 59) return null;
    if (m[8] != null && (int.parse(m[8]!) > 23 || int.parse(m[9]!) > 59)) {
      return null;
    }
    return DateTime.tryParse(raw);
  }

  Future<AiToolExecutionResult> _proposeEnqueueGrab(
    Map<String, dynamic> args,
  ) async {
    if (!_app.isGrabFeatureEnabled) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(const <String, Object?>{
          'error': '当前构建未开启抢课功能，无法生成加入抢课队列提案。',
          'status': 'FEATURE_DISABLED',
        }),
        summary: '当前版本未启用抢课功能',
        isError: true,
      );
    }
    await _app.ensureCourseCatalogLoaded();
    final courseId = (args['course_id'] as String? ?? '').trim();
    final sectionId = (args['section_id'] as String? ?? '').trim();
    final modeStr = (args['mode'] as String? ?? 'SCAVENGE').trim().toUpperCase();
    final startAtIso = (args['start_at_iso'] as String? ?? '').trim();

    final mode = GrabMode.tryParse(modeStr) ?? GrabMode.SCAVENGE;
    int? startEpoch;
    String? validatedStartIso;
    if (mode == GrabMode.SCHEDULED) {
      final parsedDt =
          startAtIso.isEmpty ? null : _parseStrictIsoDateTime(startAtIso);
      if (parsedDt == null || !parsedDt.isAfter(_app.now)) {
        return AiToolExecutionResult(
          outputJson: jsonEncode(<String, Object?>{
            'error':
                '定时抢课（SCHEDULED）必须提供晚于当前时间的有效 ISO-8601 开抢时间（start_at_iso）。请先向用户确认具体的未来开抢日期与时间，再重新生成提案。',
          }),
          summary: '定时抢课缺少有效的未来开抢时间',
          isError: true,
        );
      }
      startEpoch = parsedDt.millisecondsSinceEpoch ~/ 1000;
      validatedStartIso = startAtIso;
    }

    final offer = _findOffer(courseId);
    if (offer == null) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '未在当前可选课程中找到「$courseId」。',
        }),
        summary: '未找到课程 $courseId',
        isError: true,
      );
    }

    var sections = _app.sectionsByCourse[offer.id];
    if (sections == null || sections.isEmpty) {
      sections = await _app.loadSectionsForCourse(offer.id);
    }
    final section = sectionId.isEmpty
        ? (sections.isNotEmpty
            ? sections.first
            : CourseSection(
                id: offer.id,
                courseId: offer.id,
                name: offer.name,
                teacher: offer.teacher,
                time: offer.time,
                location: offer.location,
                capacity: offer.capacity,
                selected: offer.selected,
              ))
        : sections
            .where((s) => s.id == sectionId || s.name == sectionId)
            .firstOrNull;
    if (section == null) {
      return AiToolExecutionResult(
        outputJson: jsonEncode(<String, Object?>{
          'error': '未找到教学班「$sectionId」。',
        }),
        summary: '未找到教学班 $sectionId',
        isError: true,
      );
    }

    final modeLabel = switch (mode) {
      GrabMode.IMMEDIATE => '立即执行',
      GrabMode.SCHEDULED => '定时开抢',
      GrabMode.SCAVENGE => '满员捡漏',
    };
    final report = AiAcademicAnalytics.inspectSection(
      offer: offer,
      section: section,
      existingSchedule: _app.displayIcsEntries,
      defaultTotalWeeks: _app.totalWeeks,
    );

    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-grab', '${offer.id}|${section.id}|${mode.name}'),
      kind: AiActionKind.enqueueGrab,
      title: '加入抢课队列：${offer.name}',
      subtitle:
          '${section.name.isEmpty ? section.id : section.name} · $modeLabel',
      details: <String, String>{
        '课程': '${offer.name} (${offer.id})',
        '教学班': section.name.isEmpty ? section.id : section.name,
        '模式': modeLabel,
        if (report.teacher.isNotEmpty) '教师': report.teacher,
        if (report.time.isNotEmpty) '时间': report.time,
        '开抢时间': ?validatedStartIso,
      },
      payload: <String, Object?>{
        'courseId': offer.id,
        'sectionId': section.id,
        'mode': mode.name,
        if (mode == GrabMode.SCHEDULED && startEpoch != null)
          'startAtEpochSeconds': startEpoch,
      },
      warnings: report.conflictDescriptions,
    );

    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'note': '已生成加入抢课队列确认卡片（未入队），请提醒用户点击卡片确认。',
      }),
      summary: '已生成「加入抢课 ${offer.name}」确认卡片',
      proposal: proposal,
    );
  }

  AiToolExecutionResult _proposeExportIcs(Map<String, dynamic> args) {
    final note = (args['note'] as String? ?? '').trim();
    final count = _app.displayIcsEntries.length;
    final proposal = AiActionProposal(
      id: _nextUniqueId('prop-ics'),
      kind: AiActionKind.exportIcs,
      title: '导出标准日历（.ics）',
      subtitle: '当前课表共 $count 条排课记录（含自定义课程）',
      details: <String, String>{
        '学期': _app.scheduleTermId.isEmpty ? '当前学期' : _app.scheduleTermId,
        '排课条数': '$count 条',
        if (note.isNotEmpty) '说明': note,
      },
      payload: const <String, Object?>{},
    );
    return AiToolExecutionResult(
      outputJson: jsonEncode(<String, Object?>{
        'proposalCreated': true,
        'proposalId': proposal.id,
        'note': '已生成导出 .ics 日历快捷卡片，请提醒用户点击导出。',
      }),
      summary: '已生成导出日历卡片',
      proposal: proposal,
    );
  }

  /// 在用户点击确认卡片（且高危操作完成二次弹窗确认）后，执行对应写操作。
  Future<AiActionExecutionResult> executeConfirmedProposal(
    AiActionProposal proposal,
  ) async {
    switch (proposal.kind) {
      case AiActionKind.addCustomCourse:
        final item = CustomCourseItem.fromJson(
          Map<String, dynamic>.from(proposal.payload),
        );
        if (item.name.trim().isEmpty) {
          return const AiActionExecutionResult(
            ok: false,
            message: '自定义课程参数缺失，无法保存',
          );
        }
        await _app.upsertCustomCourse(item);
        return AiActionExecutionResult(
          ok: true,
          message: '已添加自定义课程「${item.name}」到当前课表',
        );

      case AiActionKind.batchAddCustomCourses:
        final rawList = proposal.payload['courses'];
        if (rawList is! List || rawList.isEmpty) {
          return const AiActionExecutionResult(
            ok: false,
            message: '批量导入列表为空，无法保存',
          );
        }
        final items = <CustomCourseItem>[];
        for (final raw in rawList) {
          if (raw is Map) {
            final parsed = CustomCourseItem.fromJson(
              Map<String, dynamic>.from(raw),
            );
            if (parsed.name.trim().isNotEmpty) {
              items.add(parsed);
            }
          }
        }
        if (items.isEmpty) {
          return const AiActionExecutionResult(
            ok: false,
            message: '批量导入列表中无有效课程，无法保存',
          );
        }
        final savedCount = await _app.upsertBatchCustomCourses(items);
        return AiActionExecutionResult(
          ok: savedCount > 0,
          message: '已批量添加 $savedCount 条自定义课程/实验日程到当前课表',
        );

      case AiActionKind.selectCourse:
        final courseId = proposal.payload['courseId'] as String? ?? '';
        final sectionId = proposal.payload['sectionId'] as String? ?? '';
        final offer = _findOffer(courseId);
        if (offer == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '当前可选课程列表中已无该课程，请先刷新选课目录',
          );
        }
        var sections = _app.sectionsByCourse[offer.id];
        if (sections == null || sections.isEmpty) {
          sections = await _app.loadSectionsForCourse(offer.id);
        }
        final section = sections.where((s) => s.id == sectionId).firstOrNull ??
            (sections.isNotEmpty ? sections.first : null);
        if (section == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '未找到目标教学班，请先刷新课程教学班',
          );
        }
        final outcome = await _app.selectCourseConfirmed(offer, section);
        return AiActionExecutionResult(
          ok: outcome.isSuccess,
          message: outcome.message.isEmpty
              ? '选课结果：${outcome.status.name}'
              : outcome.message,
        );

      case AiActionKind.dropCourse:
        final selectedId = proposal.payload['selectedId'] as String? ?? '';
        final sectionId = proposal.payload['sectionId'] as String? ?? '';
        final item = _app.selectedCourses
            .where((s) => s.id == selectedId || s.sectionId == sectionId)
            .firstOrNull;
        if (item == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '未在当前已选列表中找到该课程（可能已退选）',
          );
        }
        final outcome = await _app.dropCourseConfirmed(item);
        return AiActionExecutionResult(
          ok: outcome.isSuccess,
          message: outcome.message.isEmpty
              ? '退课结果：${outcome.status.name}'
              : outcome.message,
        );

      case AiActionKind.enqueueGrab:
        if (!_app.isGrabFeatureEnabled) {
          return const AiActionExecutionResult(
            ok: false,
            message: '当前版本未启用抢课功能，无法执行加入抢课队列操作',
          );
        }
        final courseId = proposal.payload['courseId'] as String? ?? '';
        final sectionId = proposal.payload['sectionId'] as String? ?? '';
        final modeStr = proposal.payload['mode'] as String? ?? 'SCAVENGE';
        final mode = GrabMode.tryParse(modeStr) ?? GrabMode.SCAVENGE;
        final rawStartAt =
            (proposal.payload['startAtEpochSeconds'] as num?)?.toInt();
        final int? validatedStartAt;
        if (mode == GrabMode.SCHEDULED) {
          final nowEpoch = _app.now.millisecondsSinceEpoch ~/ 1000;
          if (rawStartAt == null || rawStartAt <= nowEpoch) {
            return const AiActionExecutionResult(
              ok: false,
              message: '定时抢课的开抢时间无效或已过期，请重新指定未来的开抢时间后再加入队列',
            );
          }
          validatedStartAt = rawStartAt;
        } else {
          validatedStartAt = null;
        }
        final offer = _findOffer(courseId);
        if (offer == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '当前可选课程列表中未找到该课程，请先刷新选课列表',
          );
        }
        var sections = _app.sectionsByCourse[offer.id];
        if (sections == null || sections.isEmpty) {
          sections = await _app.loadSectionsForCourse(offer.id);
        }
        final section = sections.where((s) => s.id == sectionId).firstOrNull ??
            (sections.isNotEmpty ? sections.first : null);
        if (section == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '未找到目标教学班，无法加入抢课队列',
          );
        }
        await _app.enqueueGrab(
          offer: offer,
          section: section,
          mode: mode,
          startAtEpochSeconds: validatedStartAt,
        );
        return AiActionExecutionResult(
          ok: true,
          message: '已将「${offer.name}（${section.name.isEmpty ? section.id : section.name}）」加入抢课队列',
        );

      case AiActionKind.exportIcs:
        final saved = await _app.exportCurrentScheduleIcs();
        if (saved == null) {
          return const AiActionExecutionResult(
            ok: false,
            message: '未完成日历导出（可能已取消或当前课表为空）',
          );
        }
        return AiActionExecutionResult(
          ok: true,
          message: '已导出日历文件：$saved',
        );
    }
  }

  static String _clockSpan(
    int start,
    int end,
    Map<int, PeriodTime> map,
  ) {
    final s = map[start]?.start;
    final e = map[end]?.end;
    if (s != null && e != null) return '$s-$e';
    return '第$start-$end节';
  }
}
