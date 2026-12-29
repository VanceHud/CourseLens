import '../../core/courselens_core.dart';

/// 已保存的有状态 Cloudflare Worker 网关元数据（不含明文 API Key）。
class SavedWorkerGateway {
  const SavedWorkerGateway({
    required this.id,
    required this.workerUrl,
    this.label = '',
    this.schoolId = '',
    this.schoolName = '',
    this.accountKey = '',
    this.studentName = '',
    this.keyHint = '',
    this.updatedAtEpochMs = 0,
  });

  final String id;
  final String workerUrl;
  final String label;
  final String schoolId;
  final String schoolName;
  final String accountKey;
  final String studentName;

  /// 脱敏尾号提示（如 `••••9f2a`），绝不落盘明文密钥。
  final String keyHint;
  final int updatedAtEpochMs;

  /// 基于规范化后的 `workerUrl` 生成稳定的 ASCII 标识符，用于跨平台凭据保险箱索引。
  static String deriveId(String normalizedWorkerUrl) {
    final clean = normalizedWorkerUrl.trim().toLowerCase();
    var hash = 0x811c9dc5;
    for (final codeUnit in clean.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    final hex = hash.toRadixString(16).padLeft(8, '0');
    final host = Uri.tryParse(clean)?.host.replaceAll(RegExp(r'[^a-z0-9.-]'), '_') ?? 'worker';
    return 'wg_${host}_$hex';
  }

  /// 生成仅展示末尾 4 位的脱敏提示（如 `••••9f2a`）。
  static String maskApiKeyHint(String rawApiKey) {
    final trimmed = rawApiKey.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.length <= 4) return '••••';
    return '••••${trimmed.substring(trimmed.length - 4)}';
  }

  String get displayTitle {
    if (label.trim().isNotEmpty) return label.trim();
    if (schoolName.trim().isNotEmpty) {
      if (studentName.trim().isNotEmpty) {
        return '${schoolName.trim()} · ${studentName.trim()}';
      }
      return schoolName.trim();
    }
    final host = Uri.tryParse(workerUrl)?.host ?? '';
    return host.isNotEmpty ? host : workerUrl;
  }

  String get displaySubtitle {
    final parts = <String>[
      if (schoolName.trim().isNotEmpty && label.trim().isNotEmpty)
        schoolName.trim(),
      if (accountKey.trim().isNotEmpty) accountKey.trim(),
      workerUrl,
    ];
    return parts.join(' · ');
  }

  SavedWorkerGateway copyWith({
    String? id,
    String? workerUrl,
    String? label,
    String? schoolId,
    String? schoolName,
    String? accountKey,
    String? studentName,
    String? keyHint,
    int? updatedAtEpochMs,
  }) =>
      SavedWorkerGateway(
        id: id ?? this.id,
        workerUrl: workerUrl ?? this.workerUrl,
        label: label ?? this.label,
        schoolId: schoolId ?? this.schoolId,
        schoolName: schoolName ?? this.schoolName,
        accountKey: accountKey ?? this.accountKey,
        studentName: studentName ?? this.studentName,
        keyHint: keyHint ?? this.keyHint,
        updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'workerUrl': workerUrl,
        if (label.isNotEmpty) 'label': label,
        if (schoolId.isNotEmpty) 'schoolId': schoolId,
        if (schoolName.isNotEmpty) 'schoolName': schoolName,
        if (accountKey.isNotEmpty) 'accountKey': accountKey,
        if (studentName.isNotEmpty) 'studentName': studentName,
        if (keyHint.isNotEmpty) 'keyHint': keyHint,
        'updatedAtEpochMs': updatedAtEpochMs,
      };

  factory SavedWorkerGateway.fromJson(Map<String, dynamic> json) {
    final workerUrl = _str(json, 'workerUrl');
    final rawId = _str(json, 'id');
    return SavedWorkerGateway(
      id: rawId.isNotEmpty ? rawId : deriveId(workerUrl),
      workerUrl: workerUrl,
      label: _str(json, 'label'),
      schoolId: _str(json, 'schoolId'),
      schoolName: _str(json, 'schoolName'),
      accountKey: _str(json, 'accountKey'),
      studentName: _str(json, 'studentName'),
      keyHint: _str(json, 'keyHint'),
      updatedAtEpochMs: _int(json, 'updatedAtEpochMs'),
    );
  }
}

/// 云端任务执行日志条目（适用于抢课、成绩/考试巡检与主动心跳）。
class CloudTaskLogEntry {
  const CloudTaskLogEntry({
    this.atMs,
    this.at,
    required this.status,
    this.durationMs,
    required this.message,
    this.taskId = '',
    this.taskName = '',
    this.targetId = '',
  });

  final int? atMs;
  final String? at;
  final String status;
  final int? durationMs;
  final String message;
  final String taskId;
  final String taskName;
  final String targetId;

  Map<String, Object?> toJson() => <String, Object?>{
        if (atMs != null) 'atMs': atMs,
        if (at != null) 'at': at,
        'status': status,
        if (durationMs != null) 'durationMs': durationMs,
        'message': message,
        if (taskId.isNotEmpty) 'taskId': taskId,
        if (taskName.isNotEmpty) 'taskName': taskName,
        if (targetId.isNotEmpty) 'targetId': targetId,
      };

  factory CloudTaskLogEntry.fromJson(Map<String, dynamic> json) =>
      CloudTaskLogEntry(
        atMs: _intOrNull(json, 'atMs'),
        at: _strOrNull(json, 'at'),
        status: _str(json, 'status', 'INFO'),
        durationMs: _intOrNull(json, 'durationMs'),
        message: _str(json, 'message'),
        taskId: _str(json, 'taskId'),
        taskName: _str(json, 'taskName'),
        targetId: _str(json, 'targetId'),
      );
}

/// 云端任务运行指标。
class CloudTaskMetrics {
  const CloudTaskMetrics({
    this.baselineInitialized = false,
    this.trackedItemCount = 0,
    this.totalRuns = 0,
    this.changeCount = 0,
    this.lastDurationMs,
    this.lastError = '',
  });

  final bool baselineInitialized;
  final int trackedItemCount;
  final int totalRuns;
  final int changeCount;
  final int? lastDurationMs;
  final String lastError;

  Map<String, Object?> toJson() => <String, Object?>{
        'baselineInitialized': baselineInitialized,
        'trackedItemCount': trackedItemCount,
        'totalRuns': totalRuns,
        'changeCount': changeCount,
        'lastDurationMs': lastDurationMs,
        'lastError': lastError,
      };

  factory CloudTaskMetrics.fromJson(Map<String, dynamic> json) =>
      CloudTaskMetrics(
        baselineInitialized: json['baselineInitialized'] == true,
        trackedItemCount: _int(json, 'trackedItemCount'),
        totalRuns: _int(json, 'totalRuns'),
        changeCount: _int(json, 'changeCount'),
        lastDurationMs: _intOrNull(json, 'lastDurationMs'),
        lastError: _str(json, 'lastError'),
      );
}

/// 成绩、考试或课表巡检检测到的单条变动记录。
class WorkerMonitorChangeItem {
  const WorkerMonitorChangeItem({
    required this.changeType,
    this.detectedAt,
    this.term = '',
    this.courseCode = '',
    required this.courseName,
    this.score = '',
    this.gpa = '',
    this.credit = '',
    this.examName = '',
    this.time = '',
    this.location = '',
    this.seat = '',
    this.teacher = '',
    this.teachingClass = '',
    this.weeksText = '',
    this.scheduleSummary = '',
    this.previousSummary = '',
    this.isPractical = false,
  });

  final String changeType;
  final String? detectedAt;
  final String term;
  final String courseCode;
  final String courseName;
  final String score;
  final String gpa;
  final String credit;
  final String examName;
  final String time;
  final String location;
  final String seat;
  final String teacher;
  final String teachingClass;
  final String weeksText;
  final String scheduleSummary;
  final String previousSummary;
  final bool isPractical;

