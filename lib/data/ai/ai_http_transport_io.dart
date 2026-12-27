import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_models.dart';
import '../../core/ai/ai_transport.dart';
import '../../core/ai/openai_sse_parser.dart';
import '../../core/net/host_policy.dart';
import '../../core/net/network_diagnostics.dart';

AiTransport createPlatformAiTransportImpl() => AiHttpTransportIo();

class _AiRedirectBlockedException implements Exception {
  const _AiRedirectBlockedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 原生四端（macOS / Windows / Android / iOS）真流式 OpenAI 兼容 HTTP 传输实现。
///
/// 每次流式会话使用独立短生命周期 [http.Client]，确保 [AiCancelToken.cancel]
/// 能立即中止底层 Socket，不泄露连接，且与教务 `CookieJar` 完全物理隔离；
/// 所有请求均禁用自动重定向并按 [HostPolicy] 校验目标主机与协议。
class AiHttpTransportIo implements AiTransport {
  AiHttpTransportIo({
    http.Client Function()? clientFactory,
    Duration connectTimeout = const Duration(seconds: 30),
    Duration streamIdleTimeout = const Duration(seconds: 120),
  })  : _clientFactory = clientFactory ?? http.Client.new,
        _connectTimeout = connectTimeout,
        _streamIdleTimeout = streamIdleTimeout;

  final http.Client Function() _clientFactory;
  final Duration _connectTimeout;

  /// 响应体连续无数据的最长等待时间；超时即判定为断流并中止连接。
  final Duration _streamIdleTimeout;

  static const int _maxSafeGetRedirectHops = 2;
  static const int _maxErrorBodyBytes = 256 * 1024;
  static const int _maxJsonBodyBytes = 16 * 1024 * 1024;

