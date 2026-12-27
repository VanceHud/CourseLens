import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/ai/ai_config.dart';
import '../../core/ai/ai_models.dart';
import '../../core/ai/ai_transport.dart';
import '../../core/ai/openai_sse_parser.dart';

AiTransport createPlatformAiTransportImpl() => AiHttpTransportWeb();

/// Flutter Web（Wasm / JS）真流式 OpenAI 兼容传输实现。
///
/// 基于浏览器 `window.fetch` + `ReadableStreamDefaultReader` + `AbortController`
/// 实现逐 Token 流式输出与秒级中止，并准确诊断 CORS 跨域拦截。
class AiHttpTransportWeb implements AiTransport {
  AiHttpTransportWeb({
    Duration streamIdleTimeout = const Duration(seconds: 120),
  }) : _streamIdleTimeout = streamIdleTimeout;

  /// 响应体连续无数据的最长等待时间；超时即判定为断流并中止连接。
  final Duration _streamIdleTimeout;

  @override
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  }) async* {
    if (cancelToken.isCancelled) {
      throw const AiTransportException('已取消生成', isCancelled: true);
    }

    final String normalizedBase;
    try {
      normalizedBase = AiEndpointProfile.normalizeBaseUrl(request.baseUrl);
    } on FormatException catch (e) {
      throw AiTransportException(e.message);
    }

    final abortController = web.AbortController();
    void onCancel() {
      try {
        abortController.abort();
      } catch (_) {}
    }

    cancelToken.addListener(onCancel);
    try {
      final headers = web.Headers()
        ..append('Content-Type', 'application/json; charset=utf-8')
        ..append('Accept', 'text/event-stream, application/json');
      if (request.apiKey.trim().isNotEmpty) {
        headers.append('Authorization', 'Bearer ${request.apiKey.trim()}');
      }

      final init = web.RequestInit(
        method: 'POST',
        headers: headers,
        body: jsonEncode(request.toBodyJson()).toJS,
        signal: abortController.signal,
        redirect: 'manual',
      );

      final web.Response response;
      try {
        response = await web.window
            .fetch('$normalizedBase/chat/completions'.toJS, init)
            .toDart;
      } catch (error) {
        if (cancelToken.isCancelled) {
          throw const AiTransportException('已取消生成', isCancelled: true);
        }
        throw _classifyFetchError(error);
      }

      if (_isRedirectResponse(response)) {
        throw const AiTransportException(
          '安全拦截：AI 对话接口返回重定向，已拒绝自动跳转以防凭据与对话数据泄露',
        );
      }

      final status = response.status;
      final contentType =
          (response.headers.get('content-type') ?? '').toLowerCase();
      final body = _readBody(response, abortController, cancelToken);
      const utf8Decoder = Utf8Decoder(allowMalformed: true);
      if (status < 200 || status >= 300) {
        final parsed = OpenAiSseDecoder.parseHttpError(
          status,
          await utf8Decoder.bind(body).join(),
        );
        throw AiTransportException(
          parsed.message,
          statusCode: status,
          isAuthError: parsed.isAuthError,
          isToolUnsupported: parsed.isToolUnsupported,
          isReasoningUnsupported: parsed.isReasoningUnsupported,
          isStreamOptionsUnsupported: parsed.isStreamOptionsUnsupported,
          isVisionUnsupported: parsed.isVisionUnsupported,
          isTemperatureUnsupported: parsed.isTemperatureUnsupported,
          isMaxTokensParamUnsupported: parsed.isMaxTokensParamUnsupported,
          isQuotaExhausted: parsed.isQuotaExhausted,
          retryAfterMs: AiTransportException.parseRetryAfterMs(
            response.headers.get('retry-after'),
          ),
        );
      }

      if (contentType.contains('application/json') &&
          !contentType.contains('text/event-stream')) {
        final json = await utf8Decoder.bind(body).join();
        for (final chunk in OpenAiSseDecoder.parseNonStreamingJson(json)) {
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

      await for (final bytes in body) {
        byteSink.add(bytes);
        if (pendingTexts.isEmpty) continue;
        final text = pendingTexts.join();
        pendingTexts.clear();
        if (!emittedAny && rawFallback.length < 32768) {
          rawFallback.write(text);
        }
        for (final chunk in sseDecoder.addChunk(text)) {
          emittedAny = true;
          yield chunk;
        }
        if (sseDecoder.isDone) break;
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

      if (!emittedAny && rawFallback.isNotEmpty) {
        for (final chunk
            in OpenAiSseDecoder.parseNonStreamingJson(rawFallback.toString())) {
          yield chunk;
        }
      }
    } finally {
      cancelToken.removeListener(onCancel);
    }
  }

  /// 所有响应都逐块读取，每收到一块就重新计算空闲时限。
  Stream<List<int>> _readBody(
    web.Response response,
    web.AbortController abortController,
    AiCancelToken cancelToken,
  ) async* {
    final body = response.body;
    if (body == null) return;
    final reader = body.getReader() as web.ReadableStreamDefaultReader;
    var reachedEnd = false;
    try {
      while (true) {
        if (cancelToken.isCancelled) {
          throw const AiTransportException('已取消生成', isCancelled: true);
        }
        final result = await reader.read().toDart.timeout(_streamIdleTimeout);
        if (result.done) {
          reachedEnd = true;
          break;
        }
        final chunk = (result.value as JSUint8Array).toDart;
        if (chunk.isNotEmpty) yield chunk;
      }
    } catch (error) {
      if (cancelToken.isCancelled) {
        throw const AiTransportException('已取消生成', isCancelled: true);
      }
      if (error is TimeoutException) {
        throw AiTransportException(
          'AI 服务超过 ${_streamIdleTimeout.inSeconds} 秒未返回任何数据，连接已中断（已生成的内容已保留，可点击重试）',
          isNetworkError: true,
          isTimeout: true,
        );
      }
      throw AiTransportException('浏览器读取响应中断：$error', isNetworkError: true);
    } finally {
      if (!reachedEnd) {
        try {
          unawaited(reader.cancel().toDart.catchError((_) => null));
        } finally {
          abortController.abort();
        }
      }
      reader.releaseLock();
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

    final sw = Stopwatch()..start();
    final headers = web.Headers()..append('Accept', 'application/json');
    if (apiKey.trim().isNotEmpty) {
      headers.append('Authorization', 'Bearer ${apiKey.trim()}');
    }

    try {
      final resp = await web.window
          .fetch(
            '$normalizedBase/models'.toJS,
            web.RequestInit(
              method: 'GET',
              headers: headers,
              redirect: 'manual',
            ),
          )
          .toDart;
      if (_isRedirectResponse(resp)) {
        return AiConnectionTestResult(
          ok: false,
          message: '安全拦截：AI 端点返回重定向，已拒绝自动跳转以防凭据泄露',
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      final body = (await resp.text().toDart).toDart;
      sw.stop();
      if (resp.status >= 200 && resp.status < 300) {
        final models = OpenAiSseDecoder.parseModelsListJson(body);
        return AiConnectionTestResult(
          ok: true,
          message: models.isEmpty
              ? '连接成功（${sw.elapsedMilliseconds}ms），该端点未返回模型列表，可手动填写模型名'
              : '连接成功（${sw.elapsedMilliseconds}ms），拉取到 ${models.length} 个可用模型',
          models: models,
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      if (resp.status == 401 || resp.status == 403) {
        final err = OpenAiSseDecoder.parseHttpError(resp.status, body);
        return AiConnectionTestResult(
          ok: false,
          message: err.message,
          latencyMs: sw.elapsedMilliseconds,
        );
      }
    } catch (error) {
      final classified = _classifyFetchError(error);
      if (classified.isCorsError) {
        return AiConnectionTestResult(
          ok: false,
          message: classified.message,
          latencyMs: sw.elapsedMilliseconds,
        );
      }
    }

    final probeModel = (preferredModel ?? '').trim();
    if (probeModel.isEmpty) {
      return AiConnectionTestResult(
        ok: false,
        message: '该端点不支持 GET /models，请先填写模型名称后再测试连接',
        latencyMs: sw.elapsedMilliseconds,
      );
    }

    try {
      headers.append('Content-Type', 'application/json; charset=utf-8');
      final probeResp = await web.window
          .fetch(
            '$normalizedBase/chat/completions'.toJS,
            web.RequestInit(
              method: 'POST',
              headers: headers,
              redirect: 'manual',
              body: jsonEncode(<String, Object?>{
                'model': probeModel,
                'messages': const <Map<String, String>>[
                  <String, String>{'role': 'user', 'content': 'hi'},
                ],
                'max_tokens': 1,
                'stream': false,
              }).toJS,
            ),
          )
          .toDart;
      if (_isRedirectResponse(probeResp)) {
        return AiConnectionTestResult(
          ok: false,
          message: '安全拦截：AI 探测接口返回重定向，已拒绝自动跳转以防凭据泄露',
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      final body = (await probeResp.text().toDart).toDart;
      sw.stop();
      if (probeResp.status >= 200 && probeResp.status < 300) {
        return AiConnectionTestResult(
          ok: true,
          message: '模型「$probeModel」对话探测成功（${sw.elapsedMilliseconds}ms）',
          models: <String>[probeModel],
          latencyMs: sw.elapsedMilliseconds,
        );
      }
      final err = OpenAiSseDecoder.parseHttpError(probeResp.status, body);
      return AiConnectionTestResult(
        ok: false,
        message: err.message,
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (error) {
      final classified = _classifyFetchError(error);
      return AiConnectionTestResult(
        ok: false,
        message: classified.message,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
  }

  static bool _isRedirectResponse(web.Response response) =>
      response.type == 'opaqueredirect' ||
      response.redirected ||
      (response.status >= 300 && response.status < 400);

  static AiTransportException _classifyFetchError(Object error) {
    var browserOffline = false;
    try {
      browserOffline = !web.window.navigator.onLine;
    } catch (_) {}
    if (browserOffline) {
      return const AiTransportException(
        '当前设备处于离线状态，无法连接 AI 模型服务；你仍可在「课表」与「学业」页离线查阅已缓存数据。',
        isNetworkError: true,
      );
    }
    final msg = error.toString();
    final lower = msg.toLowerCase();
    final likelyCors = lower.contains('failed to fetch') ||
        lower.contains('load failed') ||
        lower.contains('networkerror') ||
        lower.contains('typeerror');
    if (likelyCors) {
      return const AiTransportException(
        '浏览器跨域策略（CORS）或网络阻断了直连该 AI 端点。请改用支持 CORS 的端点（如 DeepSeek / OpenRouter / 已放行 CORS 的自建网关），或使用 CourseLens 原生桌面/移动客户端。',
        isCorsError: true,
        isNetworkError: true,
      );
    }
    return AiTransportException('网络请求失败：$msg', isNetworkError: true);
  }

  @override
  void dispose() {}
}
