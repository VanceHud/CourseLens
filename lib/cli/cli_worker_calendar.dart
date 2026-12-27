import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/courselens_core.dart';
import '../data/http/gateway_response_decoder.dart';
import '../data/http/worker_session_http_engine.dart';

/// 有状态 Worker 云端 WebCAL 配置与元数据（`GET /v1/calendar/config`）。
class CliWorkerCalendarConfig {
  const CliWorkerCalendarConfig({
    required this.enabled,
    required this.hasToken,
    required this.tokenHint,
    required this.hasSnapshot,
    required this.snapshotUpdatedAt,
    required this.classCount,
    required this.examCount,
    required this.mergedMonitorExamCount,
    required this.calendarName,
    required this.termId,
    required this.etag,
  });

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

  Map<String, Object?> toJson() => <String, Object?>{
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

  factory CliWorkerCalendarConfig.fromJson(Map<String, dynamic> json) =>
      CliWorkerCalendarConfig(
        enabled: json['enabled'] == true,
        hasToken: json['hasToken'] == true,
        tokenHint: (json['tokenHint'] as String? ?? '').trim(),
        hasSnapshot: json['hasSnapshot'] == true,
        snapshotUpdatedAt: json['snapshotUpdatedAt'] as String?,
        classCount: (json['classCount'] as num?)?.toInt() ?? 0,
        examCount: (json['examCount'] as num?)?.toInt() ?? 0,
        mergedMonitorExamCount:
            (json['mergedMonitorExamCount'] as num?)?.toInt() ?? 0,
        calendarName: (json['calendarName'] as String? ?? '').trim(),
        termId: (json['termId'] as String? ?? '').trim(),
        etag: (json['etag'] as String? ?? '').trim(),
      );
}

/// WebCAL 三路只读订阅地址组（综合 / 仅课表 / 仅考试）。
class CliWorkerCalendarFeedUrls {
  const CliWorkerCalendarFeedUrls({
    required this.all,
    required this.classes,
    required this.exams,
  });

  final String all;
  final String classes;
  final String exams;

  Map<String, Object?> toJson() => <String, Object?>{
        'all': all,
        'classes': classes,
        'exams': exams,
      };

  factory CliWorkerCalendarFeedUrls.fromJson(Object? raw) {
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    return CliWorkerCalendarFeedUrls(
      all: (map['all'] as String? ?? '').trim(),
      classes: (map['classes'] as String? ?? '').trim(),
      exams: (map['exams'] as String? ?? '').trim(),
    );
  }
}

/// 签发或轮换云端只读 WebCAL 订阅令牌的响应（`POST /v1/calendar/token/rotate`）。
class CliWorkerCalendarTokenResult {
  const CliWorkerCalendarTokenResult({
    required this.enabled,
    required this.token,
    required this.tokenHint,
    required this.feedPath,
    required this.urls,
    required this.webcalUrls,
  });

  final bool enabled;
  final String token;
  final String tokenHint;
  final String feedPath;
  final CliWorkerCalendarFeedUrls urls;
  final CliWorkerCalendarFeedUrls webcalUrls;

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'token': token,
        'tokenHint': tokenHint,
        'feedPath': feedPath,
        'urls': urls.toJson(),
        'webcalUrls': webcalUrls.toJson(),
      };

  factory CliWorkerCalendarTokenResult.fromJson(Map<String, dynamic> json) =>
      CliWorkerCalendarTokenResult(
        enabled: json['enabled'] == true,
        token: (json['token'] as String? ?? '').trim(),
        tokenHint: (json['tokenHint'] as String? ?? '').trim(),
        feedPath: (json['feedPath'] as String? ?? '').trim(),
        urls: CliWorkerCalendarFeedUrls.fromJson(json['urls']),
        webcalUrls: CliWorkerCalendarFeedUrls.fromJson(json['webcalUrls']),
      );

  @override
  String toString() =>
      'CliWorkerCalendarTokenResult(enabled: $enabled, tokenHint: $tokenHint)';
}

