import 'dart:async';

import 'package:http_parser/http_parser.dart' show parseHttpDate;

import 'ai_config.dart';
import 'ai_models.dart';

/// 可取消的 AI 流式请求令牌（点击「停止生成」时立即中断底层 HTTP 流）。
class AiCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {
        // 忽略单个取消回调异常，确保所有监听器均被通知。
      }
    }
  }
}

/// 标准化 AI 传输异常（便于上层精确区分 CORS、鉴权失败、非工具/思考参数/流式用量降级、多模态不支持与主动取消）。
class AiTransportException implements Exception {
  const AiTransportException(
    this.message, {
    this.statusCode,
    this.isCorsError = false,
    this.isAuthError = false,
    this.isToolUnsupported = false,
    this.isReasoningUnsupported = false,
    this.isStreamOptionsUnsupported = false,
    this.isVisionUnsupported = false,
    this.isTemperatureUnsupported = false,
    this.isMaxTokensParamUnsupported = false,
    this.isQuotaExhausted = false,
    this.isCancelled = false,
    this.isNetworkError = false,
    this.isTimeout = false,
    this.retryAfterMs,
  });

  final String message;
  final int? statusCode;
  final bool isCorsError;
  final bool isAuthError;
  final bool isToolUnsupported;
  final bool isReasoningUnsupported;
  final bool isStreamOptionsUnsupported;
  final bool isVisionUnsupported;

  /// 模型拒绝自定义 `temperature`（如仅接受默认值的推理模型）。
  final bool isTemperatureUnsupported;

  /// 模型拒绝旧版 `max_tokens`，要求改用 `max_completion_tokens`。
  final bool isMaxTokensParamUnsupported;

  /// 账户余额或额度已耗尽（重试无意义）。
  final bool isQuotaExhausted;
  final bool isCancelled;
  final bool isNetworkError;

  /// 连接已建立但超过空闲时限未收到任何数据。
  final bool isTimeout;

  /// 服务端通过 `Retry-After` 建议的等待毫秒数。
  final int? retryAfterMs;

  static int? parseRetryAfterMs(String? raw, {DateTime? now}) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    final seconds = double.tryParse(value);
    if (seconds != null) {
      if (!seconds.isFinite || seconds < 0) return null;
      return (seconds * 1000).clamp(0, 0x1fffffffffffff).round();
    }
    try {
      final current = (now ?? DateTime.now()).toUtc();
      var date = parseHttpDate(value);
      // http_parser 将 RFC 850 的两位年份固定解释在 1900 年代。
      if (value.contains('-') && date.year + 100 <= current.year + 50) {
        date = date.copyWith(year: date.year + 100);
      }
      return date.isAfter(current) ? date.difference(current).inMilliseconds : 0;
    } on FormatException {
      return null;
    }
  }

  /// 是否为可短暂等待后自动重试的服务端瞬时错误（限流或 5xx，且非额度耗尽）。
  bool get isTransientServerError {
    final code = statusCode;
    if (code == null || isQuotaExhausted) return false;
    return code == 429 || (code >= 500 && code <= 599);
  }

  @override
  String toString() => 'AiTransportException($message)';
}

/// 某个端点与模型组合已探明的请求参数兼容性（避免每轮对话重复触发同一降级重试）。
class AiRequestQuirks {
  const AiRequestQuirks({
    this.allowTools = true,
    this.sendReasoningEffort = true,
    this.includeStreamUsage = true,
    this.sendTemperature = true,
    this.useMaxCompletionTokens = false,
  });

  static const AiRequestQuirks standard = AiRequestQuirks();

  final bool allowTools;
  final bool sendReasoningEffort;
  final bool includeStreamUsage;
  final bool sendTemperature;
  final bool useMaxCompletionTokens;