  bool get isScheduleChange =>
      scheduleSummary.isNotEmpty ||
      previousSummary.isNotEmpty ||
      weeksText.isNotEmpty ||
      isPractical ||
      changeType == 'REMOVED';

  bool get isExamChange =>
      !isScheduleChange &&
      (time.isNotEmpty ||
          location.isNotEmpty ||
          seat.isNotEmpty ||
          examName.isNotEmpty);

  String get summaryLine {
    if (isScheduleChange) {
      final parts = <String>[
        if (term.isNotEmpty) '[$term]',
        courseName,
        if (teacher.isNotEmpty) teacher,
        if (changeType == 'REMOVED')
          (previousSummary.isNotEmpty ? '已移除（原：$previousSummary）' : '已从课表移除')
        else if (scheduleSummary.isNotEmpty)
          scheduleSummary,
        if (changeType == 'UPDATED' && previousSummary.isNotEmpty)
          '（原：$previousSummary）',
      ];
      return parts.join(' · ');
    }
    if (isExamChange) {
      final parts = <String>[
        if (term.isNotEmpty) '[$term]',
        courseName,
        if (examName.isNotEmpty) examName,
        if (time.isNotEmpty) time,
        if (location.isNotEmpty) location,
        if (seat.isNotEmpty) '座号 $seat',
      ];
      return parts.join(' · ');
    }
    final parts = <String>[
      if (term.isNotEmpty) '[$term]',
      courseName,
      if (score.isNotEmpty) '成绩 $score',
      if (gpa.isNotEmpty) '绩点 $gpa',
      if (credit.isNotEmpty) '$credit 学分',
    ];
    return parts.join(' · ');
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'changeType': changeType,
        if (detectedAt != null) 'detectedAt': detectedAt,
        if (term.isNotEmpty) 'term': term,
        if (courseCode.isNotEmpty) 'courseCode': courseCode,
        'courseName': courseName,
        if (score.isNotEmpty) 'score': score,
        if (gpa.isNotEmpty) 'gpa': gpa,
        if (credit.isNotEmpty) 'credit': credit,
        if (examName.isNotEmpty) 'examName': examName,
        if (time.isNotEmpty) 'time': time,
        if (location.isNotEmpty) 'location': location,
        if (seat.isNotEmpty) 'seat': seat,
        if (teacher.isNotEmpty) 'teacher': teacher,
        if (teachingClass.isNotEmpty) 'teachingClass': teachingClass,
        if (weeksText.isNotEmpty) 'weeksText': weeksText,
        if (scheduleSummary.isNotEmpty) 'scheduleSummary': scheduleSummary,
        if (previousSummary.isNotEmpty) 'previousSummary': previousSummary,
        if (isPractical) 'isPractical': true,
      };

  factory WorkerMonitorChangeItem.fromJson(Map<String, dynamic> json) =>
      WorkerMonitorChangeItem(
        changeType: _str(json, 'changeType', 'ADDED'),
        detectedAt: _strOrNull(json, 'detectedAt'),
        term: _str(json, 'term'),
        courseCode: _str(json, 'courseCode'),
        courseName: _str(json, 'courseName'),
        score: _str(json, 'score'),
        gpa: _str(json, 'gpa'),
        credit: _str(json, 'credit'),
        examName: _str(json, 'examName'),
        time: _str(json, 'time'),
        location: _str(json, 'location'),
        seat: _str(json, 'seat'),
        teacher: _str(json, 'teacher'),
        teachingClass: _str(json, 'teachingClass'),
        weeksText: _str(json, 'weeksText'),
        scheduleSummary: _str(json, 'scheduleSummary'),
        previousSummary: _str(json, 'previousSummary'),
        isPractical: json['isPractical'] == true,
      );
}

/// 规范化选课轮次/scope 标识（将空值与 default/main/auto 统一视为自动轮次空串）。
String normalizeCloudGrabScopeId(String raw) {
  final trimmed = raw.trim();
  final lower = trimmed.toLowerCase();
  if (trimmed.isEmpty ||
      lower == 'default' ||
      lower == 'main' ||
      lower == 'auto') {
    return '';
  }
  return trimmed;
}

int _protectedGrabOutcomeRank(String outcome) {
  return switch (outcome.trim().toUpperCase()) {
    'SUCCEEDED' => 3,
    'ALREADY_SELECTED' => 2,
    'NEEDS_CONFIRMATION' => 1,
    _ => 0,
  };
}

/// 校验两组抢课目标标识是否指向同一有效教学班（与 Worker `targetsReferToSameEnrollment` 语义一致）。
bool grabTargetsReferToSameEnrollment({
  required String scopeA,
  required String courseCodeA,
  required String teachingClassIdA,
  String resolvedSectionIdA = '',
  String teacherA = '',
  String timeSlotA = '',
  required String scopeB,
  required String courseCodeB,
  required String teachingClassIdB,
  String resolvedSectionIdB = '',
  String teacherB = '',
  String timeSlotB = '',
}) {
  final normScopeA = normalizeCloudGrabScopeId(scopeA).toUpperCase();
  final normScopeB = normalizeCloudGrabScopeId(scopeB).toUpperCase();
  if (normScopeA.isNotEmpty &&
      normScopeB.isNotEmpty &&
      normScopeA != normScopeB) {
    return false;
  }

  final normCourseA = courseCodeA.trim().toUpperCase();
  final normCourseB = courseCodeB.trim().toUpperCase();
  if (normCourseA.isNotEmpty &&
      normCourseB.isNotEmpty &&
      normCourseA != normCourseB) {
    return false;
  }

  final idsA = <String>{
    if (teachingClassIdA.trim().isNotEmpty) teachingClassIdA.trim(),
    if (resolvedSectionIdA.trim().isNotEmpty) resolvedSectionIdA.trim(),
  };
  final idsB = <String>{
    if (teachingClassIdB.trim().isNotEmpty) teachingClassIdB.trim(),
    if (resolvedSectionIdB.trim().isNotEmpty) resolvedSectionIdB.trim(),
  };

  if (idsA.isNotEmpty && idsB.isNotEmpty) {
    return idsA.any(idsB.contains);
  }

  if (idsA.isEmpty &&
      idsB.isEmpty &&
      normCourseA.isNotEmpty &&
      normCourseA == normCourseB) {
    return teacherA.trim().toLowerCase() == teacherB.trim().toLowerCase() &&
        timeSlotA.trim().toLowerCase() == timeSlotB.trim().toLowerCase();
  }

  return false;
}

/// 云端抢课候选志愿状态视图。
class CloudGrabTargetView {
  const CloudGrabTargetView({
    required this.id,
    required this.courseCode,
    this.courseName = '',
    required this.teachingClassId,
    this.resolvedSectionId = '',
    this.scopeId = '',
    this.teacher = '',
    this.timeSlot = '',
    this.priority = 1,
    this.outcome = 'PENDING',
    this.attempts = 0,
    this.confirmations = 0,
    this.lastMessage = '',
    this.updatedAt,
  });

  final String id;
  final String courseCode;
  final String courseName;
  final String teachingClassId;
  final String resolvedSectionId;
  final String scopeId;
  final String teacher;
  final String timeSlot;
  final int priority;
  final String outcome;
  final int attempts;
  final int confirmations;
  final String lastMessage;
  final String? updatedAt;

  String get displayLabel {
    final title = courseName.isNotEmpty ? courseName : courseCode;
    return <String>[
      title,
      if (teachingClassId.isNotEmpty) teachingClassId,
      if (teacher.isNotEmpty) teacher,
      if (timeSlot.isNotEmpty) timeSlot,
    ].join(' / ');
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'courseCode': courseCode,
        'courseName': courseName,
        'teachingClassId': teachingClassId,
        'resolvedSectionId': resolvedSectionId,
        'scopeId': scopeId,
        'teacher': teacher,
        'timeSlot': timeSlot,
        'priority': priority,
        'outcome': outcome,
        'attempts': attempts,
        'confirmations': confirmations,
        'lastMessage': lastMessage,
        'updatedAt': updatedAt,
      };