  @override
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  }) async* {
    if (cancelToken.isCancelled) {
      throw const AiTransportException('已取消生成', isCancelled: true);
    }

    final normalizedBase = _normalizeOrThrow(request.baseUrl);
    final uri = Uri.parse('$normalizedBase/chat/completions');
    final requireSecure = !AiEndpointProfile.isLoopbackUri(uri);
    _assertAllowedHost(uri, normalizedBase, requireSecure);

    final client = _clientFactory();
    void onCancel() {
      client.close();
    }

    cancelToken.addListener(onCancel);
    try {
      final httpReq = http.Request('POST', uri)
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..headers['Accept'] = 'text/event-stream, application/json'
        ..body = jsonEncode(request.toBodyJson());
      if (request.apiKey.trim().isNotEmpty) {
        httpReq.headers['Authorization'] = 'Bearer ${request.apiKey.trim()}';
      }

      final http.StreamedResponse response;
      try {
        response = await client.send(httpReq).timeout(_connectTimeout);
      } on TimeoutException {
        throw const AiTransportException(
          '连接 AI 服务超时（30 秒），请检查网络或 API Base URL',
          isNetworkError: true,
        );
      } catch (error) {
        if (cancelToken.isCancelled) {
          throw const AiTransportException('已取消生成', isCancelled: true);
        }
        if (NetworkDiagnostics.isNetworkFailure(error)) {
          final diag = NetworkDiagnostics.classify(error);
          throw AiTransportException(
            '无法连接 AI 模型服务：${diag.userMessage}',
            isNetworkError: true,
          );
        }
        throw AiTransportException(
          '无法连接 AI 端点：$error',
          isNetworkError: true,
        );
      }

      if (_isRedirectStatus(response.statusCode)) {
        _discardStream(response.stream);
        throw AiTransportException(
          '安全拦截：AI 对话接口返回重定向（HTTP ${response.statusCode}），已拒绝自动跳转以防凭据与对话数据泄露',
          statusCode: response.statusCode,
        );
      }

      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      final Stream<List<int>> bodyStream =
          response.stream.timeout(_streamIdleTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await _readAllUtf8(
          bodyStream,
          maxBytes: _maxErrorBodyBytes,
        );
        final parsed = OpenAiSseDecoder.parseHttpError(
          response.statusCode,
          body,
        );
        throw AiTransportException(
          parsed.message,
          statusCode: response.statusCode,
          isAuthError: parsed.isAuthError,
          isToolUnsupported: parsed.isToolUnsupported,
          isReasoningUnsupported: parsed.isReasoningUnsupported,
          isStreamOptionsUnsupported: parsed.isStreamOptionsUnsupported,
          isVisionUnsupported: parsed.isVisionUnsupported,
          isTemperatureUnsupported: parsed.isTemperatureUnsupported,
          isMaxTokensParamUnsupported: parsed.isMaxTokensParamUnsupported,
          isQuotaExhausted: parsed.isQuotaExhausted,
          retryAfterMs: AiTransportException.parseRetryAfterMs(
            response.headers['retry-after'],
          ),
        );
      }

      // 部分兼容网关在 stream=true 下仍可能返回完整 application/json，直接无缝兜底。
      if (contentType.contains('application/json') &&
          !contentType.contains('text/event-stream')) {
        final body = await _readAllUtf8(
          bodyStream,
          maxBytes: _maxJsonBodyBytes,
          truncate: false,
        );
        for (final chunk in OpenAiSseDecoder.parseNonStreamingJson(body)) {
          if (cancelToken.isCancelled) {
            throw const AiTransportException('已取消生成', isCancelled: true);
          }
          yield chunk;
        }
        return;
      }

      final sseDecoder = OpenAiSseDecoder();
      final pendingTexts = <String>[];
      final textSink = IncrementalStringSink(pendingTexts.add);
      final byteSink = const Utf8Decoder(allowMalformed: true)
          .startChunkedConversion(textSink);
      final rawFallback = StringBuffer();
      var emittedAny = false;

      try {
        await for (final bytes in bodyStream) {
          if (cancelToken.isCancelled) {
            throw const AiTransportException('已取消生成', isCancelled: true);
          }
          if (bytes.isEmpty) continue;
          byteSink.add(bytes);
          if (pendingTexts.isNotEmpty) {
            final text = pendingTexts.join();
            pendingTexts.clear();
            if (!emittedAny && rawFallback.length < 32768) {
              rawFallback.write(text);
            }
            for (final chunk in sseDecoder.addChunk(text)) {
              emittedAny = true;
              yield chunk;
            }
          }
          if (sseDecoder.isDone) break;
        }
      } catch (error) {
        if (error is AiTransportException) rethrow;
        if (cancelToken.isCancelled) {
          throw const AiTransportException('已取消生成', isCancelled: true);
        }
        if (error is TimeoutException) {
          throw _idleTimeoutException(_streamIdleTimeout);
        }
        throw AiTransportException(
          '流式读取中断：$error',
          isNetworkError: true,
        );
      }

      byteSink.close();
      if (!sseDecoder.isDone && pendingTexts.isNotEmpty) {
        final tail = pendingTexts.join();
        pendingTexts.clear();
        if (!emittedAny && rawFallback.length < 32768) {
          rawFallback.write(tail);
        }
        for (final chunk in sseDecoder.addChunk(tail)) {
          emittedAny = true;
          yield chunk;
        }
      }
      for (final chunk in sseDecoder.close()) {
        emittedAny = true;
        yield chunk;
      }

      // 若响应未标注 application/json 却以纯 JSON 文本返回，执行最后兜底解析。
      if (!emittedAny && rawFallback.isNotEmpty) {
        for (final chunk
            in OpenAiSseDecoder.parseNonStreamingJson(rawFallback.toString())) {
          yield chunk;
        }
      }
    } finally {
      cancelToken.removeListener(onCancel);
      client.close();
    }
  }

  @override
  Future<AiConnectionTestResult> testConnectionAndFetchModels({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  }) async {
    final String normalizedBase;
    try {
      normalizedBase = AiEndpointProfile.normalizeBaseUrl(baseUrl);
    } on FormatException catch (e) {
      return AiConnectionTestResult(ok: false, message: e.message);
    }

    final baseUri = Uri.parse(normalizedBase);
    final requireSecure = !AiEndpointProfile.isLoopbackUri(baseUri);
    final sw = Stopwatch()..start();
    final client = _clientFactory();
    try {
      final headers = <String, String>{
        'Accept': 'application/json',
        if (apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${apiKey.trim()}',
      };

      // 优先尝试 GET /models 拉取可用模型清单（禁用自动重定向，逐跳执行 HostPolicy 校验）。
      try {
        final modelsResp = await _sendValidatedRequest(
          client,
          method: 'GET',
          initialUri: Uri.parse('$normalizedBase/models'),
          allowedBase: normalizedBase,
          requireSecure: requireSecure,
          headers: headers,
          timeout: const Duration(seconds: 15),
          allowValidatedGetRedirect: true,
        );
        if (modelsResp.statusCode >= 200 && modelsResp.statusCode < 300) {
          final models = OpenAiSseDecoder.parseModelsListJson(
            utf8.decode(modelsResp.bodyBytes, allowMalformed: true),
          );
          sw.stop();
          return AiConnectionTestResult(
            ok: true,
            message: models.isEmpty
                ? '连接成功（${sw.elapsedMilliseconds}ms），该端点未返回模型列表，可手动填写模型名'
                : '连接成功（${sw.elapsedMilliseconds}ms），拉取到 ${models.length} 个可用模型',
            models: models,
            latencyMs: sw.elapsedMilliseconds,
          );
        }
        if (modelsResp.statusCode == 401 || modelsResp.statusCode == 403) {
          final err = OpenAiSseDecoder.parseHttpError(
            modelsResp.statusCode,
            utf8.decode(modelsResp.bodyBytes, allowMalformed: true),
          );
          return AiConnectionTestResult(
            ok: false,
            message: err.message,
            latencyMs: sw.elapsedMilliseconds,
          );
        }
      } on _AiRedirectBlockedException catch (error) {
        return AiConnectionTestResult(
          ok: false,
          message: error.message,
          latencyMs: sw.elapsedMilliseconds,
        );
      } on TimeoutException {
        return AiConnectionTestResult(
          ok: false,
          message: '连接超时（15 秒），请检查 Base URL 或网络环境',
          latencyMs: sw.elapsedMilliseconds,
        );
      } catch (_) {
        // 部分网关禁用 GET /models，继续降级最小对话探测。
      }

      final probeModel = (preferredModel ?? '').trim();
      if (probeModel.isEmpty) {
        return AiConnectionTestResult(
          ok: false,
          message: '该网关不支持自动拉取 /models，请先填写模型名称后再测试连接',
          latencyMs: sw.elapsedMilliseconds,
        );
      }

      final probeResp = await _sendValidatedRequest(
        client,
        method: 'POST',
        initialUri: Uri.parse('$normalizedBase/chat/completions'),
        allowedBase: normalizedBase,
        requireSecure: requireSecure,
        headers: <String, String>{
          ...headers,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(<String, Object?>{
          'model': probeModel,
          'messages': const <Map<String, String>>[
            <String, String>{'role': 'user', 'content': 'hi'},
          ],
          'max_tokens': 1,
          'stream': false,
        }),
        timeout: const Duration(seconds: 20),
        allowValidatedGetRedirect: false,
      );
      sw.stop();
      if (probeResp.statusCode >= 200 && probeResp.statusCode < 300) {
        return AiConnectionTestResult(
          ok: true,
          message: '模型「$probeModel」对话探测成功（${sw.elapsedMilliseconds}ms）',
          models: <String>[probeModel],
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      final err = OpenAiSseDecoder.parseHttpError(
        probeResp.statusCode,
        utf8.decode(probeResp.bodyBytes, allowMalformed: true),
      );
      return AiConnectionTestResult(
        ok: false,
        message: err.message,
        latencyMs: sw.elapsedMilliseconds,
      );
    } on _AiRedirectBlockedException catch (error) {
      return AiConnectionTestResult(
        ok: false,
        message: error.message,
        latencyMs: sw.elapsedMilliseconds,
      );
    } on TimeoutException {
      return AiConnectionTestResult(
        ok: false,
        message: '探测请求超时，请检查端点地址与网络连通性',
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (error) {
      if (NetworkDiagnostics.isNetworkFailure(error)) {
        final diag = NetworkDiagnostics.classify(error);
        return AiConnectionTestResult(
          ok: false,
          message: '无法连接 AI 模型服务：${diag.userMessage}',
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      return AiConnectionTestResult(
        ok: false,
        message: '连接失败：$error',
        latencyMs: sw.elapsedMilliseconds,
      );
    } finally {
      client.close();
    }
  }

  Future<http.Response> _sendValidatedRequest(
    http.Client client, {
    required String method,
    required Uri initialUri,
    required String allowedBase,
    required bool requireSecure,
    required Map<String, String> headers,
    String? body,
    required Duration timeout,
    required bool allowValidatedGetRedirect,
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop <= _maxSafeGetRedirectHops; hop++) {
      if (!HostPolicy.isAllowed(
        currentUri.toString(),
        <String>[allowedBase],
        requireSecure,
      )) {
        throw _AiRedirectBlockedException(
          '安全拦截：目标地址「${currentUri.host}」不符合已配置端点的 HostPolicy 安全策略',
        );
      }
      final req = http.Request(method, currentUri)
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers.addAll(headers);
      if (body != null) {
        req.body = body;
      }
      final streamed = await client.send(req).timeout(timeout);
      if (_isRedirectStatus(streamed.statusCode)) {
        final location = (streamed.headers['location'] ?? '').trim();
        _discardStream(streamed.stream);
        if (!allowValidatedGetRedirect) {
          throw _AiRedirectBlockedException(
            '安全拦截：AI 探测接口返回重定向（HTTP ${streamed.statusCode}），已拒绝自动跳转',
          );
        }
        if (location.isEmpty || hop >= _maxSafeGetRedirectHops) {
          throw _AiRedirectBlockedException(
            '安全拦截：AI 端点重定向次数过多或缺少 Location，已中止连接',
          );
        }
        final nextUri = currentUri.resolve(location);
        if (!HostPolicy.isAllowed(
          nextUri.toString(),
          <String>[allowedBase],
          requireSecure,
        )) {
          throw _AiRedirectBlockedException(
            '安全拦截：AI 端点尝试重定向至未配置主机「${nextUri.host}」，已按 HostPolicy 拦截',
          );
        }
        currentUri = nextUri;
        continue;
      }
      return http.Response.fromStream(streamed).timeout(timeout);
    }
    throw const _AiRedirectBlockedException('安全拦截：AI 端点重定向次数超限，已中止连接');
  }

  static bool _isRedirectStatus(int statusCode) =>
      statusCode >= 300 && statusCode < 400;

  static void _discardStream(http.ByteStream stream) {
    unawaited(
      stream.listen((_) {}, onError: (_, _) {}, cancelOnError: true).cancel(),
    );
  }

  static void _assertAllowedHost(
    Uri uri,
    String allowedBase,
    bool requireSecure,
  ) {
    if (!HostPolicy.isAllowed(
      uri.toString(),
      <String>[allowedBase],
      requireSecure,
    )) {
      throw AiTransportException(
        '安全拦截：目标地址「${uri.host}」未通过 HostPolicy 校验',
      );
    }
  }

  static String _normalizeOrThrow(String raw) {
    try {
      return AiEndpointProfile.normalizeBaseUrl(raw);
    } on FormatException catch (e) {
      throw AiTransportException(e.message);
    }
  }

  /// 读取响应体：错误响应超出 [maxBytes] 时截断，完整 JSON 应答（[truncate] 为 false）超限则显式报错。
  Future<String> _readAllUtf8(
    Stream<List<int>> stream, {
    required int maxBytes,
    bool truncate = true,
  }) async {
    final chunks = <int>[];
    try {
      await for (final part in stream) {
        chunks.addAll(part);
        if (chunks.length > maxBytes) {
          if (truncate) break;
          throw AiTransportException(
            'AI 接口返回的 JSON 应答超过 ${maxBytes ~/ (1024 * 1024)} MiB 上限，已中止读取',
          );
        }
      }
    } on TimeoutException {
      throw _idleTimeoutException(_streamIdleTimeout);
    }
    return utf8.decode(chunks, allowMalformed: true);
  }

  static AiTransportException _idleTimeoutException(Duration idle) =>
      AiTransportException(
        'AI 服务超过 ${idle.inSeconds} 秒未返回任何数据，连接已中断（已生成的内容已保留，可点击重试）',
        isNetworkError: true,
        isTimeout: true,
      );

  @override
  void dispose() {}
}