/// 上传脱敏日历快照至云端 Durable Object 的响应（`PUT /v1/calendar/snapshot`）。
class CliWorkerCalendarSyncResult {
  const CliWorkerCalendarSyncResult({
    required this.classCount,
    required this.examCount,
    required this.mergedMonitorExamCount,
    required this.updatedAt,
    required this.etag,
  });

  final int classCount;
  final int examCount;
  final int mergedMonitorExamCount;
  final String? updatedAt;
  final String etag;

  Map<String, Object?> toJson() => <String, Object?>{
        'classCount': classCount,
        'examCount': examCount,
        'mergedMonitorExamCount': mergedMonitorExamCount,
        'updatedAt': updatedAt,
        'etag': etag,
      };

  factory CliWorkerCalendarSyncResult.fromJson(Map<String, dynamic> json) =>
      CliWorkerCalendarSyncResult(
        classCount: (json['classCount'] as num?)?.toInt() ?? 0,
        examCount: (json['examCount'] as num?)?.toInt() ?? 0,
        mergedMonitorExamCount:
            (json['mergedMonitorExamCount'] as num?)?.toInt() ?? 0,
        updatedAt: json['updatedAt'] as String?,
        etag: (json['etag'] as String? ?? '').trim(),
      );
}

/// 吊销云端 WebCAL 订阅并清空快照的响应（`DELETE /v1/calendar`）。
class CliWorkerCalendarDeleteResult {
  const CliWorkerCalendarDeleteResult({required this.cleared});

  final bool cleared;

  Map<String, Object?> toJson() => <String, Object?>{
        'cleared': cleared,
      };

  factory CliWorkerCalendarDeleteResult.fromJson(Map<String, dynamic> json) =>
      CliWorkerCalendarDeleteResult(
        cleared: json['cleared'] == true,
      );
}

/// 原生 CLI 自包含的有状态 Worker WebCAL 控制面客户端（纯 Dart，不依赖 `lib/data/` 新增符号）。
class CliWorkerCalendarClient {
  const CliWorkerCalendarClient._();

  static const Duration _controlTimeout = Duration(seconds: 20);

  static const GatewayResponseDecoder _decoder = GatewayResponseDecoder(
    unexpectedResponsePrefix: '有状态 Worker 日历接口返回了非预期响应',
    requestFailedPrefix: 'Worker 日历接口请求失败',
  );