  factory CloudGrabTargetView.fromJson(Map<String, dynamic> json) =>
      CloudGrabTargetView(
        id: _str(json, 'id'),
        courseCode: _str(json, 'courseCode'),
        courseName: _str(json, 'courseName'),
        teachingClassId: _str(json, 'teachingClassId'),
        resolvedSectionId: _str(json, 'resolvedSectionId'),
        scopeId: _str(json, 'scopeId'),
        teacher: _str(json, 'teacher'),
        timeSlot: _str(json, 'timeSlot'),
        priority: _int(json, 'priority', 1),
        outcome: _str(json, 'outcome', 'PENDING'),
        attempts: _int(json, 'attempts'),
        confirmations: _int(json, 'confirmations'),
        lastMessage: _str(json, 'lastMessage'),
        updatedAt: _strOrNull(json, 'updatedAt'),
      );
}

/// 云端单个抢课任务快照。
class CloudGrabTaskView {
  const CloudGrabTaskView({
    required this.id,
    required this.taskId,
    required this.name,
    required this.mode,
    this.startAtEpochSeconds,
    this.requireExactMatch = true,
    this.enabled = true,
    this.done = false,
    this.lastRunAt,
    this.lastSummary = '',
    this.targets = const <CloudGrabTargetView>[],
  });

  final String id;
  final String taskId;
  final String name;
  final String mode;
  final int? startAtEpochSeconds;
  final bool requireExactMatch;
  final bool enabled;
  final bool done;
  final String? lastRunAt;
  final String lastSummary;
  final List<CloudGrabTargetView> targets;

  /// 将客户端本地 [GrabTask] 转为可上传至 `/v1/grab/queue` 的 JSON 对象。
  static Map<String, Object?> payloadFromLocalTask(
    GrabTask task, {
    CloudGrabTaskView? existingCloudTask,
    List<CloudGrabTargetView> allCloudTargets = const <CloudGrabTargetView>[],
    bool resetOutcomes = false,
  }) {
    final existingTargetsById = <String, CloudGrabTargetView>{};
    if (existingCloudTask != null && !resetOutcomes) {
      for (final ct in existingCloudTask.targets) {
        final cid = ct.id.trim();
        if (cid.isNotEmpty) existingTargetsById[cid] = ct;
      }
    }

    CloudGrabTargetView? pickBestProtectedCloudTarget({
      required String targetId,
      required String scopeId,
      required String courseCode,
      required String teachingClassId,
      required String teacher,
      required String timeSlot,
    }) {
      if (resetOutcomes) return null;
      CloudGrabTargetView? best;
      void consider(CloudGrabTargetView ct) {
        final rank = _protectedGrabOutcomeRank(ct.outcome);
        if (rank <= 0) return;
        if (best == null || rank > _protectedGrabOutcomeRank(best!.outcome)) {
          best = ct;
        }
      }

      final byId = existingTargetsById[targetId];
      if (byId != null) consider(byId);

      final pool = allCloudTargets.isNotEmpty
          ? allCloudTargets
          : (existingCloudTask?.targets ?? const <CloudGrabTargetView>[]);
      for (final ct in pool) {
        if (grabTargetsReferToSameEnrollment(
          scopeA: ct.scopeId,
          courseCodeA: ct.courseCode,
          teachingClassIdA: ct.teachingClassId,
          resolvedSectionIdA: ct.resolvedSectionId,
          teacherA: ct.teacher,
          timeSlotA: ct.timeSlot,
          scopeB: scopeId,
          courseCodeB: courseCode,
          teachingClassIdB: teachingClassId,
          teacherB: teacher,
          timeSlotB: timeSlot,
        )) {
          consider(ct);
        }
      }
      return best;
    }

    final targetsPayload = <Map<String, Object?>>[];
    for (var i = 0; i < task.targets.length; i++) {
      final t = task.targets[i];
      final cleanScope = normalizeCloudGrabScopeId(t.roundId);
      final targetId =
          '${task.id}-${t.teachingClassId.isNotEmpty ? t.teachingClassId : t.courseId}-${i + 1}';
      final matchedCloudTarget = pickBestProtectedCloudTarget(
        targetId: targetId,
        scopeId: cleanScope,
        courseCode: t.courseId,
        teachingClassId: t.teachingClassId,
        teacher: t.teacher,
        timeSlot: t.timeSlot,
      );
      final updatedAtMs = matchedCloudTarget?.updatedAt == null
          ? null
          : DateTime.tryParse(matchedCloudTarget!.updatedAt!)
              ?.millisecondsSinceEpoch;
      final effectiveScope = cleanScope.isNotEmpty
          ? cleanScope
          : normalizeCloudGrabScopeId(matchedCloudTarget?.scopeId ?? '');

      targetsPayload.add(<String, Object?>{
        'id': targetId,
        'courseCode': t.courseId,
        'courseName': task.name,
        'teachingClassId': t.teachingClassId,
        'scopeId': effectiveScope,
        'teacher': t.teacher,
        'timeSlot': t.timeSlot,
        'priority': t.priority > 0 ? t.priority : (i + 1),
        if (matchedCloudTarget != null) ...<String, Object?>{
          'outcome': matchedCloudTarget.outcome,
          'attempts': matchedCloudTarget.attempts,
          'confirmations': matchedCloudTarget.confirmations,
          'resolvedSectionId': matchedCloudTarget.resolvedSectionId,
          'lastMessage': matchedCloudTarget.lastMessage,
          'updatedAtMs': ?updatedAtMs,
        },
      });
    }

    final existingLastRunAtMs = (existingCloudTask != null &&
            !resetOutcomes &&
            existingCloudTask.lastRunAt != null)
        ? DateTime.tryParse(existingCloudTask.lastRunAt!)
            ?.millisecondsSinceEpoch
        : null;
    final existingSummary = (existingCloudTask != null &&
            !resetOutcomes &&
            existingCloudTask.lastSummary.isNotEmpty)
        ? existingCloudTask.lastSummary
        : null;

    return <String, Object?>{
      'id': task.id.trim(),
      'name': task.name,
      'mode': task.mode.name,
      if (task.startAtEpochSeconds != null)
        'startAtEpochSeconds': task.startAtEpochSeconds,
      'requireExactMatch': task.requireExactMatch,
      'enabled': task.enabled,
      'lastRunAtMs': ?existingLastRunAtMs,
      'lastSummary': ?existingSummary,
      'targets': targetsPayload,
    };
  }

