import '../../core/ai/ai_transport.dart';
import 'ai_http_transport_stub.dart'
    if (dart.library.io) 'ai_http_transport_io.dart'
    if (dart.library.js_interop) 'ai_http_transport_web.dart';

/// 根据编译目标创建跨端 AI 流式传输引擎（完全隔离于教务 `HttpEngine` / `CookieJar`）：
/// - Android / iOS / macOS / Windows：`AiHttpTransportIo`（`package:http` 真流式 SSE + 秒级断流）
/// - Web（含 Wasm）：`AiHttpTransportWeb`（`window.fetch` + `ReadableStream` 真流式 SSE + `AbortController`）
AiTransport createPlatformAiTransport() => createPlatformAiTransportImpl();
