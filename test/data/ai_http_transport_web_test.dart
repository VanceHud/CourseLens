@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:courselens/core/ai/ai_models.dart';
import 'package:courselens/core/ai/ai_transport.dart';
import 'package:courselens/data/ai/ai_http_transport_web.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  final request = AiChatRequest(
    baseUrl: 'https://example.edu/v1',
    apiKey: '',
    model: 'test',
    messages: const [
      {'role': 'user', 'content': 'hello'},
    ],
  );

  late web.AbortSignal signal;
  void serve(
    web.ReadableStream body, {
    int status = 200,
    String type = 'application/json',
  }) {
    final original = globalContext['fetch'];
    addTearDown(() => globalContext['fetch'] = original);
    globalContext['fetch'] = ((JSAny url, web.RequestInit init) {
      signal = init.signal!;
      final headers = web.Headers()..append('content-type', type);
      return Future.value(
        web.Response(body, web.ResponseInit(status: status, headers: headers)),
      ).toJS;
    }).toJS;
  }

  for (final status in [200, 429]) {
    test('HTTP $status JSON 正文中途停住会超时并中止读取', () async {
      var cancelled = false;
      final source = JSObject()
        ..['start'] = ((web.ReadableStreamDefaultController c) {
          c.enqueue(utf8.encode('{').toJS);
        }).toJS
        ..['cancel'] = (() {
          cancelled = true;
        }).toJS;
      serve(web.ReadableStream(source), status: status);
      final transport = AiHttpTransportWeb(
        streamIdleTimeout: const Duration(milliseconds: 100),
      );
      final result = transport
          .streamChatCompletion(request: request, cancelToken: AiCancelToken())
          .toList();
      await expectLater(
        result,
        throwsA(
          isA<AiTransportException>().having(
            (e) => e.isTimeout,
            'isTimeout',
            isTrue,
          ),
        ),
      );
      expect(signal.aborted, isTrue);
      expect(cancelled, isTrue);
    });
  }

  test('主动取消正在读取的 JSON 会中止请求并报告取消', () async {
    final reading = Completer<void>();
    final source = JSObject()
      ..['pull'] = ((web.ReadableStreamDefaultController controller) {
        signal.addEventListener(
          'abort',
          ((web.Event _) {
            controller.error('aborted'.toJS);
          }).toJS,
        );
        reading.complete();
      }).toJS;
    // 不做预读，直到传输层调用 reader.read() 才开始等待。
    serve(web.ReadableStream(source, web.QueuingStrategy(highWaterMark: 0)));
    final token = AiCancelToken();
    final result = AiHttpTransportWeb()
        .streamChatCompletion(request: request, cancelToken: token)
        .toList();
    await reading.future;
    token.cancel();
    await expectLater(
      result,
      throwsA(
        isA<AiTransportException>().having(
          (e) => e.isCancelled,
          'isCancelled',
          isTrue,
        ),
      ),
    );
    expect(signal.aborted, isTrue);
  });

  test('JSON 正文持续分块返回时，总耗时可超过空闲时限', () async {
    final parts = [
      '{"choices":[',
      '{"message":',
      '{"content":',
      '"中文"}',
      '}]}',
    ];
    final source = JSObject()
      ..['pull'] = ((web.ReadableStreamDefaultController c) {
        return Future<void>.delayed(const Duration(milliseconds: 100), () {
          c.enqueue(utf8.encode(parts.removeAt(0)).toJS);
          if (parts.isEmpty) c.close();
        }).toJS;
      }).toJS;
    serve(web.ReadableStream(source));
    final transport = AiHttpTransportWeb(
      streamIdleTimeout: const Duration(milliseconds: 350),
    );
    final chunks = await transport
        .streamChatCompletion(request: request, cancelToken: AiCancelToken())
        .toList();
    expect(chunks.whereType<AiContentDelta>().single.text, '中文');
    expect(signal.aborted, isFalse);
  });

  test('SSE 收到 DONE 后释放未关闭的响应', () async {
    final source = JSObject()
      ..['start'] = ((web.ReadableStreamDefaultController c) {
        c.enqueue(
          utf8
              .encode(
                'data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n',
              )
              .toJS,
        );
      }).toJS;
    serve(web.ReadableStream(source), type: 'text/event-stream');
    final chunks = await AiHttpTransportWeb()
        .streamChatCompletion(request: request, cancelToken: AiCancelToken())
        .toList();
    expect(chunks.whereType<AiContentDelta>().single.text, 'ok');
    expect(signal.aborted, isTrue);
  });
}