  /// 将云端已有任务完整回传为 `/v1/grab/queue` 载荷（保留所有字段、备选目标、定时配置、运行状态与历史元数据），
  /// 并在 `!resetOutcomes` 时跨全部云端目标同步最高优先级受保护状态（`SUCCEEDED > ALREADY_SELECTED > NEEDS_CONFIRMATION`），
  /// 防止旧版 Worker 在兼容路径下丢失已完成态或重开已选课程。
  static Map<String, Object?> payloadFromCloudTask(
    CloudGrabTaskView task, {
    List<CloudGrabTargetView>? targetsOverride,
    List<CloudGrabTargetView> allCloudTargets = const <CloudGrabTargetView>[],
    bool resetOutcomes = false,
  }) {
    final lastRunAtMs = task.lastRunAt == null
        ? null
        : DateTime.tryParse(task.lastRunAt!)?.millisecondsSinceEpoch;
    final effectiveTargets = targetsOverride ?? task.targets;
    return <String, Object?>{
      'id': task.id.trim(),
      'name': task.name,
      'mode': task.mode,
      if (task.startAtEpochSeconds != null)
        'startAtEpochSeconds': task.startAtEpochSeconds,
      'requireExactMatch': task.requireExactMatch,
      'enabled': task.enabled,
      'lastRunAtMs': ?lastRunAtMs,
      if (task.lastSummary.isNotEmpty) 'lastSummary': task.lastSummary,
      'targets': effectiveTargets.map((t) {
        var best = t;
        if (!resetOutcomes && allCloudTargets.isNotEmpty) {
          var bestRank = _protectedGrabOutcomeRank(t.outcome);
          for (final other in allCloudTargets) {
            final rank = _protectedGrabOutcomeRank(other.outcome);
            if (rank <= bestRank) continue;
            if (grabTargetsReferToSameEnrollment(
              scopeA: t.scopeId,
              courseCodeA: t.courseCode,
              teachingClassIdA: t.teachingClassId,
              resolvedSectionIdA: t.resolvedSectionId,
              teacherA: t.teacher,
              timeSlotA: t.timeSlot,
              scopeB: other.scopeId,
              courseCodeB: other.courseCode,
              teachingClassIdB: other.teachingClassId,
              resolvedSectionIdB: other.resolvedSectionId,
              teacherB: other.teacher,
              timeSlotB: other.timeSlot,
            )) {
              best = other;
              bestRank = rank;
            }
          }
        }
        final effectiveUpdatedAt = best.updatedAt ?? t.updatedAt;
        final updatedAtMs = effectiveUpdatedAt == null
            ? null
            : DateTime.tryParse(effectiveUpdatedAt)?.millisecondsSinceEpoch;
        final effectiveScope = normalizeCloudGrabScopeId(t.scopeId).isNotEmpty
            ? normalizeCloudGrabScopeId(t.scopeId)
            : normalizeCloudGrabScopeId(best.scopeId);
        return <String, Object?>{
          'id': t.id,
          'courseCode': t.courseCode,
          'courseName': t.courseName,
          'teachingClassId': t.teachingClassId,
          'resolvedSectionId': t.resolvedSectionId.isNotEmpty
              ? t.resolvedSectionId
              : best.resolvedSectionId,
          'scopeId': effectiveScope,
          'teacher': t.teacher,
          'timeSlot': t.timeSlot,
          'priority': t.priority,
          'outcome': best.outcome,
          'attempts': best.attempts > t.attempts ? best.attempts : t.attempts,
          'confirmations': best.outcome == 'NEEDS_CONFIRMATION'
              ? (best.confirmations > t.confirmations
                  ? best.confirmations
                  : t.confirmations)
              : best.confirmations,
          'lastMessage':
              best.lastMessage.isNotEmpty ? best.lastMessage : t.lastMessage,
          'updatedAtMs': ?updatedAtMs,
        };
      }).toList(growable: false),
    };
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'taskId': taskId,
        'name': name,
        'mode': mode,
        'startAtEpochSeconds': startAtEpochSeconds,
        'requireExactMatch': requireExactMatch,
        'enabled': enabled,
        'done': done,
        'lastRunAt': lastRunAt,
        'lastSummary': lastSummary,
        'targets': targets.map((t) => t.toJson()).toList(),
      };

  factory CloudGrabTaskView.fromJson(Map<String, dynamic> json) {
    final rawId = _str(json, 'id');
    final targets = _parseList(json['targets'], CloudGrabTargetView.fromJson);
    return CloudGrabTaskView(
      id: rawId,
      taskId: _str(json, 'taskId', 'grab:$rawId'),
      name: _str(json, 'name', rawId),
      mode: _str(json, 'mode', GrabMode.IMMEDIATE.name),
      startAtEpochSeconds: _intOrNull(json, 'startAtEpochSeconds'),
      requireExactMatch: json['requireExactMatch'] != false,
      enabled: json['enabled'] != false,
      done: json['done'] == true,
      lastRunAt: _strOrNull(json, 'lastRunAt'),
      lastSummary: _str(json, 'lastSummary'),
      targets: targets,
    );
  }
}

/// 本机队列与云端任务合并同步结果（同时提供服务端原子合并 `localTasksPayload` 与兼容旧版 Worker 的 `tasksPayload`）。
class CloudGrabMergeResult {
  const CloudGrabMergeResult({
    required this.localTasksPayload,
    required this.tasksPayload,
    required this.updatedCount,
    required this.addedCount,
    required this.preservedCloudOnlyCount,
  });

  /// 仅含本机任务配置（供新版 Worker 在 `merge: true` 下基于权威状态原子合并）。
  final List<Map<String, Object?>> localTasksPayload;

  /// 客户端合并去重后的完整任务列表（向后兼容尚未升级的旧版 Worker）。
  final List<Map<String, Object?>> tasksPayload;

  final int updatedCount;
  final int addedCount;
  final int preservedCloudOnlyCount;

  int get totalCount => tasksPayload.length;
}

/// 云端无人值守抢课全局状态快照（`GET /v1/grab`）。
class CloudGrabSnapshot {
  const CloudGrabSnapshot({
    this.ok = true,
    this.running = false,
    this.stopped = false,
    this.stopReason = '',
    this.pollIntervalSec = 2,
    this.scavengeIntervalSec = 10,
    this.maxAttemptsPerTarget = 0,
    this.totalTicks = 0,
    this.lastTickAt,
    this.nextWakeAt,
    this.taskCount = 0,
    this.tasks = const <CloudGrabTaskView>[],
    this.logs = const <CloudTaskLogEntry>[],
  });

  final bool ok;
  final bool running;
  final bool stopped;
  final String stopReason;
  final int pollIntervalSec;
  final int scavengeIntervalSec;
  final int maxAttemptsPerTarget;
  final int totalTicks;
  final String? lastTickAt;
  final String? nextWakeAt;
  final int taskCount;
  final List<CloudGrabTaskView> tasks;
  final List<CloudTaskLogEntry> logs;

  static Map<String, Object?> payloadFromLocalQueue(
    List<GrabTask> tasks, {
    int pollIntervalSec = 2,
    int scavengeIntervalSec = 10,
    int maxAttemptsPerTarget = 0,
    bool resetOutcomes = false,
  }) =>
      <String, Object?>{
        'pollIntervalSec': pollIntervalSec,
        'scavengeIntervalSec': scavengeIntervalSec,
        'maxAttemptsPerTarget': maxAttemptsPerTarget,
        if (resetOutcomes) 'resetOutcomes': true,
        'tasks': tasks.map(CloudGrabTaskView.payloadFromLocalTask).toList(),
      };

  /// 按任务唯一键 `id` 及规范化目标身份（轮次 + 课程 + 教学班/resolvedSectionId）合并本机队列与云端最新任务列表：
  /// - 同 `id` 任务：以本机最新配置更新，并跨全部云端目标继承最高优先级受保护状态（`SUCCEEDED`/`ALREADY_SELECTED`/`NEEDS_CONFIRMATION`）；
  /// - 仅本机任务：纳入合并队列，同时继承同教学班云端权威受保护状态；
  /// - 仅云端任务：完整保留其全部备选志愿成员关系（绝不拆删共享备选志愿），并同步最高优先级受保护状态，避免旧版 Worker 丢弃完成态或误抢备选课程。
  static CloudGrabMergeResult mergeLocalAndCloudTasks({
    required List<GrabTask> localTasks,
    required List<CloudGrabTaskView> cloudTasks,
    bool resetOutcomes = false,
  }) {
    final cloudById = <String, CloudGrabTaskView>{};
    final allCloudTargets = <CloudGrabTargetView>[];
    for (final ct in cloudTasks) {
      final key = ct.id.trim();
      if (key.isNotEmpty && !cloudById.containsKey(key)) {
        cloudById[key] = ct;
      }
      allCloudTargets.addAll(ct.targets);
    }

    final localPayloads = <Map<String, Object?>>[];
    final merged = <Map<String, Object?>>[];
    final seenIds = <String>{};
    var updatedCount = 0;
    var addedCount = 0;

    for (final local in localTasks) {
      final key = local.id.trim();
      if (key.isEmpty || !seenIds.add(key)) continue;
      final existing = cloudById[key];
      final payload = CloudGrabTaskView.payloadFromLocalTask(
        local,
        existingCloudTask: existing,
        allCloudTargets: allCloudTargets,
        resetOutcomes: resetOutcomes,
      );
      if (existing != null) {
        updatedCount++;
      } else {
        addedCount++;
      }
      localPayloads.add(payload);
      merged.add(payload);
    }

    var preservedCloudOnlyCount = 0;
    for (final cloud in cloudTasks) {
      final key = cloud.id.trim();
      if (key.isEmpty || !seenIds.add(key)) continue;
      preservedCloudOnlyCount++;
      final cloudPayload = CloudGrabTaskView.payloadFromCloudTask(
        cloud,
        allCloudTargets: allCloudTargets,
        resetOutcomes: resetOutcomes,
      );
      merged.add(cloudPayload);
    }

    return CloudGrabMergeResult(
      localTasksPayload: List<Map<String, Object?>>.unmodifiable(localPayloads),
      tasksPayload: List<Map<String, Object?>>.unmodifiable(merged),
      updatedCount: updatedCount,
      addedCount: addedCount,
      preservedCloudOnlyCount: preservedCloudOnlyCount,
    );
  }