  /// 规范化 Worker 根地址（兼容末尾附带 `/v1/calendar*` 路径，并复用 HTTPS / 环回安全策略校验）。
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final qIdx = trimmed.indexOf('?');
    if (qIdx >= 0) trimmed = trimmed.substring(0, qIdx);
    final hIdx = trimmed.indexOf('#');
    if (hIdx >= 0) trimmed = trimmed.substring(0, hIdx);
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    const calendarSuffixes = <String>[
      '/v1/calendar/token/rotate',
      '/v1/calendar/snapshot',
      '/v1/calendar/config',
      '/v1/calendar',
    ];
    for (final suffix in calendarSuffixes) {
      if (trimmed.toLowerCase().endsWith(suffix)) {
        trimmed = trimmed.substring(0, trimmed.length - suffix.length);
        break;
      }
    }
    return WorkerSessionHttpEngine.normalizeWorkerBaseUrl(trimmed);
  }

  /// 查询云端 WebCAL 订阅配置与快照摘要（`GET /v1/calendar/config`）。
  static Future<CliWorkerCalendarConfig> fetchConfig({
    required String workerBaseUrl,
    required String apiKey,
    http.Client? client,
    Duration timeout = _controlTimeout,
  }) async {
    final decoded = await _callJson(
      workerBaseUrl: workerBaseUrl,
      apiKey: apiKey,
      method: 'GET',
      subPath: '/v1/calendar/config',
      client: client,
      timeout: timeout,
    );
    return CliWorkerCalendarConfig.fromJson(decoded);
  }

  /// 启用或轮换云端只读 WebCAL 订阅令牌（`POST /v1/calendar/token/rotate`）。
  static Future<CliWorkerCalendarTokenResult> rotateToken({
    required String workerBaseUrl,
    required String apiKey,
    http.Client? client,
    Duration timeout = _controlTimeout,
  }) async {
    final decoded = await _callJson(
      workerBaseUrl: workerBaseUrl,
      apiKey: apiKey,
      method: 'POST',
      subPath: '/v1/calendar/token/rotate',
      client: client,
      timeout: timeout,
    );
    return CliWorkerCalendarTokenResult.fromJson(decoded);
  }

  /// 上传脱敏课表与考试快照至云端 Durable Object（`PUT /v1/calendar/snapshot`）。
  static Future<CliWorkerCalendarSyncResult> putSnapshot({
    required String workerBaseUrl,
    required String apiKey,
    required CalendarSyncPayload payload,
    http.Client? client,
    Duration timeout = _controlTimeout,
  }) async {
    final decoded = await _callJson(
      workerBaseUrl: workerBaseUrl,
      apiKey: apiKey,
      method: 'PUT',
      subPath: '/v1/calendar/snapshot',
      body: payload.toJson(),
      client: client,
      timeout: timeout,
    );
    return CliWorkerCalendarSyncResult.fromJson(decoded);
  }

  /// 吊销 WebCAL 订阅令牌并清空云端日历快照（`DELETE /v1/calendar`）。
  static Future<CliWorkerCalendarDeleteResult> disableCalendar({
    required String workerBaseUrl,
    required String apiKey,
    http.Client? client,
    Duration timeout = _controlTimeout,
  }) async {
    final decoded = await _callJson(
      workerBaseUrl: workerBaseUrl,
      apiKey: apiKey,
      method: 'DELETE',
      subPath: '/v1/calendar',
      client: client,
      timeout: timeout,
    );
    return CliWorkerCalendarDeleteResult.fromJson(decoded);
  }

  static Future<Map<String, dynamic>> _callJson({
    required String workerBaseUrl,
    required String apiKey,
    required String method,
    required String subPath,
    Map<String, Object?>? body,
    http.Client? client,
    required Duration timeout,
  }) async {
    final normalized = normalizeBaseUrl(workerBaseUrl);
    if (normalized.isEmpty) {
      throw const AcademicException(
        AcademicStatus.VALIDATION_FAILED,
        '未提供有状态 Worker 地址',
      );
    }
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      throw const AcademicException(
        AcademicStatus.INVALID_CREDENTIALS,
        '未提供 Worker API Key',
      );
    }

    final uri = Uri.tryParse('$normalized$subPath');
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      throw AcademicException(
        AcademicStatus.VALIDATION_FAILED,
        'Worker 地址格式无效：$workerBaseUrl',
      );
    }

    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    try {
      final request = http.Request(method.toUpperCase(), uri)
        ..followRedirects = false
        ..headers.addAll(<String, String>{
          'Accept': 'application/json',
          'Authorization': 'Bearer $cleanKey',
          if (body != null) 'Content-Type': 'application/json',
        });
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final raw = await activeClient
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      if (raw.statusCode >= 300 && raw.statusCode < 400) {
        throw AcademicException(
          AcademicStatus.UNTRUSTED_URL,
          '安全策略拦截：有状态 Worker 日历控制接口返回了非预期重定向（HTTP ${raw.statusCode}），已拒绝自动跟随以避免泄露 API Key',
        );
      }
      return _decoder.decodeOrThrow(raw, mayHaveCommitted: false);
    } on AcademicException {
      rethrow;
    } on TimeoutException {
      throw const AcademicException(
        AcademicStatus.NETWORK_RETRYABLE,
        '连接有状态 Worker 日历接口超时，请检查 Worker 网关是否在线',
      );
    } catch (error) {
      throw AcademicException(
        AcademicStatus.NETWORK_RETRYABLE,
        '无法连接有状态 Worker 日历接口：$error',
      );
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
  }
}
