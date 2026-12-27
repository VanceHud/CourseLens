import '../../core/ai/ai_models.dart';
import '../../core/ai/ai_transport.dart';

AiTransport createPlatformAiTransportImpl() => const _StubAiTransport();

class _StubAiTransport implements AiTransport {
  const _StubAiTransport();

  @override
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  }) =>
      Stream<AiStreamChunk>.error(
        const AiTransportException('当前运行环境不支持直接发起 AI 网络请求'),
      );

  @override
  Future<AiConnectionTestResult> testConnectionAndFetchModels({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  }) async =>
      AiConnectionTestResult(
        ok: false,
        message: '当前运行环境不支持 AI 连通性测试',
      );

  @override
  void dispose() {}
}