  /// 构造合并同步后的 `/v1/grab/queue` 完整请求载荷：
  /// 同时携带 `merge: true` + `localTasks`（新版 Worker 服务端原子合并）与 `tasks`（向后兼容旧版 Worker）。
  static Map<String, Object?> mergedQueuePayload({
    required CloudGrabMergeResult merged,
    int pollIntervalSec = 2,
    int scavengeIntervalSec = 10,
    int maxAttemptsPerTarget = 0,
    bool resetOutcomes = false,
  }) =>
      <String, Object?>{
        'merge': true,
        'pollIntervalSec': pollIntervalSec,
        'scavengeIntervalSec': scavengeIntervalSec,
        'maxAttemptsPerTarget': maxAttemptsPerTarget,
        if (resetOutcomes) 'resetOutcomes': true,
        'localTasks': merged.localTasksPayload,
        'tasks': merged.tasksPayload,
      };

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'running': running,
        'stopped': stopped,
        'stopReason': stopReason,
        'pollIntervalSec': pollIntervalSec,
        'scavengeIntervalSec': scavengeIntervalSec,
        'maxAttemptsPerTarget': maxAttemptsPerTarget,
        'totalTicks': totalTicks,
        'lastTickAt': lastTickAt,
        'nextWakeAt': nextWakeAt,
        'taskCount': taskCount,
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'logs': logs.map((l) => l.toJson()).toList(),
      };

  factory CloudGrabSnapshot.fromJson(Map<String, dynamic> json) {
    final tasks = _parseList(json['tasks'], CloudGrabTaskView.fromJson);
    final logs = _parseList(json['logs'], CloudTaskLogEntry.fromJson);
    return CloudGrabSnapshot(
      ok: json['ok'] != false,
      running: json['running'] == true,
      stopped: json['stopped'] == true,
      stopReason: _str(json, 'stopReason'),
      pollIntervalSec: _int(json, 'pollIntervalSec', 2),
      scavengeIntervalSec: _int(json, 'scavengeIntervalSec', 10),
      maxAttemptsPerTarget: _int(json, 'maxAttemptsPerTarget'),
      totalTicks: _int(json, 'totalTicks'),
      lastTickAt: _strOrNull(json, 'lastTickAt'),
      nextWakeAt: _strOrNull(json, 'nextWakeAt'),
      taskCount: _intOrNull(json, 'taskCount') ?? tasks.length,
      tasks: tasks,
      logs: logs,
    );
  }
}

/// 统一云端任务列表中的单个任务摘要（`GET /v1/tasks`）。
class CloudTaskSummary {
  const CloudTaskSummary({
    required this.taskId,
    this.rawId = '',
    required this.type,
    required this.title,
    this.subtitle = '',
    required this.enabled,
    this.canToggleDirectly = true,
    this.requiresWriteConfirmToRun = false,
    required this.status,
    this.intervalSec = 0,
    this.mode = 'PERIODIC',
    this.startAtEpochSeconds,
    this.lastRunAt,
    this.nextWakeAt,
    this.lastSummary = '',
    this.trackedItemCount = 0,
    this.changeCount = 0,
  });

  final String taskId;
  final String rawId;

  /// `MONITOR_GRADES` | `MONITOR_EXAMS` | `MONITOR_SCHEDULE` | `SESSION_KEEPALIVE` | `GRAB_COURSE`
  final String type;
  final String title;
  final String subtitle;
  final bool enabled;
  final bool canToggleDirectly;
  final bool requiresWriteConfirmToRun;
  final String status;
  final int intervalSec;
  final String mode;
  final int? startAtEpochSeconds;
  final String? lastRunAt;
  final String? nextWakeAt;
  final String lastSummary;
  final int trackedItemCount;
  final int changeCount;

  bool get isScheduledCheck =>
      type == 'MONITOR_GRADES' ||
      type == 'MONITOR_EXAMS' ||
      type == 'MONITOR_SCHEDULE' ||
      type == 'SESSION_KEEPALIVE';

  bool get isGrabTask => type == 'GRAB_COURSE';

  Map<String, Object?> toJson() => <String, Object?>{
        'taskId': taskId,
        if (rawId.isNotEmpty) 'rawId': rawId,
        'type': type,
        'title': title,
        'subtitle': subtitle,
        'enabled': enabled,
        'canToggleDirectly': canToggleDirectly,
        'requiresWriteConfirmToRun': requiresWriteConfirmToRun,
        'status': status,
        'intervalSec': intervalSec,
        'mode': mode,
        if (startAtEpochSeconds != null)
          'startAtEpochSeconds': startAtEpochSeconds,
        'lastRunAt': lastRunAt,
        'nextWakeAt': nextWakeAt,
        'lastSummary': lastSummary,
        'trackedItemCount': trackedItemCount,
        'changeCount': changeCount,
      };

  factory CloudTaskSummary.fromJson(Map<String, dynamic> json) =>
      CloudTaskSummary(
        taskId: _str(json, 'taskId'),
        rawId: _str(json, 'rawId'),
        type: _str(json, 'type'),
        title: _str(json, 'title'),
        subtitle: _str(json, 'subtitle'),
        enabled: json['enabled'] == true,
        canToggleDirectly: json['canToggleDirectly'] != false,
        requiresWriteConfirmToRun: json['requiresWriteConfirmToRun'] == true,
        status: _str(json, 'status', 'DISABLED'),
        intervalSec: _int(json, 'intervalSec'),
        mode: _str(json, 'mode', 'PERIODIC'),
        startAtEpochSeconds: _intOrNull(json, 'startAtEpochSeconds'),
        lastRunAt: _strOrNull(json, 'lastRunAt'),
        nextWakeAt: _strOrNull(json, 'nextWakeAt'),
        lastSummary: _str(json, 'lastSummary'),
        trackedItemCount: _int(json, 'trackedItemCount'),
        changeCount: _int(json, 'changeCount'),
      );
}

/// `session:keepalive` 任务详情附带的云端会话诊断信息。
class CloudTaskSessionInfo {
  const CloudTaskSessionInfo({
    this.authenticated = false,
    this.hasPasswordAuth = false,
    this.lazyKeepaliveActive = false,
    this.cookieCount = 0,
    this.username = '',
    this.lastVerifiedAt,
  });

  final bool authenticated;
  final bool hasPasswordAuth;
  final bool lazyKeepaliveActive;
  final int cookieCount;
  final String username;
  final String? lastVerifiedAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'authenticated': authenticated,
        'hasPasswordAuth': hasPasswordAuth,
        'lazyKeepaliveActive': lazyKeepaliveActive,
        'cookieCount': cookieCount,
        'username': username,
        'lastVerifiedAt': lastVerifiedAt,
      };

  factory CloudTaskSessionInfo.fromJson(Map<String, dynamic> json) =>
      CloudTaskSessionInfo(
        authenticated: json['authenticated'] == true,
        hasPasswordAuth: json['hasPasswordAuth'] == true,
        lazyKeepaliveActive: json['lazyKeepaliveActive'] == true,
        cookieCount: _int(json, 'cookieCount'),
        username: _str(json, 'username'),
        lastVerifiedAt: _strOrNull(json, 'lastVerifiedAt'),
      );
}