  AiRequestQuirks copyWith({
    bool? allowTools,
    bool? sendReasoningEffort,
    bool? includeStreamUsage,
    bool? sendTemperature,
    bool? useMaxCompletionTokens,
  }) =>
      AiRequestQuirks(
        allowTools: allowTools ?? this.allowTools,
        sendReasoningEffort: sendReasoningEffort ?? this.sendReasoningEffort,
        includeStreamUsage: includeStreamUsage ?? this.includeStreamUsage,
        sendTemperature: sendTemperature ?? this.sendTemperature,
        useMaxCompletionTokens:
            useMaxCompletionTokens ?? this.useMaxCompletionTokens,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiRequestQuirks &&
          allowTools == other.allowTools &&
          sendReasoningEffort == other.sendReasoningEffort &&
          includeStreamUsage == other.includeStreamUsage &&
          sendTemperature == other.sendTemperature &&
          useMaxCompletionTokens == other.useMaxCompletionTokens;

  @override
  int get hashCode => Object.hash(
        allowTools,
        sendReasoningEffort,
        includeStreamUsage,
        sendTemperature,
        useMaxCompletionTokens,
      );
}

/// 发往 OpenAI 兼容 `/chat/completions` 端点的纯 Dart 请求载荷。
class AiChatRequest {
  AiChatRequest({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required List<Map<String, Object?>> messages,
    List<Map<String, Object?>> tools = const <Map<String, Object?>>[],
    this.temperature = 0.4,
    this.maxTokens,
    this.thinkingLevel = AiThinkingLevel.auto,
    this.includeUsage = true,
    this.sendTemperature = true,
    this.useMaxCompletionTokens = false,
    this.stream = true,
  })  : messages = List.unmodifiable(messages),
        tools = List.unmodifiable(tools);

  final String baseUrl;
  final String apiKey;
  final String model;
  final List<Map<String, Object?>> messages;
  final List<Map<String, Object?>> tools;
  final double temperature;
  final int? maxTokens;
  final AiThinkingLevel thinkingLevel;
  final bool includeUsage;
  final bool sendTemperature;
  final bool useMaxCompletionTokens;
  final bool stream;

  Uri get endpointUri => Uri.parse('$baseUrl/chat/completions');

  Map<String, Object?> toBodyJson() {
    final effort = thinkingLevel.wireEffort;
    return <String, Object?>{
      'model': model,
      'messages': messages,
      'stream': stream,
      if (stream && includeUsage)
        'stream_options': const <String, Object>{'include_usage': true},
      if (sendTemperature) 'temperature': temperature,
      if (maxTokens != null && maxTokens! > 0)
        (useMaxCompletionTokens ? 'max_completion_tokens' : 'max_tokens'):
            maxTokens,
      'reasoning_effort': ?effort,
      if (tools.isNotEmpty) 'tools': tools,
      if (tools.isNotEmpty) 'tool_choice': 'auto',
    };
  }
}

/// 连通性探测与 `/models` 拉取结果。
class AiConnectionTestResult {
  AiConnectionTestResult({
    required this.ok,
    required this.message,
    List<String> models = const <String>[],
    this.latencyMs = 0,
  }) : models = List.unmodifiable(models);

  final bool ok;
  final String message;
  final List<String> models;
  final int latencyMs;
}

/// 纯 Dart AI 模型传输抽象端口（隔离于教务 `HttpEngine` / `CookieJar`，零教务凭据泄漏）。
abstract class AiTransport {
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  });

  Future<AiConnectionTestResult> testConnectionAndFetchModels({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  });

  void dispose() {}
}

/// 测试与离线演示专用确定性 AI 传输桩。
class MockAiTransport implements AiTransport {
  MockAiTransport({
    required this.onStream,
    this.onTestConnection,
  });

  final Stream<AiStreamChunk> Function(
    AiChatRequest request,
    AiCancelToken cancelToken,
  ) onStream;

  final Future<AiConnectionTestResult> Function({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  })? onTestConnection;

  final List<AiChatRequest> recordedRequests = <AiChatRequest>[];

  @override
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  }) {
    recordedRequests.add(request);
    return onStream(request, cancelToken);
  }

  @override
  Future<AiConnectionTestResult> testConnectionAndFetchModels({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  }) async {
    final handler = onTestConnection;
    if (handler != null) {
      return handler(
        baseUrl: baseUrl,
        apiKey: apiKey,
        preferredModel: preferredModel,
      );
    }
    return AiConnectionTestResult(
      ok: true,
      message: '连接成功（Mock 端点，发现 2 个模型）',
      models: const <String>['deepseek-chat', 'gpt-4.1-mini'],
      latencyMs: 12,
    );
  }

  @override
  void dispose() {}
}