/// 单个云端任务的完整详情视图（`GET /v1/tasks/:taskId`）。
class CloudTaskDetail {
  const CloudTaskDetail({
    required this.summary,
    this.grabEngineRunning = false,
    this.requireExactMatch = true,
    this.metrics = const CloudTaskMetrics(),
    this.sessionInfo,
    this.recentChanges = const <WorkerMonitorChangeItem>[],
    this.targets = const <CloudGrabTargetView>[],
    this.logs = const <CloudTaskLogEntry>[],
  });

  final CloudTaskSummary summary;
  final bool grabEngineRunning;
  final bool requireExactMatch;
  final CloudTaskMetrics metrics;
  final CloudTaskSessionInfo? sessionInfo;
  final List<WorkerMonitorChangeItem> recentChanges;
  final List<CloudGrabTargetView> targets;
  final List<CloudTaskLogEntry> logs;

  String get taskId => summary.taskId;
  String get type => summary.type;
  String get title => summary.title;
  bool get enabled => summary.enabled;
  String get status => summary.status;
  int get intervalSec => summary.intervalSec;

  Map<String, Object?> toJson() => <String, Object?>{
        ...summary.toJson(),
        'grabEngineRunning': grabEngineRunning,
        'requireExactMatch': requireExactMatch,
        'metrics': metrics.toJson(),
        if (sessionInfo != null) 'sessionInfo': sessionInfo!.toJson(),
        'recentChanges': recentChanges.map((c) => c.toJson()).toList(),
        'targets': targets.map((t) => t.toJson()).toList(),
        'logs': logs.map((l) => l.toJson()).toList(),
      };

  factory CloudTaskDetail.fromJson(Map<String, dynamic> json) {
    final summary = CloudTaskSummary.fromJson(json);
    final rawMetrics = json['metrics'];
    final metrics = rawMetrics is Map
        ? CloudTaskMetrics.fromJson(Map<String, dynamic>.from(rawMetrics))
        : const CloudTaskMetrics();
    final rawSession = json['sessionInfo'];
    final sessionInfo = rawSession is Map
        ? CloudTaskSessionInfo.fromJson(Map<String, dynamic>.from(rawSession))
        : null;
    final recentChanges = _parseList(json['recentChanges'], WorkerMonitorChangeItem.fromJson);
    final targets = _parseList(json['targets'], CloudGrabTargetView.fromJson);
    final logs = _parseList(json['logs'], CloudTaskLogEntry.fromJson);

    return CloudTaskDetail(
      summary: summary,
      grabEngineRunning: json['grabEngineRunning'] == true,
      requireExactMatch: json['requireExactMatch'] != false,
      metrics: metrics,
      sessionInfo: sessionInfo,
      recentChanges: recentChanges,
      targets: targets,
      logs: logs,
    );
  }
}

/// 统一云端任务列表快照（`GET /v1/tasks`）。
class CloudTaskListSnapshot {
  const CloudTaskListSnapshot({
    this.ok = true,
    this.lazyKeepaliveActive = false,
    this.hasPasswordAuth = false,
    this.grabRunning = false,
    this.grabStopped = false,
    this.grabStopReason = '',
    this.webhookConfigured = false,
    this.activeTaskCount = 0,
    this.nextAlarmAt,
    this.tasks = const <CloudTaskSummary>[],
  });

  final bool ok;
  final bool lazyKeepaliveActive;
  final bool hasPasswordAuth;
  final bool grabRunning;
  final bool grabStopped;
  final String grabStopReason;
  final bool webhookConfigured;
  final int activeTaskCount;
  final String? nextAlarmAt;
  final List<CloudTaskSummary> tasks;

  CloudTaskSummary? findTask(String taskId) {
    for (final t in tasks) {
      if (t.taskId == taskId) return t;
    }
    return null;
  }

  List<CloudTaskSummary> get scheduledCheckTasks =>
      tasks.where((t) => t.isScheduledCheck).toList(growable: false);

  List<CloudTaskSummary> get grabTasks =>
      tasks.where((t) => t.isGrabTask).toList(growable: false);

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'lazyKeepaliveActive': lazyKeepaliveActive,
        'hasPasswordAuth': hasPasswordAuth,
        'grabRunning': grabRunning,
        'grabStopped': grabStopped,
        'grabStopReason': grabStopReason,
        'webhookConfigured': webhookConfigured,
        'activeTaskCount': activeTaskCount,
        'nextAlarmAt': nextAlarmAt,
        'tasks': tasks.map((t) => t.toJson()).toList(),
      };

  factory CloudTaskListSnapshot.fromJson(Map<String, dynamic> json) {
    final tasks = _parseList(json['tasks'], CloudTaskSummary.fromJson);
    return CloudTaskListSnapshot(
      ok: json['ok'] != false,
      lazyKeepaliveActive: json['lazyKeepaliveActive'] == true,
      hasPasswordAuth: json['hasPasswordAuth'] == true,
      grabRunning: json['grabRunning'] == true,
      grabStopped: json['grabStopped'] == true,
      grabStopReason: _str(json, 'grabStopReason'),
      webhookConfigured: json['webhookConfigured'] == true,
      activeTaskCount: _int(json, 'activeTaskCount'),
      nextAlarmAt: _strOrNull(json, 'nextAlarmAt'),
      tasks: tasks,
    );
  }
}

/// Worker 云端推送 Webhook 配置状态（URL 自动脱敏、密钥不回传）。
class WorkerWebhookConfig {
  const WorkerWebhookConfig({
    this.configured = false,
    this.enabled = false,
    this.provider = 'auto',
    this.resolvedProvider = 'generic',
    this.maskedUrl = '',
    this.hasSecret = false,
    this.telegramChatId = '',
    this.onGrabSuccess = true,
    this.onGrabError = true,
    this.onGradeChange = true,
    this.onExamChange = true,
    this.onScheduleChange = true,
    this.updatedAt,
    this.lastSentAt,
    this.lastError = '',
  });

  final bool configured;
  final bool enabled;
  final String provider;
  final String resolvedProvider;
  final String maskedUrl;
  final bool hasSecret;
  final String telegramChatId;
  final bool onGrabSuccess;
  final bool onGrabError;
  final bool onGradeChange;
  final bool onExamChange;
  final bool onScheduleChange;
  final String? updatedAt;
  final String? lastSentAt;
  final String lastError;

  Map<String, Object?> toJson() => <String, Object?>{
        'configured': configured,
        'enabled': enabled,
        'provider': provider,
        'resolvedProvider': resolvedProvider,
        'maskedUrl': maskedUrl,
        'hasSecret': hasSecret,
        'telegramChatId': telegramChatId,
        'onGrabSuccess': onGrabSuccess,
        'onGrabError': onGrabError,
        'onGradeChange': onGradeChange,
        'onExamChange': onExamChange,
        'onScheduleChange': onScheduleChange,
        'updatedAt': updatedAt,
        'lastSentAt': lastSentAt,
        'lastError': lastError,
      };

  factory WorkerWebhookConfig.fromJson(Map<String, dynamic> json) =>
      WorkerWebhookConfig(
        configured: json['configured'] == true,
        enabled: json['enabled'] == true,
        provider: _str(json, 'provider', 'auto'),
        resolvedProvider:
            _str(json, 'resolvedProvider', 'generic'),
        maskedUrl: _str(json, 'maskedUrl'),
        hasSecret: json['hasSecret'] == true,
        telegramChatId: _str(json, 'telegramChatId'),
        onGrabSuccess: json['onGrabSuccess'] != false,
        onGrabError: json['onGrabError'] != false,
        onGradeChange: json['onGradeChange'] != false,
        onExamChange: json['onExamChange'] != false,
        onScheduleChange: json['onScheduleChange'] != false,
        updatedAt: _strOrNull(json, 'updatedAt'),
        lastSentAt: _strOrNull(json, 'lastSentAt'),
        lastError: _str(json, 'lastError'),
      );
}

/// 单个云端巡检子项（`grades`、`exams` 或 `schedule`）的状态快照。
class WorkerSingleMonitorView {
  const WorkerSingleMonitorView({
    required this.taskId,
    required this.kind,
    this.enabled = false,
    this.intervalSec = 1800,
    this.autoSyncWebcal = true,
    this.baselineInitialized = false,
    this.trackedItemCount = 0,
    this.totalRuns = 0,
    this.changeCount = 0,
    this.lastDurationMs,
    this.lastRunAt,
    this.nextWakeAt,
    this.lastError = '',
    this.lastSummary = '未开启（默认关闭）',
    this.recentChanges = const <WorkerMonitorChangeItem>[],
    this.logs = const <CloudTaskLogEntry>[],
  });

  final String taskId;
  final String kind;
  final bool enabled;
  final int intervalSec;
  final bool autoSyncWebcal;
  final bool baselineInitialized;
  final int trackedItemCount;
  final int totalRuns;
  final int changeCount;
  final int? lastDurationMs;
  final String? lastRunAt;
  final String? nextWakeAt;
  final String lastError;
  final String lastSummary;
  final List<WorkerMonitorChangeItem> recentChanges;
  final List<CloudTaskLogEntry> logs;

  Map<String, Object?> toJson() => <String, Object?>{
        'taskId': taskId,
        'kind': kind,
        'enabled': enabled,
        'intervalSec': intervalSec,
        if (kind == 'schedule') 'autoSyncWebcal': autoSyncWebcal,
        'baselineInitialized': baselineInitialized,
        'trackedItemCount': trackedItemCount,
        'totalRuns': totalRuns,
        'changeCount': changeCount,
        'lastDurationMs': lastDurationMs,
        'lastRunAt': lastRunAt,
        'nextWakeAt': nextWakeAt,
        'lastError': lastError,
        'lastSummary': lastSummary,
        'recentChanges': recentChanges.map((c) => c.toJson()).toList(),
        'logs': logs.map((l) => l.toJson()).toList(),
      };

  factory WorkerSingleMonitorView.fromJson(Map<String, dynamic> json) {
    final kind = _str(json, 'kind', 'grades');
    final changes = _parseList(json['recentChanges'], WorkerMonitorChangeItem.fromJson);
    final logs = _parseList(json['logs'], CloudTaskLogEntry.fromJson);
    return WorkerSingleMonitorView(
      taskId: _str(json, 'taskId', 'monitor:$kind'),
      kind: kind,
      enabled: json['enabled'] == true,
      intervalSec: _intOrNull(json, 'intervalSec') ??
          ((kind == 'exams' || kind == 'schedule') ? 3600 : 1800),
      autoSyncWebcal: json['autoSyncWebcal'] != false,
      baselineInitialized: json['baselineInitialized'] == true,
      trackedItemCount: _int(json, 'trackedItemCount'),
      totalRuns: _int(json, 'totalRuns'),
      changeCount: _int(json, 'changeCount'),
      lastDurationMs: _intOrNull(json, 'lastDurationMs'),
      lastRunAt: _strOrNull(json, 'lastRunAt'),
      nextWakeAt: _strOrNull(json, 'nextWakeAt'),
      lastError: _str(json, 'lastError'),
      lastSummary: _str(json, 'lastSummary', '未开启（默认关闭）'),
      recentChanges: changes,
      logs: logs,
    );
  }
}

/// 成绩、考试与课表巡检状态响应（`GET /v1/monitor`）。
class WorkerMonitorStatus {
  const WorkerMonitorStatus({
    this.ok = true,
    required this.grades,
    required this.exams,
    this.schedule = const WorkerSingleMonitorView(
      taskId: 'monitor:schedule',
      kind: 'schedule',
      intervalSec: 3600,
    ),
  });

  final bool ok;
  final WorkerSingleMonitorView grades;
  final WorkerSingleMonitorView exams;
  final WorkerSingleMonitorView schedule;

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'grades': grades.toJson(),
        'exams': exams.toJson(),
        'schedule': schedule.toJson(),
      };

  factory WorkerMonitorStatus.fromJson(Map<String, dynamic> json) {
    final rawGrades = json['grades'];
    final rawExams = json['exams'];
    final rawSchedule = json['schedule'];
    return WorkerMonitorStatus(
      ok: json['ok'] != false,
      grades: rawGrades is Map
          ? WorkerSingleMonitorView.fromJson(Map<String, dynamic>.from(rawGrades))
          : const WorkerSingleMonitorView(
              taskId: 'monitor:grades',
              kind: 'grades',
            ),
      exams: rawExams is Map
          ? WorkerSingleMonitorView.fromJson(
              Map<String, dynamic>.from(rawExams),
            )
          : const WorkerSingleMonitorView(
              taskId: 'monitor:exams',
              kind: 'exams',
              intervalSec: 3600,
            ),
      schedule: rawSchedule is Map
          ? WorkerSingleMonitorView.fromJson(
              Map<String, dynamic>.from(rawSchedule),
            )
          : const WorkerSingleMonitorView(
              taskId: 'monitor:schedule',
              kind: 'schedule',
              intervalSec: 3600,
            ),
    );
  }
}

/// 有状态 Worker 代理缓存的单个数据分类统计（来自 `GET /v1/cache`）。
class WorkerCacheCategoryStat {
  const WorkerCacheCategoryStat({
    required this.category,
    this.ttlSec = 0,
    this.activeEntries = 0,
    this.bytes = 0,
  });

  final String category;
  final int ttlSec;
  final int activeEntries;
  final int bytes;

  factory WorkerCacheCategoryStat.fromJson(Map<String, dynamic> json) =>
      WorkerCacheCategoryStat(
        category: _str(json, 'category'),
        ttlSec: _int(json, 'ttlSec'),
        activeEntries: _int(json, 'activeEntries'),
        bytes: _int(json, 'bytes'),
      );
}

/// 有状态 Worker 代理缓存总览与命中统计（来自 `GET /v1/cache`）。
class WorkerCacheStats {
  const WorkerCacheStats({
    this.ok = true,
    this.enabled = true,
    this.entryCount = 0,
    this.totalBytes = 0,
    this.hits = 0,
    this.l1Hits = 0,
    this.l2Hits = 0,
    this.misses = 0,
    this.bypasses = 0,
    this.evictions = 0,
    this.categories = const <WorkerCacheCategoryStat>[],
  });

  final bool ok;
  final bool enabled;
  final int entryCount;
  final int totalBytes;
  final int hits;
  final int l1Hits;
  final int l2Hits;
  final int misses;
  final int bypasses;
  final int evictions;
  final List<WorkerCacheCategoryStat> categories;

  String get formattedSize {
    if (totalBytes <= 0) return '0 B';
    if (totalBytes < 1024) return '$totalBytes B';
    final kb = totalBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  factory WorkerCacheStats.fromJson(Map<String, dynamic> json) {
    final rawStats = json['stats'];
    final statsMap = rawStats is Map
        ? Map<String, dynamic>.from(rawStats)
        : json;
    return WorkerCacheStats(
      ok: json['ok'] != false,
      enabled: json['enabled'] != false,
      entryCount: _int(statsMap, 'entryCount'),
      totalBytes: _int(statsMap, 'totalBytes'),
      hits: _int(statsMap, 'hits'),
      l1Hits: _int(statsMap, 'l1Hits'),
      l2Hits: _int(statsMap, 'l2Hits'),
      misses: _int(statsMap, 'misses'),
      bypasses: _int(statsMap, 'bypasses'),
      evictions: _int(statsMap, 'evictions'),
      categories: _parseList(
        json['categories'],
        WorkerCacheCategoryStat.fromJson,
      ),
    );
  }
}

/// Worker WebCAL 只读日历订阅链接集合（全部 / 仅课程 / 仅考试）。
class CloudCalendarFeedUrls {
  const CloudCalendarFeedUrls({
    this.all = '',
    this.classes = '',
    this.exams = '',
  });

  final String all;
  final String classes;
  final String exams;

  bool get isEmpty => all.isEmpty && classes.isEmpty && exams.isEmpty;
  bool get isNotEmpty => !isEmpty;

  String? operator [](String key) => switch (key) {
        'all' => all,
        'classes' => classes,
        'exams' => exams,
        _ => null,
      };

  Map<String, String> toJson() => <String, String>{
        'all': all,
        'classes': classes,
        'exams': exams,
      };

  factory CloudCalendarFeedUrls.fromJson(Map<String, dynamic> json) =>
      CloudCalendarFeedUrls(
        all: _str(json, 'all'),
        classes: _str(json, 'classes'),
        exams: _str(json, 'exams'),
      );
}

/// Worker WebCAL 只读日历订阅配置与快照元数据（来自 `GET /v1/calendar/config`，不含明文订阅令牌）。
class CloudCalendarConfig {
  const CloudCalendarConfig({
    this.ok = true,
    this.enabled = false,
    this.hasToken = false,
    this.tokenHint = '',
    this.hasSnapshot = false,
    this.snapshotUpdatedAt,
    this.classCount = 0,
    this.examCount = 0,
    this.mergedMonitorExamCount = 0,
    this.calendarName = 'CourseLens 课表',
    this.termId = '',
    this.etag = '',
  });

  final bool ok;
  final bool enabled;
  final bool hasToken;
  final String tokenHint;
  final bool hasSnapshot;
  final String? snapshotUpdatedAt;
  final int classCount;
  final int examCount;
  final int mergedMonitorExamCount;
  final String calendarName;
  final String termId;
  final String etag;

  CloudCalendarConfig copyWith({
    bool? ok,
    bool? enabled,
    bool? hasToken,
    String? tokenHint,
    bool? hasSnapshot,
    String? snapshotUpdatedAt,
    bool clearSnapshotUpdatedAt = false,
    int? classCount,
    int? examCount,
    int? mergedMonitorExamCount,
    String? calendarName,
    String? termId,
    String? etag,
  }) =>
      CloudCalendarConfig(
        ok: ok ?? this.ok,
        enabled: enabled ?? this.enabled,
        hasToken: hasToken ?? this.hasToken,
        tokenHint: tokenHint ?? this.tokenHint,
        hasSnapshot: hasSnapshot ?? this.hasSnapshot,
        snapshotUpdatedAt: clearSnapshotUpdatedAt
            ? null
            : (snapshotUpdatedAt ?? this.snapshotUpdatedAt),
        classCount: classCount ?? this.classCount,
        examCount: examCount ?? this.examCount,
        mergedMonitorExamCount:
            mergedMonitorExamCount ?? this.mergedMonitorExamCount,
        calendarName: calendarName ?? this.calendarName,
        termId: termId ?? this.termId,
        etag: etag ?? this.etag,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'enabled': enabled,
        'hasToken': hasToken,
        'tokenHint': tokenHint,
        'hasSnapshot': hasSnapshot,
        'snapshotUpdatedAt': snapshotUpdatedAt,
        'classCount': classCount,
        'examCount': examCount,
        'mergedMonitorExamCount': mergedMonitorExamCount,
        'calendarName': calendarName,
        'termId': termId,
        'etag': etag,
      };

  factory CloudCalendarConfig.fromJson(Map<String, dynamic> json) =>
      CloudCalendarConfig(
        ok: json['ok'] != false,
        enabled: json['enabled'] == true,
        hasToken: json['hasToken'] == true,
        tokenHint: _str(json, 'tokenHint'),
        hasSnapshot: json['hasSnapshot'] == true,
        snapshotUpdatedAt: _strOrNull(json, 'snapshotUpdatedAt'),
        classCount: _int(json, 'classCount'),
        examCount: _int(json, 'examCount'),
        mergedMonitorExamCount: _int(json, 'mergedMonitorExamCount'),
        calendarName: _str(json, 'calendarName', 'CourseLens 课表'),
        termId: _str(json, 'termId'),
        etag: _str(json, 'etag'),
      );
}

/// 轮换/签发只读 WebCAL 订阅令牌的一次性结果（来自 `POST /v1/calendar/token/rotate`，仅驻内存）。
class CloudCalendarRotateResult {
  const CloudCalendarRotateResult({
    this.ok = true,
    this.enabled = true,
    this.token = '',
    this.tokenHint = '',
    this.feedPath = '',
    this.urls = const CloudCalendarFeedUrls(),
    this.webcalUrls = const CloudCalendarFeedUrls(),
  });

  final bool ok;
  final bool enabled;
  final String token;
  final String tokenHint;
  final String feedPath;
  final CloudCalendarFeedUrls urls;
  final CloudCalendarFeedUrls webcalUrls;

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'enabled': enabled,
        'token': token,
        'tokenHint': tokenHint,
        'feedPath': feedPath,
        'urls': urls.toJson(),
        'webcalUrls': webcalUrls.toJson(),
      };

  factory CloudCalendarRotateResult.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['urls'];
    final rawWebcal = json['webcalUrls'];
    return CloudCalendarRotateResult(
      ok: json['ok'] != false,
      enabled: json['enabled'] != false,
      token: _str(json, 'token'),
      tokenHint: _str(json, 'tokenHint'),
      feedPath: _str(json, 'feedPath'),
      urls: rawUrls is Map
          ? CloudCalendarFeedUrls.fromJson(Map<String, dynamic>.from(rawUrls))
          : const CloudCalendarFeedUrls(),
      webcalUrls: rawWebcal is Map
          ? CloudCalendarFeedUrls.fromJson(Map<String, dynamic>.from(rawWebcal))
          : const CloudCalendarFeedUrls(),
    );
  }
}

/// 上传脱敏日历快照至 Worker 的回执（来自 `PUT /v1/calendar/snapshot`）。
class CloudCalendarSyncResult {
  const CloudCalendarSyncResult({
    this.ok = true,
    this.classCount = 0,
    this.examCount = 0,
    this.mergedMonitorExamCount = 0,
    this.updatedAt,
    this.etag = '',
  });

  final bool ok;
  final int classCount;
  final int examCount;
  final int mergedMonitorExamCount;
  final String? updatedAt;
  final String etag;

  Map<String, Object?> toJson() => <String, Object?>{
        'ok': ok,
        'classCount': classCount,
        'examCount': examCount,
        'mergedMonitorExamCount': mergedMonitorExamCount,
        'updatedAt': updatedAt,
        'etag': etag,
      };

  factory CloudCalendarSyncResult.fromJson(Map<String, dynamic> json) =>
      CloudCalendarSyncResult(
        ok: json['ok'] != false,
        classCount: _int(json, 'classCount'),
        examCount: _int(json, 'examCount'),
        mergedMonitorExamCount: _int(json, 'mergedMonitorExamCount'),
        updatedAt: _strOrNull(json, 'updatedAt'),
        etag: _str(json, 'etag'),
      );
}

String? _scalarText(Object? value) => switch (value) {
      String() => value,
      num() || bool() => value.toString(),
      _ => null,
    };

/// 读取并 trim 字符串字段；数字/布尔值按文本读取，缺失或其他类型时回退为 [fallback]。
String _str(Map<String, dynamic> json, String key, [String fallback = '']) =>
    (_scalarText(json[key]) ?? fallback).trim();

/// 读取可空字符串字段（不 trim）；数字/布尔值按文本读取，其他类型视为缺失。
String? _strOrNull(Map<String, dynamic> json, String key) =>
    _scalarText(json[key]);

/// 读取整数字段；兼容数字字符串，缺失或无法解析时返回 null。
int? _intOrNull(Map<String, dynamic> json, String key) {
  final value = json[key];
  final number = value is String ? num.tryParse(value.trim()) : value;
  return number is num && number.isFinite ? number.toInt() : null;
}

int _int(Map<String, dynamic> json, String key, [int fallback = 0]) =>
    _intOrNull(json, key) ?? fallback;

/// 解析对象数组：非数组返回空列表，跳过非对象元素。
List<T> _parseList<T>(
  Object? raw,
  T Function(Map<String, dynamic> json) fromJson,
) =>
    raw is List
        ? raw
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => fromJson(Map<String, dynamic>.from(m)))
            .toList(growable: false)
        : List<T>.unmodifiable(const []);
