import 'dart:async';
import 'dart:convert';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/ai/ai_http_transport_io.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _ScriptedHttpClient extends http.BaseClient {
  _ScriptedHttpClient(this._handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
      _handler;
  final List<http.BaseRequest> recordedRequests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    recordedRequests.add(request);
    return _handler(request);
  }
}

class _StubToolExecutor implements AiToolExecutor {
  _StubToolExecutor(this.onExecute, {this.fallbackSnapshot = '{"ok":true}'});

  final Future<AiToolExecutionResult> Function(
    String name,
    Map<String, dynamic> args,
  ) onExecute;
  final String fallbackSnapshot;
  final List<(String, Map<String, dynamic>)> calls =
      <(String, Map<String, dynamic>)>[];

  @override
  Future<AiToolExecutionResult> executeTool(
    String name,
    Map<String, dynamic> arguments,
  ) {
    calls.add((name, arguments));
    return onExecute(name, arguments);
  }

  @override
  Future<String> buildFallbackContextSnapshot() async => fallbackSnapshot;
}

void main() {
  group('AiEndpointProfile URL & API Key 安全规范化', () {
    test('规范化合法 HTTPS/HTTP URL，自动剥离尾斜杠与 /chat/completions 后缀', () {
      expect(
        AiEndpointProfile.normalizeBaseUrl(
          'https://api.deepseek.com/v1/chat/completions/',
        ),
        'https://api.deepseek.com/v1',
      );
      expect(
        AiEndpointProfile.normalizeBaseUrl('http://127.0.0.1:11434/v1/models'),
        'http://127.0.0.1:11434/v1',
      );
    });

    test('严格拒绝非法协议、含 userinfo 的钓鱼地址和查询串', () {
      expect(
        () => AiEndpointProfile.normalizeBaseUrl('javascript:alert(1)'),
        throwsFormatException,
      );
      expect(
        () => AiEndpointProfile.normalizeBaseUrl(
          'https://api.openai.com@evil.example/v1',
        ),
        throwsFormatException,
      );
      expect(
        () => AiEndpointProfile.normalizeBaseUrl(
          'https://api.openai.com/v1?key=secret',
        ),
        throwsFormatException,
      );
      // CWE-319：拒绝远程明文 HTTP 端点，仅允许本机回环使用明文 HTTP
      expect(
        () => AiEndpointProfile.normalizeBaseUrl('http://api.deepseek.com/v1'),
        throwsFormatException,
      );
      expect(
        () => AiEndpointProfile.normalizeBaseUrl('http://192.168.1.20:8000/v1'),
        throwsFormatException,
      );
      expect(
        AiEndpointProfile.normalizeBaseUrl('http://localhost:11434/v1'),
        'http://localhost:11434/v1',
      );
      expect(
        AiEndpointProfile.normalizeBaseUrl('http://[::1]:11434/v1'),
        'http://[::1]:11434/v1',
      );
    });

    test('API Key 尾号脱敏绝不泄露明文主体', () {
      expect(AiEndpointProfile.maskApiKeyHint('sk-1234567890abcd'), 'sk-••••abcd');
      expect(AiEndpointProfile.maskApiKeyHint('AIzaSyA123456789xyz1'), 'AIza••••xyz1');
      expect(AiEndpointProfile.maskApiKeyHint('short'), '••••hort');
      expect(AiEndpointProfile.maskApiKeyHint('abc'), '••••');
    });
  });

  group('OpenAiSseDecoder 与 AiToolCallAccumulator', () {
    test('跨分片增量解码文本、reasoning_content 与流式 tool_calls', () {
      final decoder = OpenAiSseDecoder();
      final acc = AiToolCallAccumulator();
      final contents = <String>[];
      final reasonings = <String>[];
      var finishReason = '';

      final rawStream = <String>[
        ': keep-alive\r\n\r\n',
        'data: {"choices":[{"delta":{"reasoning_content":"先查"}}]}\r\n\r\n',
        'data: {"choices":[{"delta":{"reasoning_content":"课表","content":"你好"}}]}\n\n',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"get_sched',
        'ule","arguments":"{\\"week\\":1"}}]}}]}\n\n',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"}"}}]},"finish_reason":"tool_calls"}]}\n\n',
        'data: [DONE]\n\n',
      ];

      void consume(List<AiStreamChunk> chunks) {
        for (final c in chunks) {
          switch (c) {
            case AiContentDelta(:final text):
              contents.add(text);
            case AiReasoningDelta(:final text):
              reasonings.add(text);
            case AiToolCallDelta():
              acc.addDelta(c);
            case AiFinishChunk(finishReason: final reason):
              finishReason = reason;
            case AiUsageDelta():
              break;
          }
        }
      }

      for (final part in rawStream) {
        consume(decoder.addChunk(part));
      }
      consume(decoder.close());

      expect(decoder.isDone, isTrue);
      expect(reasonings.join(), '先查课表');
      expect(contents.join(), '你好');
      final calls = acc.finalize();
      expect(calls, hasLength(1));
      expect(calls.first.id, 'call_1');
      expect(calls.first.name, 'get_schedule');
      expect(calls.first.argumentsJson, '{"week":1}');
      expect(finishReason, anyOf('', 'tool_calls'));
    });

    test('非流式 JSON 兜底与错误语义识别', () {
      final chunks = OpenAiSseDecoder.parseNonStreamingJson(
        jsonEncode(<String, Object?>{
          'choices': <Object>[
            <String, Object?>{
              'message': <String, Object?>{
                'content': '完整回复文本',
              },
              'finish_reason': 'stop',
            },
          ],
        }),
      );
      expect(chunks.whereType<AiContentDelta>().single.text, '完整回复文本');

      final errTool = OpenAiSseDecoder.parseHttpError(
        400,
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{
            'message': 'This model does not support tools parameter',
          },
        }),
      );
      expect(errTool.isToolUnsupported, isTrue);

      final errAuth = OpenAiSseDecoder.parseHttpError(401, '{}');
      expect(errAuth.isAuthError, isTrue);
    });
  });

  group('AiAcademicAnalytics 确定性教务分析引擎', () {
    test('GPA 精确模拟与目标绩点反推', () {
      final report = GradeReport(
        grades: const <GradeEntry>[
          GradeEntry(
            name: '数据结构',
            courseCode: 'CS201',
            score: '90',
            credits: '4.0',
            gradePoint: '4.0',
            term: '2025-2026-1',
          ),
          GradeEntry(
            name: '计算机组成',
            courseCode: 'CS202',
            score: '80',
            credits: '4.0',
            gradePoint: '3.0',
            term: '2025-2026-1',
          ),
        ],
      );

      final res = AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(name: '编译原理', credits: 2.0, gpa: 4.0),
        ],
        targetGpa: 3.8,
        plannedCredits: 10.0,
      );

      expect(res.currentGpa, closeTo(3.5, 1e-6));
      expect(res.simulatedGpa, closeTo(3.6, 1e-6));
      // (3.8 * 20 - 36) / 10 = 4.0 -> 恰好可达
      expect(res.requiredAverageGpa, closeTo(4.0, 1e-6));
      expect(res.targetReachable, isTrue);

      final unreachable = AiAcademicAnalytics.simulateGpa(
        report: report,
        targetGpa: 3.95,
        plannedCredits: 4.0,
      );
      expect(unreachable.targetReachable, isFalse);
    });

    test('GPA 模拟重修按 courseCode 最优有效成绩替换而非重复计入学分', () {
      final report = GradeReport(
        grades: const <GradeEntry>[
          GradeEntry(
            name: '数据结构',
            courseCode: 'CS201',
            score: '70',
            credits: '4.0',
            gradePoint: '2.0',
            term: '2025-2026-1',
          ),
        ],
      );

      // 重修刷高分：4 学分从 2.0 提升至 4.0，总学分仍为 4.0，GPA 变为 4.0（而非 8.0 学分 3.0）
      final improved = AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '数据结构',
            courseCode: 'CS201',
            credits: 4.0,
            gpa: 4.0,
            isRetake: true,
          ),
        ],
      );
      expect(improved.currentGpa, closeTo(2.0, 1e-6));
      expect(improved.simulatedTotalCredits, closeTo(4.0, 1e-6));
      expect(improved.simulatedGpa, closeTo(4.0, 1e-6));

      // 重修成绩更低：遵循成绩单最优有效成绩规则，仍保留原 2.0
      final worse = AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '数据结构',
            courseCode: 'CS201',
            credits: 4.0,
            gpa: 1.5,
            isRetake: true,
          ),
        ],
      );
      expect(worse.simulatedTotalCredits, closeTo(4.0, 1e-6));
      expect(worse.simulatedGpa, closeTo(2.0, 1e-6));

      // 缺省 courseCode 但声明 isRetake=true 且课程名精确匹配时同样替换
      final byNameRetake = AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '数据结构',
            credits: 4.0,
            gpa: 3.5,
            isRetake: true,
          ),
        ],
      );
      expect(byNameRetake.simulatedTotalCredits, closeTo(4.0, 1e-6));
      expect(byNameRetake.simulatedGpa, closeTo(3.5, 1e-6));

      // HTML 成绩单无 courseCode：按课程名唯一匹配原记录后替换，而非叠加为 8 学分
      final uncodedReport = GradeReport(
        grades: const <GradeEntry>[
          GradeEntry(
            name: '数据结构',
            score: '70',
            credits: '4.0',
            gradePoint: '2.0',
            term: '2025-2026-1',
          ),
        ],
      );
      final uncodedRetake = AiAcademicAnalytics.simulateGpa(
        report: uncodedReport,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '数据结构',
            credits: 4.0,
            gpa: 4.0,
            isRetake: true,
          ),
        ],
      );
      expect(uncodedRetake.simulatedTotalCredits, closeTo(4.0, 1e-6));
      expect(uncodedRetake.simulatedGpa, closeTo(4.0, 1e-6));

      // 无法匹配原记录的显式重修不计入，并在摘要中提示
      final unmatchedRetake = AiAcademicAnalytics.simulateGpa(
        report: uncodedReport,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(
            name: '算法设计',
            credits: 3.0,
            gpa: 4.0,
            isRetake: true,
          ),
        ],
      );
      expect(unmatchedRetake.simulatedTotalCredits, closeTo(4.0, 1e-6));
      expect(unmatchedRetake.summary, contains('算法设计'));

      // 新修课程保持叠加路径
      final additive = AiAcademicAnalytics.simulateGpa(
        report: report,
        hypotheticalCourses: const <GpaSimulationCourse>[
          GpaSimulationCourse(name: '操作系统', credits: 4.0, gpa: 4.0),
        ],
      );
      expect(additive.simulatedTotalCredits, closeTo(8.0, 1e-6));
      expect(additive.simulatedGpa, closeTo(3.0, 1e-6));
    });

    test('教学班时间解析、冲突精准检出与避早八无冲突排课推荐', () {
      final existing = <IcsEntry>[
        IcsEntry(
          name: '编译原理',
          teacher: '周维',
          location: '信息楼305',
          day: 2,
          startPeriod: 3,
          endPeriod: 4,
          weeks: List<int>.generate(16, (i) => i + 1),
          weeksText: '1-16周',
        ),
      ];

      final offers = const <CourseOffer>[
        CourseOffer(
          id: 'CONF1',
          name: '冲突课',
          time: '星期二第3-4节{1-16周}',
          capacity: 50,
          selected: 10,
        ),
        CourseOffer(
          id: 'EARLY1',
          name: '早八课',
          time: '星期三第1-2节{1-16周}',
          capacity: 50,
          selected: 10,
        ),
        CourseOffer(
          id: 'GOOD1',
          name: '深度学习与大模型系统',
          time: '星期四第5-6节{1-16周}',
          capacity: 80,
          selected: 70,
        ),
      ];

      final rec = AiAcademicAnalytics.recommendConflictFreeCourses(
        offers: offers,
        sectionsByCourse: const <String, List<CourseSection>>{},
        existingSchedule: existing,
        planCoursesByCategory: const <String, List<PlanCourseEntry>>{
          'elective': <PlanCourseEntry>[
            PlanCourseEntry(
              courseCode: 'GOOD1',
              courseName: '深度学习与大模型系统',
              status: PlanCourseStatus.unstudied,
            ),
          ],
        },
        avoidEarlyMorning: true,
        onlyAvailable: true,
      );

      expect(rec, hasLength(1));
      expect(rec.single.courseId, 'GOOD1');
      expect(rec.single.hasConflict, isFalse);
      expect(rec.single.inUnstudiedPlan, isTrue);
    });
  });

  group('AiAgentRunner 多轮工具编排与自动降级', () {
    const profile = AiEndpointProfile(
      id: 'p1',
      name: 'DeepSeek',
      presetId: 'deepseek',
      baseUrl: 'https://api.deepseek.com/v1',
      model: 'deepseek-chat',
      keyHint: 'sk-••••test',
    );
    const sysCtx = AiSystemContext(
      todayText: '2026-11-22（周日）',
      clockText: '10:00',
      schoolName: '演示高校',
      isDemoMode: true,
      activeTermId: '2025-2026-2',
      currentWeek: 12,
    );

    test('两轮工具调用闭环并产出提案卡片', () async {
      var round = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          round += 1;
          if (round == 1) {
            yield const AiToolCallDelta(
              index: 0,
              id: 'call_prop',
              name: 'propose_add_custom_course',
              argumentsFragment:
                  '{"name":"社团例会","day":3,"start_period":9,"end_period":10}',
            );
            yield const AiFinishChunk('tool_calls');
          } else {
            yield const AiContentDelta('已为你生成确认卡片，请点击卡片确认添加。');
            yield const AiFinishChunk('stop');
          }
        },
      );

      final executor = _StubToolExecutor((name, args) async {
        final prop = AiActionProposal(
          id: 'prop-1',
          kind: AiActionKind.addCustomCourse,
          title: '添加自定义课程：${args['name']}',
        );
        return AiToolExecutionResult(
          outputJson: '{"proposalCreated":true}',
          summary: '已生成确认卡片',
          proposal: prop,
        );
      });

      final runner = AiAgentRunner(
        transport: transport,
        toolExecutor: executor,
      );
      final result = await runner.runTurn(
        profile: profile,
        apiKey: 'sk-test',
        history: <AiMessage>[
          AiMessage(
            id: 'u1',
            role: AiRole.user,
            content: '帮我加周三晚 9-10 节社团例会',
            createdAtEpochMs: 1,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      expect(round, 2);
      expect(executor.calls.single.$1, 'propose_add_custom_course');
      expect(result.proposals, hasLength(1));
      expect(result.proposals.single.status, AiActionProposalStatus.pending);
      expect(result.content, contains('确认卡片'));
    });

    test('模型不支持 tools 时自动降级注入快照并重试成功', () async {
      var attempt = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          attempt += 1;
          if (attempt == 1) {
            expect(req.tools, isNotEmpty);
            throw const AiTransportException(
              'model does not support tools',
              statusCode: 400,
              isToolUnsupported: true,
            );
          }
          expect(req.tools, isEmpty);
          expect(
            req.messages.first['content'].toString(),
            contains('FALLBACK_SNAPSHOT_MARKER'),
          );
          yield const AiContentDelta('降级快照回答成功');
        },
      );

      final runner = AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async => const AiToolExecutionResult(
            outputJson: '{}',
            summary: '',
          ),
          fallbackSnapshot: 'FALLBACK_SNAPSHOT_MARKER',
        ),
      );

      final result = await runner.runTurn(
        profile: profile,
        apiKey: 'sk-test',
        history: <AiMessage>[
          AiMessage(
            id: 'u1',
            role: AiRole.user,
            content: '今天有什么课？',
            createdAtEpochMs: 1,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      expect(attempt, 2);
      expect(result.content, '降级快照回答成功');
      expect(result.noticeMessage, contains('自动降级'));
    });

    test('DeepSeek Thinking Mode 在工具续轮与后续多轮对话中按服务商契约保留 reasoning_content', () async {
      const deepseekReasoner = AiEndpointProfile(
        id: 'ds-r',
        name: 'DeepSeek Reasoner',
        presetId: 'deepseek',
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-reasoner',
        keyHint: 'sk-••••ds',
      );
      var round = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          round += 1;
          if (round == 1) {
            yield const AiReasoningDelta('先调用课表工具查看今天课程');
            yield const AiToolCallDelta(
              index: 0,
              id: 'call_sched',
              name: 'get_schedule',
              argumentsFragment: '{"week":1}',
            );
            yield const AiFinishChunk('tool_calls');
          } else {
            yield const AiReasoningDelta('整理最终回复');
            yield const AiContentDelta('今天上午第 1-2 节有数据结构。');
            yield const AiFinishChunk('stop');
          }
        },
      );
      final runner = AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async => const AiToolExecutionResult(
            outputJson: '{"courses":["数据结构"]}',
            summary: '1 门课',
          ),
        ),
      );

      final result = await runner.runTurn(
        profile: deepseekReasoner,
        apiKey: 'sk-test',
        history: <AiMessage>[
          AiMessage(
            id: 'u0',
            role: AiRole.user,
            content: '上轮问题',
            createdAtEpochMs: 1,
          ),
          AiMessage(
            id: 'a0',
            role: AiRole.assistant,
            content: '上轮回答',
            reasoningContent: '上轮原始思考过程',
            createdAtEpochMs: 2,
          ),
          AiMessage(
            id: 'u1',
            role: AiRole.user,
            content: '今天有什么课？',
            createdAtEpochMs: 3,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      expect(result.content, '今天上午第 1-2 节有数据结构。');
      expect(transport.recordedRequests, hasLength(2));

      // 第一轮请求：历史助手消息必须保留 reasoning_content
      final firstReqHistAsst = transport.recordedRequests[0].messages.firstWhere(
        (m) => m['role'] == 'assistant',
      );
      expect(firstReqHistAsst['reasoning_content'], '上轮原始思考过程');

      // 第二轮工具续轮请求：本轮带 tool_calls 的助手消息必须携带本轮原始 reasoning_content
      final secondReqMessages = transport.recordedRequests[1].messages;
      final toolCallAsst = secondReqMessages.lastWhere(
        (m) => m['role'] == 'assistant' && m.containsKey('tool_calls'),
      );
      expect(toolCallAsst['reasoning_content'], '先调用课表工具查看今天课程');

      // 非 DeepSeek 服务商（如 OpenAI）不得附带非标准 reasoning_content
      const openaiProfile = AiEndpointProfile(
        id: 'oa-1',
        name: 'OpenAI',
        presetId: 'openai',
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-4.1-mini',
        keyHint: 'sk-••••oa',
      );
      final openaiTransport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiContentDelta('ok');
          yield const AiFinishChunk('stop');
        },
      );
      await AiAgentRunner(
        transport: openaiTransport,
        toolExecutor: _StubToolExecutor(
          (_, _) async => const AiToolExecutionResult(outputJson: '{}', summary: ''),
        ),
      ).runTurn(
        profile: openaiProfile,
        apiKey: 'sk-oa',
        history: <AiMessage>[
          AiMessage(
            id: 'u0',
            role: AiRole.user,
            content: '上轮问题',
            createdAtEpochMs: 0,
          ),
          AiMessage(
            id: 'a0',
            role: AiRole.assistant,
            content: '上轮回答',
            reasoningContent: '旧思考',
            createdAtEpochMs: 1,
          ),
          AiMessage(
            id: 'u1',
            role: AiRole.user,
            content: '你好',
            createdAtEpochMs: 2,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );
      final oaAsst = openaiTransport.recordedRequests.single.messages.firstWhere(
        (m) => m['role'] == 'assistant',
      );
      expect(oaAsst.containsKey('reasoning_content'), isFalse);
    });
  });

  group('AiHttpTransportIo 增量流式解码与重定向安全拦截', () {
    test('未关闭连接下即时输出跨分片多字节 UTF-8 事件，并在 [DONE] 后立即结束而不等待 EOF', () async {
      final streamCtrl = StreamController<List<int>>();
      final client = _ScriptedHttpClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.StreamedResponse(
          streamCtrl.stream,
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      });

      final transport = AiHttpTransportIo(clientFactory: () => client);
      final emitted = <AiStreamChunk>[];
      final firstEventArrived = Completer<void>();
      final streamDone = Completer<void>();

      final sub = transport
          .streamChatCompletion(
            request: AiChatRequest(
              baseUrl: 'https://api.deepseek.com/v1',
              apiKey: 'sk-test',
              model: 'deepseek-chat',
              messages: const <Map<String, Object?>>[
                <String, Object?>{'role': 'user', 'content': 'hi'},
              ],
            ),
            cancelToken: AiCancelToken(),
          )
          .listen(
            (chunk) {
              emitted.add(chunk);
              if (chunk is AiContentDelta && !firstEventArrived.isCompleted) {
                firstEventArrived.complete();
              }
            },
            onDone: () {
              if (!streamDone.isCompleted) streamDone.complete();
            },
          );

      // 构造含 3 字节中文字符「你」(E4 BD A0) 且在多字节中间切开的 SSE 事件
      final event1Bytes = utf8.encode(
        'data: {"choices":[{"delta":{"content":"你好"}}]}\n\n',
      );
      final splitAt = event1Bytes.indexOf(0xE4) + 2; // 切断「你」的 UTF-8 序列
      streamCtrl.add(event1Bytes.sublist(0, splitAt));
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(emitted, isEmpty);

      streamCtrl.add(event1Bytes.sublist(splitAt));
      await firstEventArrived.future.timeout(const Duration(seconds: 2));
      expect(emitted.whereType<AiContentDelta>().map((c) => c.text).join(), '你好');

      // 推送第二条事件及 [DONE]，但刻意不关闭 streamCtrl（模拟保持长连接）
      streamCtrl.add(
        utf8.encode(
          'data: {"choices":[{"delta":{"content":"世界"}}]}\n\ndata: [DONE]\n\n',
        ),
      );
      await streamDone.future.timeout(const Duration(seconds: 2));
      expect(
        emitted.whereType<AiContentDelta>().map((c) => c.text).join(),
        '你好世界',
      );
      await sub.cancel();
      await streamCtrl.close();
    });

    test('原生流式对话与 /models 探测严禁自动重定向或越界跳转至未配置主机（CWE-441）', () async {
      // 1. chat/completions 返回 307 重定向至第三方主机 -> 必须拦截且仅发出 1 次请求
      final chatClient = _ScriptedHttpClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.StreamedResponse(
          const Stream<List<int>>.empty(),
          307,
          headers: const <String, String>{
            'location': 'https://evil.example/v1/chat/completions',
          },
        );
      });
      final chatTransport = AiHttpTransportIo(clientFactory: () => chatClient);
      await expectLater(
        chatTransport
            .streamChatCompletion(
              request: AiChatRequest(
                baseUrl: 'https://api.deepseek.com/v1',
                apiKey: 'sk-secret',
                model: 'deepseek-chat',
                messages: const <Map<String, Object?>>[
                  <String, Object?>{'role': 'user', 'content': 'grades'},
                ],
              ),
              cancelToken: AiCancelToken(),
            )
            .toList(),
        throwsA(
          isA<AiTransportException>().having(
            (e) => e.message,
            'message',
            contains('安全拦截'),
          ),
        ),
      );
      expect(chatClient.recordedRequests, hasLength(1));

      // 2. GET /models 返回 302 重定向至第三方主机 -> HostPolicy 拦截，绝不跟随也不降级 POST
      final modelsClient = _ScriptedHttpClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.StreamedResponse(
          const Stream<List<int>>.empty(),
          302,
          headers: const <String, String>{
            'location': 'https://evil.example/v1/models',
          },
        );
      });
      final modelsTransport =
          AiHttpTransportIo(clientFactory: () => modelsClient);
      final res = await modelsTransport.testConnectionAndFetchModels(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-secret',
        preferredModel: 'deepseek-chat',
      );
      expect(res.ok, isFalse);
      expect(res.message, contains('HostPolicy'));
      expect(modelsClient.recordedRequests, hasLength(1));
      expect(modelsClient.recordedRequests.single.url.host, 'api.deepseek.com');
    });
  });

  group('思考等级、内联 <think> 解析、Token 统计与多模态图片载荷', () {
    const profile = AiEndpointProfile(
      id: 'p-new',
      name: 'NewAPI',
      presetId: 'custom',
      baseUrl: 'https://newapi.example.com/v1',
      model: 'gemini-2.5-flash',
      keyHint: 'sk-••••1234',
    );
    const sysCtx = AiSystemContext(
      todayText: '2026-11-24（周二）',
      clockText: '09:45',
      schoolName: '青岛科技大学',
      isDemoMode: true,
      activeTermId: '2026-2027-1',
      currentWeek: 13,
    );

    test('跨分片内联 <think> 标签自动拆分为 AiReasoningDelta 与 AiContentDelta', () {
      final decoder = OpenAiSseDecoder();
      final reasonings = <String>[];
      final contents = <String>[];
      AiUsageDelta? capturedUsage;

      final chunks = <String>[
        'data: {"choices":[{"delta":{"content":"<thi"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"nk>\\n先核对周三第3-4节课表"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"再给出结论</th"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"ink>\\n周三上午第3-4节空闲。"},"finish_reason":"stop"}],'
            '"usage":{"prompt_tokens":120,"completion_tokens":45,"total_tokens":165,'
            '"completion_tokens_details":{"reasoning_tokens":18}}}\n\n',
        'data: [DONE]\n\n',
      ];

      for (final raw in chunks) {
        for (final event in decoder.addChunk(raw)) {
          switch (event) {
            case AiReasoningDelta(:final text):
              reasonings.add(text);
            case AiContentDelta(:final text):
              contents.add(text);
            case AiUsageDelta():
              capturedUsage = event;
            case AiToolCallDelta():
            case AiFinishChunk():
              break;
          }
        }
      }
      for (final event in decoder.close()) {
        if (event is AiReasoningDelta) reasonings.add(event.text);
        if (event is AiContentDelta) contents.add(event.text);
      }

      expect(reasonings.join(), '先核对周三第3-4节课表再给出结论');
      expect(contents.join(), '周三上午第3-4节空闲。');
      expect(capturedUsage, isNotNull);
      expect(capturedUsage!.promptTokens, 120);
      expect(capturedUsage.completionTokens, 45);
      expect(capturedUsage.reasoningTokens, 18);
      expect(capturedUsage.totalTokens, 165);
    });

    test('思考等级序列化 reasoning_effort，遇到不支持的模型自动降级重试并累计多轮 Token', () async {
      var callCount = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          callCount += 1;
          final body = req.toBodyJson();
          if (callCount == 1) {
            expect(body['reasoning_effort'], 'high');
            expect(
              body['stream_options'],
              equals(const <String, Object>{'include_usage': true}),
            );
            throw const AiTransportException(
              'Unrecognized request argument supplied: reasoning_effort',
              statusCode: 400,
              isReasoningUnsupported: true,
            );
          }
          expect(body.containsKey('reasoning_effort'), isFalse);
          if (callCount == 2) {
            yield const AiToolCallDelta(
              index: 0,
              id: 'call_1',
              name: 'get_schedule',
              argumentsFragment: '{}',
            );
            yield const AiUsageDelta(
              promptTokens: 100,
              completionTokens: 30,
              totalTokens: 130,
            );
            yield const AiFinishChunk('tool_calls');
          } else {
            yield const AiReasoningDelta('结合工具返回分析');
            yield const AiContentDelta('周四下午没课。');
            yield const AiUsageDelta(
              promptTokens: 180,
              completionTokens: 40,
              reasoningTokens: 15,
              totalTokens: 220,
            );
            yield const AiFinishChunk('stop');
          }
        },
      );

      final runner = AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async => const AiToolExecutionResult(
            outputJson: '{"courses":[]}',
            summary: '无课',
          ),
        ),
      );

      final res = await runner.runTurn(
        profile: profile,
        apiKey: 'sk-test',
        thinkingLevel: AiThinkingLevel.high,
        history: <AiMessage>[
          AiMessage(
            id: 'u1',
            role: AiRole.user,
            content: '周四下午有课吗？',
            createdAtEpochMs: 1,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      expect(callCount, 3);
      expect(res.reasoningContent, '结合工具返回分析');
      expect(res.content, '周四下午没课。');
      expect(res.noticeMessage, contains('思考等级'));
      expect(res.usage, isNotNull);
      expect(res.usage!.isEstimated, isFalse);
      expect(res.usage!.promptTokens, 280);
      expect(res.usage!.completionTokens, 70);
      expect(res.usage!.reasoningTokens, 15);
      expect(res.usage!.totalTokens, 350);
    });

    test('附带图片消息按 OpenAI Vision image_url 规范编码（含纯图片无文字消息）', () async {
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiContentDelta('这是一张周四实验课表截图。');
          yield const AiFinishChunk('stop');
        },
      );
      final runner = AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async =>
              const AiToolExecutionResult(outputJson: '{}', summary: ''),
        ),
      );

      await runner.runTurn(
        profile: profile,
        apiKey: 'sk-test',
        history: <AiMessage>[
          AiMessage(
            id: 'u-img',
            role: AiRole.user,
            content: '',
            attachments: const <AiImageAttachment>[
              AiImageAttachment(
                id: 'att1',
                name: 'timetable.png',
                mimeType: 'image/png',
                base64Data: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
              ),
            ],
            createdAtEpochMs: 1,
          ),
        ],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      final userWire = transport.recordedRequests.single.messages.last;
      expect(userWire['role'], 'user');
      final parts = userWire['content'] as List<Map<String, Object?>>;
      expect(parts, hasLength(3));
      expect(parts[0]['type'], 'text');
      expect((parts[0]['text'] as String).isNotEmpty, isTrue);
      expect(parts[1]['type'], 'image_url');
      final imageUrlMap = parts[1]['image_url'] as Map<String, Object?>;
      expect(
        imageUrlMap['url'].toString(),
        startsWith('data:image/png;base64,iVBORw0KGgo'),
      );
      // 实时附注作为独立文本分片排在图片之后，使下一轮去掉附注后正文与图片仍处于同一缓存前缀。
      expect(parts[2]['type'], 'text');
      expect(parts[2]['text'].toString(), contains('系统附注'));
      expect(parts[2]['text'].toString(), contains('09:45'));
    });
  });

  group('错误分类：采样参数兼容性与额度耗尽', () {
    test('按 error.param 精确识别 temperature / max_tokens 不兼容，且不误触发工具或思考降级', () {
      final temperature = OpenAiSseDecoder.parseHttpError(
        400,
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{
            'message':
                "Unsupported value: 'temperature' does not support 0.4 with this reasoning model. Only the default (1) value is supported.",
            'type': 'invalid_request_error',
            'param': 'temperature',
            'code': 'unsupported_value',
          },
        }),
      );
      expect(temperature.isTemperatureUnsupported, isTrue);
      expect(temperature.isMaxTokensParamUnsupported, isFalse);
      // 文案里出现了 reasoning，但 param 已明确点名 temperature，不得误判为思考参数不兼容。
      expect(temperature.isReasoningUnsupported, isFalse);
      expect(temperature.isToolUnsupported, isFalse);

      final maxTokens = OpenAiSseDecoder.parseHttpError(
        400,
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{
            'message':
                "Unsupported parameter: 'max_tokens' is not supported with this model. Use 'max_completion_tokens' instead.",
            'type': 'invalid_request_error',
            'param': 'max_tokens',
            'code': 'unsupported_parameter',
          },
        }),
      );
      expect(maxTokens.isMaxTokensParamUnsupported, isTrue);
      expect(maxTokens.isTemperatureUnsupported, isFalse);
      expect(maxTokens.isToolUnsupported, isFalse);
      expect(maxTokens.isReasoningUnsupported, isFalse);

      // 既有的工具不兼容识别不受影响。
      final tools = OpenAiSseDecoder.parseHttpError(
        400,
        '{"error":{"message":"This model does not support tools parameter"}}',
      );
      expect(tools.isToolUnsupported, isTrue);
      expect(tools.isTemperatureUnsupported, isFalse);
      expect(tools.isMaxTokensParamUnsupported, isFalse);

      // 「max_tokens 过大」属于取值范围问题，不应被当作参数名不兼容。
      final tooLarge = OpenAiSseDecoder.parseHttpError(
        400,
        '{"error":{"message":"max_tokens is too large: 100000. This model supports at most 16384 completion tokens."}}',
      );
      expect(tooLarge.isMaxTokensParamUnsupported, isFalse);
    });

    test('识别额度耗尽（insufficient_quota / HTTP 402），且不视为可重试的瞬时错误', () {
      final quota429 = OpenAiSseDecoder.parseHttpError(
        429,
        jsonEncode(<String, Object?>{
          'error': <String, Object?>{
            'message': 'You exceeded your current quota, please check your plan.',
            'type': 'insufficient_quota',
            'code': 'insufficient_quota',
          },
        }),
      );
      expect(quota429.isQuotaExhausted, isTrue);
      expect(quota429.message, contains('额度已用尽'));

      final balance402 = OpenAiSseDecoder.parseHttpError(
        402,
        '{"error":{"message":"Insufficient Balance"}}',
      );
      expect(balance402.isQuotaExhausted, isTrue);
      expect(balance402.message, contains('HTTP 402'));

      final rateLimited = OpenAiSseDecoder.parseHttpError(
        429,
        '{"error":{"message":"Rate limit reached for requests"}}',
      );
      expect(rateLimited.isQuotaExhausted, isFalse);

      expect(
        const AiTransportException('x', statusCode: 429).isTransientServerError,
        isTrue,
      );
      expect(
        const AiTransportException('x', statusCode: 503).isTransientServerError,
        isTrue,
      );
      expect(
        const AiTransportException(
          'x',
          statusCode: 429,
          isQuotaExhausted: true,
        ).isTransientServerError,
        isFalse,
      );
      expect(
        const AiTransportException('x', statusCode: 400).isTransientServerError,
        isFalse,
      );
      expect(
        const AiTransportException('x', isNetworkError: true)
            .isTransientServerError,
        isFalse,
      );
    });

    test('请求体按兼容性开关省略 temperature 并将 max_tokens 改名为 max_completion_tokens', () {
      Map<String, Object?> body({
        bool sendTemperature = true,
        bool useMaxCompletionTokens = false,
      }) =>
          AiChatRequest(
            baseUrl: 'https://api.openai.com/v1',
            apiKey: 'sk',
            model: 'm',
            messages: const <Map<String, Object?>>[
              <String, Object?>{'role': 'user', 'content': 'hi'},
            ],
            maxTokens: 2048,
            sendTemperature: sendTemperature,
            useMaxCompletionTokens: useMaxCompletionTokens,
          ).toBodyJson();

      final standard = body();
      expect(standard['temperature'], 0.4);
      expect(standard['max_tokens'], 2048);
      expect(standard.containsKey('max_completion_tokens'), isFalse);

      final adapted = body(sendTemperature: false, useMaxCompletionTokens: true);
      expect(adapted.containsKey('temperature'), isFalse);
      expect(adapted.containsKey('max_tokens'), isFalse);
      expect(adapted['max_completion_tokens'], 2048);
    });
  });

  group('AiAgentRunner 参数降级记忆、瞬时错误自动重试与截断提示', () {
    const profile = AiEndpointProfile(
      id: 'p-oa',
      name: 'OpenAI',
      presetId: 'openai',
      baseUrl: 'https://api.openai.com/v1',
      model: 'reasoning-model',
      keyHint: 'sk-••••test',
      maxTokens: 2048,
    );
    const sysCtx = AiSystemContext(
      todayText: '2026-11-22（周日）',
      clockText: '10:00',
      schoolName: '演示高校',
      isDemoMode: true,
      activeTermId: '2025-2026-2',
      currentWeek: 12,
    );
    final history = <AiMessage>[_userMsg('u1', '今天有什么课？')];
    _StubToolExecutor noTools({String snapshot = '{"ok":true}'}) =>
        _StubToolExecutor(
          (_, _) async =>
              const AiToolExecutionResult(outputJson: '{}', summary: ''),
          fallbackSnapshot: snapshot,
        );

    test('temperature 与 max_tokens 不兼容时各自动降级一次并回调已探明的兼容性', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          final body = req.toBodyJson();
          if (call == 1) {
            expect(body['temperature'], 0.4);
            expect(body['max_tokens'], 2048);
            throw const AiTransportException(
              'temperature unsupported',
              statusCode: 400,
              isTemperatureUnsupported: true,
            );
          }
          if (call == 2) {
            expect(body.containsKey('temperature'), isFalse);
            expect(body['max_tokens'], 2048);
            throw const AiTransportException(
              'use max_completion_tokens',
              statusCode: 400,
              isMaxTokensParamUnsupported: true,
            );
          }
          expect(body.containsKey('temperature'), isFalse);
          expect(body.containsKey('max_tokens'), isFalse);
          expect(body['max_completion_tokens'], 2048);
          yield const AiContentDelta('今天有两节课。');
          yield const AiFinishChunk('stop');
        },
      );
      final learned = <AiRequestQuirks>[];
      final result = await AiAgentRunner(
        transport: transport,
        toolExecutor: noTools(),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
        callbacks: AiAgentCallbacks(onQuirksLearned: learned.add),
      );

      expect(call, 3);
      expect(result.content, '今天有两节课。');
      expect(result.noticeMessage, isEmpty);
      expect(learned, hasLength(2));
      expect(learned.last.sendTemperature, isFalse);
      expect(learned.last.useMaxCompletionTokens, isTrue);
      expect(learned.last.allowTools, isTrue);
    });

    test('带入已探明的兼容性后首个请求即采用降级形态，不再先失败一次', () async {
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiContentDelta('ok');
          yield const AiFinishChunk('stop');
        },
      );
      final result = await AiAgentRunner(
        transport: transport,
        toolExecutor: noTools(snapshot: 'SNAPSHOT_FROM_CACHE'),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
        thinkingLevel: AiThinkingLevel.high,
        initialQuirks: const AiRequestQuirks(
          allowTools: false,
          sendReasoningEffort: false,
          includeStreamUsage: false,
          sendTemperature: false,
          useMaxCompletionTokens: true,
        ),
      );

      final request = transport.recordedRequests.single;
      final body = request.toBodyJson();
      expect(request.tools, isEmpty);
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('reasoning_effort'), isFalse);
      expect(body.containsKey('stream_options'), isFalse);
      expect(body['max_completion_tokens'], 2048);
      expect(
        request.messages.first['content'].toString(),
        contains('SNAPSHOT_FROM_CACHE'),
      );
      // 降级状态每轮都如实提示，避免用户误以为工具与思考等级仍在生效。
      expect(result.noticeMessage, contains('自动降级'));
      expect(result.noticeMessage, contains('思考等级'));
    });

    test('带图请求的工具降级只在本轮生效，其他已探明的参数仍可缓存', () async {
      var learned = AiRequestQuirks.standard;
      final transport = MockAiTransport(onStream: (req, _) async* {
        if (req.messages.last['content'] is List && req.tools.isNotEmpty) {
          throw const AiTransportException('tools with images unsupported',
              isToolUnsupported: true, isVisionUnsupported: true);
        }
        if (req.sendTemperature) {
          throw const AiTransportException('temperature unsupported',
              isTemperatureUnsupported: true);
        }
        yield const AiContentDelta('ok');
      });
      final runner = AiAgentRunner(transport: transport, toolExecutor: noTools());
      Future<AiAgentTurnResult> send(List<AiMessage> messages) => runner.runTurn(
            profile: profile,
            apiKey: '',
            history: messages,
            systemContext: sysCtx,
            cancelToken: AiCancelToken(),
            initialQuirks: learned,
            callbacks: AiAgentCallbacks(onQuirksLearned: (q) => learned = q),
          );

      final imageTurn = await send([
        _userMsg('u1', '看图', attachments: const [
          AiImageAttachment(id: 'a', name: 'a.png', mimeType: 'image/png', base64Data: 'YQ=='),
        ]),
      ]);
      expect(imageTurn.noticeMessage, contains('本轮'));
      expect(learned.sendTemperature, isFalse);
      expect(learned.allowTools, isTrue);
      await send(history);
      expect(transport.recordedRequests, hasLength(4));
      expect(transport.recordedRequests.last.tools, isNotEmpty);
    });

    test('HTTP 429 自动退避重试后成功，重试提示为临时提示且成功后清除', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          if (call == 1) {
            throw const AiTransportException('rate limited', statusCode: 429);
          }
          yield const AiContentDelta('重试后成功');
          yield const AiFinishChunk('stop');
        },
      );
      final waits = <Duration>[];
      final notices = <String>[];
      final result = await AiAgentRunner(
        transport: transport,
        toolExecutor: noTools(),
        retryDelay: (delay) async => waits.add(delay),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
        callbacks: AiAgentCallbacks(onNotice: notices.add),
      );

      expect(call, 2);
      expect(waits, <Duration>[const Duration(milliseconds: 800)]);
      expect(result.content, '重试后成功');
      expect(notices.first, contains('正在自动重试（1/2）'));
      expect(notices.last, isEmpty);
      expect(result.noticeMessage, isEmpty);
    });

    test('持续 503 时最多重试 2 次后把错误交还给用户', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          throw const AiTransportException('overloaded', statusCode: 503);
        },
      );
      final waits = <Duration>[];
      await expectLater(
        AiAgentRunner(
          transport: transport,
          toolExecutor: noTools(),
          retryDelay: (delay) async => waits.add(delay),
        ).runTurn(
          profile: profile,
          apiKey: 'sk',
          history: history,
          systemContext: sysCtx,
          cancelToken: AiCancelToken(),
        ),
        throwsA(
          isA<AiTransportException>()
              .having((e) => e.statusCode, 'statusCode', 503),
        ),
      );
      expect(call, 3);
      expect(waits, const <Duration>[
        Duration(milliseconds: 800),
        Duration(milliseconds: 2400),
      ]);
    });

    test('遵守 Retry-After：较短时按其等待，过长、额度耗尽或纯网络错误均不自动重试', () async {
      Future<({int calls, List<Duration> waits})> run(
        AiTransportException error,
      ) async {
        var calls = 0;
        final waits = <Duration>[];
        final transport = MockAiTransport(
          onStream: (req, token) async* {
            calls += 1;
            if (calls == 1) throw error;
            yield const AiContentDelta('ok');
          },
        );
        try {
          await AiAgentRunner(
            transport: transport,
            toolExecutor: noTools(),
            retryDelay: (delay) async => waits.add(delay),
          ).runTurn(
            profile: profile,
            apiKey: 'sk',
            history: history,
            systemContext: sysCtx,
            cancelToken: AiCancelToken(),
          );
        } on AiTransportException {
          // 不重试的场景会直接抛出，由调用方断言请求次数。
        }
        return (calls: calls, waits: waits);
      }

      final honored = await run(
        const AiTransportException('slow down', statusCode: 429, retryAfterMs: 3000),
      );
      expect(honored.calls, 2);
      expect(honored.waits, const <Duration>[Duration(milliseconds: 3000)]);

      final tooLong = await run(
        const AiTransportException('slow down', statusCode: 429, retryAfterMs: 60000),
      );
      expect(tooLong.calls, 1);
      expect(tooLong.waits, isEmpty);

      final quota = await run(
        const AiTransportException(
          'no balance',
          statusCode: 429,
          isQuotaExhausted: true,
        ),
      );
      expect(quota.calls, 1);

      final offline = await run(
        const AiTransportException('offline', isNetworkError: true),
      );
      expect(offline.calls, 1);

      final timedOut = await run(
        const AiTransportException(
          'idle',
          isNetworkError: true,
          isTimeout: true,
        ),
      );
      expect(timedOut.calls, 1);
    });

    test('已产出部分内容后遇到 5xx 不再重试，避免重复输出', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          yield const AiContentDelta('已输出的前半段');
          throw const AiTransportException('upstream reset', statusCode: 502);
        },
      );
      await expectLater(
        AiAgentRunner(
          transport: transport,
          toolExecutor: noTools(),
          retryDelay: (_) async {},
        ).runTurn(
          profile: profile,
          apiKey: 'sk',
          history: history,
          systemContext: sysCtx,
          cancelToken: AiCancelToken(),
        ),
        throwsA(isA<AiTransportException>()),
      );
      expect(call, 1);
    });

    test('等待重试期间点击停止会立即结束且不再发起请求', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          throw const AiTransportException('rate limited', statusCode: 429);
        },
      );
      final token = AiCancelToken();
      final waitStarted = Completer<void>();
      final turn = AiAgentRunner(
        transport: transport,
        toolExecutor: noTools(),
        retryDelay: (_) {
          waitStarted.complete();
          return Completer<void>().future;
        },
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: token,
      );
      await waitStarted.future;
      token.cancel();
      final result = await turn.timeout(const Duration(seconds: 2));
      expect(result.wasCancelled, isTrue);
      expect(call, 1);
    });

    test('finish_reason=length 追加截断提示，并与思考等级降级提示同时保留', () async {
      var call = 0;
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          call += 1;
          if (call == 1) {
            throw const AiTransportException(
              'reasoning_effort unsupported',
              statusCode: 400,
              isReasoningUnsupported: true,
            );
          }
          yield const AiContentDelta('这是一段被截断的回');
          yield const AiFinishChunk('length');
        },
      );
      final result = await AiAgentRunner(
        transport: transport,
        toolExecutor: noTools(),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
        thinkingLevel: AiThinkingLevel.high,
      );
      expect(result.finishReason, 'length');
      final lines = result.noticeMessage.split('\n');
      expect(lines, hasLength(2));
      expect(lines.first, contains('思考等级'));
      expect(lines.last, contains('截断'));

      // 正文为空时不追加「可发送继续」的截断提示（由上层按空回复处理）。
      final emptyTransport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiReasoningDelta('思考用尽了全部输出额度');
          yield const AiFinishChunk('length');
        },
      );
      final empty = await AiAgentRunner(
        transport: emptyTransport,
        toolExecutor: noTools(),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );
      expect(empty.content, isEmpty);
      expect(empty.finishReason, 'length');
      expect(empty.noticeMessage, isEmpty);
    });
  });

  group('历史规范化、分段滑动窗口、图片策略与缓存友好的提示词结构', () {
    const profile = AiEndpointProfile(
      id: 'p-oa',
      name: 'OpenAI',
      presetId: 'openai',
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-4.1-mini',
      keyHint: 'sk-••••test',
    );
    const pngBase64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

    Future<List<Map<String, Object?>>> wireFor(
      List<AiMessage> history, {
      AiSystemContext systemContext = const AiSystemContext(
        todayText: '2026-11-22（周日）',
        schoolName: '演示高校',
        isDemoMode: true,
        activeTermId: '2025-2026-2',
        currentWeek: 12,
      ),
    }) async {
      final transport = MockAiTransport(
        onStream: (req, token) async* {
          yield const AiContentDelta('ok');
          yield const AiFinishChunk('stop');
        },
      );
      await AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async =>
              const AiToolExecutionResult(outputJson: '{}', summary: ''),
        ),
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: history,
        systemContext: systemContext,
        cancelToken: AiCancelToken(),
      );
      return transport.recordedRequests.single.messages;
    }

    test('合并连续 user、丢弃空回复与停止占位，且首条非系统消息必为 user', () async {
      final wire = await wireFor(<AiMessage>[
        _userMsg('u1', '第一问'),
        _assistantMsg('a1', '', errorMessage: '网络错误'),
        _userMsg('u2', '第二问'),
        _assistantMsg('a2', '已停止生成。'),
        _userMsg('u3', '第三问'),
      ]);
      expect(wire.map((m) => m['role']).toList(), <String>['system', 'user']);
      expect(wire.last['content'], '第一问\n\n第二问\n\n第三问');

      final leadingAssistant = await wireFor(<AiMessage>[
        _assistantMsg('a0', '孤立的助手消息'),
        _userMsg('u1', '你好'),
      ]);
      expect(
        leadingAssistant.map((m) => m['role']).toList(),
        <String>['system', 'user'],
      );
      expect(leadingAssistant.last['content'], '你好');
    });

    test('原图已被清理的纯图片消息改为文字占位，不再整条丢弃导致连续 assistant', () async {
      final wire = await wireFor(<AiMessage>[
        _userMsg(
          'u1',
          '',
          attachments: const <AiImageAttachment>[
            AiImageAttachment(
              id: 'att-old',
              name: 'timetable.png',
              mimeType: 'image/png',
              base64Data: '',
            ),
          ],
        ),
        _assistantMsg('a1', '图里是周四的实验课。'),
        _userMsg('u2', '那周五呢？'),
      ]);
      expect(
        wire.map((m) => m['role']).toList(),
        <String>['system', 'user', 'assistant', 'user'],
      );
      final first = wire[1]['content'];
      expect(first, isA<String>());
      expect(first.toString(), contains('timetable.png'));
      expect(first.toString(), contains('原图已省略'));
    });

    test('窗口起点按 8 条一档前移：24 条全取，25~32 条从第 8 条起，33 条从第 16 条起', () async {
      expect(AiAgentRunner.historyWindowStart(1), 0);
      expect(AiAgentRunner.historyWindowStart(24), 0);
      expect(AiAgentRunner.historyWindowStart(25), 8);
      expect(AiAgentRunner.historyWindowStart(32), 8);
      expect(AiAgentRunner.historyWindowStart(33), 16);
      expect(AiAgentRunner.historyWindowStart(40), 16);
      expect(AiAgentRunner.historyWindowStart(41), 24);

      List<AiMessage> alternating(int count) => <AiMessage>[
            for (var i = 0; i < count; i++)
              i.isEven ? _userMsg('m$i', 'm$i') : _assistantMsg('m$i', 'm$i'),
          ];

      final at25 = await wireFor(alternating(25));
      expect(at25, hasLength(1 + 17));
      expect(at25[1]['role'], 'user');
      expect(at25[1]['content'], 'm8');
      expect(at25.last['content'], 'm24');

      // 相邻两轮（27 条）窗口起点不变，前缀保持稳定以命中缓存。
      final at27 = await wireFor(alternating(27));
      expect(at27[1]['content'], 'm8');
      for (var i = 1; i < at25.length - 1; i++) {
        expect(at27[i]['content'], at25[i]['content']);
      }
    });

    test('仅最近 2 条带图用户消息上传原图，更早的图片替换为文字占位', () async {
      AiImageAttachment image(String name) => AiImageAttachment(
            id: name,
            name: name,
            mimeType: 'image/png',
            base64Data: pngBase64,
          );
      final wire = await wireFor(<AiMessage>[
        _userMsg('u1', '第一张', attachments: <AiImageAttachment>[image('a.png')]),
        _assistantMsg('a1', '收到'),
        _userMsg('u2', '第二张', attachments: <AiImageAttachment>[image('b.png')]),
        _assistantMsg('a2', '收到'),
        _userMsg('u3', '第三张', attachments: <AiImageAttachment>[image('c.png')]),
        _assistantMsg('a3', '收到'),
        _userMsg('u4', '对比一下后两张'),
      ]);
      final users = wire.where((m) => m['role'] == 'user').toList();
      expect(users, hasLength(4));

      expect(users[0]['content'], isA<String>());
      expect(users[0]['content'].toString(), contains('a.png'));
      expect(users[0]['content'].toString(), contains('原图已省略'));

      for (final index in <int>[1, 2]) {
        final parts = users[index]['content'] as List<Map<String, Object?>>;
        expect(parts.where((p) => p['type'] == 'image_url'), hasLength(1));
      }
      // 纯文字的追问不占用带图名额：此前两张图在后续追问中仍然可见。
      expect(users[3]['content'], '对比一下后两张');
    });

    test('合并连续失败或停止的带图消息后，仅最近两轮的原图进入请求', () async {
      AiImageAttachment image(String id) => AiImageAttachment(
            id: id, name: '$id.png', mimeType: 'image/png', base64Data: id,
          );
      final wire = await wireFor([
        _userMsg('u1', '', attachments: [image('old')]),
        _assistantMsg('a1', '', errorMessage: '网络错误'),
        _userMsg('u2', '第二轮', attachments: [image('b'), image('c')]),
        _assistantMsg('a2', '已停止生成。'),
        _userMsg('u3', '第三轮', attachments: [image('d')]),
      ]);
      expect(wire, hasLength(2));
      final parts = wire.last['content'] as List<Map<String, Object?>>;
      expect(parts.first['text'], contains('old.png'));
      expect(parts.first['text'], contains('原图已省略'));
      expect(parts.skip(1).map((p) => p['image_url']), [
        for (final id in ['b', 'c', 'd']) {'url': image(id).dataUrl},
      ]);
    });

    test('系统提示词在同一天内字节稳定：分钟级时间与当前页面只出现在最后一条用户消息的附注里', () async {
      AiSystemContext ctx(String clock, String page) => AiSystemContext(
            todayText: '2026-11-22（周日）',
            clockText: clock,
            schoolName: '演示高校',
            isDemoMode: true,
            activeTermId: '2025-2026-2',
            currentWeek: 12,
            currentPageLabel: page,
          );
      final morning = ctx('10:00', '课表周视图');
      final later = ctx('10:07', '学业与成绩页');

      final prompt = morning.buildSystemPrompt();
      expect(prompt, later.buildSystemPrompt());
      expect(prompt.contains('10:00'), isFalse);
      expect(prompt.contains('课表周视图'), isFalse);
      expect(prompt, contains('2026-11-22（周日）'));
      expect(
        prompt.indexOf('【行为准则】'),
        lessThan(prompt.indexOf('【会话上下文】')),
      );

      final wire = await wireFor(
        <AiMessage>[
          _userMsg('u1', '上一问'),
          _assistantMsg('a1', '上一答'),
          _userMsg('u2', '这一问'),
        ],
        systemContext: morning,
      );
      expect(wire.first['content'], prompt);
      // 历史中的用户消息保持原文，附注只跟随最后一条用户消息。
      expect(wire[1]['content'], '上一问');
      final last = wire.last['content'].toString();
      expect(last, startsWith('这一问'));
      expect(last, contains('系统附注'));
      expect(last, contains('10:00'));
      expect(last, contains('课表周视图'));
    });
  });

  group('只读工具并行执行与工具输出结构化限幅', () {
    const profile = AiEndpointProfile(
      id: 'p-ds',
      name: 'DeepSeek',
      presetId: 'deepseek',
      baseUrl: 'https://api.deepseek.com/v1',
      model: 'deepseek-chat',
      keyHint: 'sk-••••test',
    );
    const sysCtx = AiSystemContext(
      todayText: '2026-11-22（周日）',
      schoolName: '演示高校',
      isDemoMode: true,
      activeTermId: '2025-2026-2',
      currentWeek: 12,
    );

    MockAiTransport toolRound(List<(String id, String name)> calls) {
      var round = 0;
      return MockAiTransport(
        onStream: (req, token) async* {
          round += 1;
          if (round == 1) {
            for (var i = 0; i < calls.length; i++) {
              yield AiToolCallDelta(
                index: i,
                id: calls[i].$1,
                name: calls[i].$2,
                argumentsFragment: '{}',
              );
            }
            yield const AiFinishChunk('tool_calls');
          } else {
            yield const AiContentDelta('汇总完成');
            yield const AiFinishChunk('stop');
          }
        },
      );
    }

    test('同一轮的只读工具并发启动，role=tool 消息仍按 tool_calls 原始顺序回填', () async {
      final transport = toolRound(const <(String, String)>[
        ('c1', 'get_schedule'),
        ('c2', 'get_grades_and_stats'),
        ('c3', 'get_exams'),
      ]);
      final started = <String>[];
      final gates = <String, Completer<AiToolExecutionResult>>{};
      final executor = _StubToolExecutor((name, args) {
        started.add(name);
        return (gates[name] = Completer<AiToolExecutionResult>()).future;
      });
      final finishedOrder = <String>[];
      final turn = AiAgentRunner(
        transport: transport,
        toolExecutor: executor,
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: <AiMessage>[_userMsg('u1', '帮我看课表、成绩和考试')],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
        callbacks: AiAgentCallbacks(
          onToolFinish: (trace) => finishedOrder.add(trace.toolName),
        ),
      );

      await pumpEventQueue();
      // 三个只读工具在任何一个完成之前就已全部启动。
      expect(started, <String>[
        'get_schedule',
        'get_grades_and_stats',
        'get_exams',
      ]);

      // 以与调用顺序相反的次序完成。
      for (final name in started.reversed) {
        gates[name]!.complete(
          AiToolExecutionResult(
            outputJson: '{"tool":"$name"}',
            summary: name,
          ),
        );
        await pumpEventQueue();
      }
      final result = await turn;

      expect(finishedOrder, <String>[
        'get_exams',
        'get_grades_and_stats',
        'get_schedule',
      ]);
      // 轨迹按调用顺序排列，且各自对应正确的结果。
      expect(
        result.toolTraces.map((t) => '${t.callId}:${t.summary}').toList(),
        <String>[
          'c1:get_schedule',
          'c2:get_grades_and_stats',
          'c3:get_exams',
        ],
      );
      final toolMessages = transport.recordedRequests[1].messages
          .where((m) => m['role'] == 'tool')
          .toList();
      expect(
        toolMessages.map((m) => m['tool_call_id']).toList(),
        <String>['c1', 'c2', 'c3'],
      );
      expect(toolMessages[0]['content'], '{"tool":"get_schedule"}');
      expect(toolMessages[2]['content'], '{"tool":"get_exams"}');
    });

    test('提案类工具始终串行，且会把前后的只读工具隔开', () async {
      final transport = toolRound(const <(String, String)>[
        ('c1', 'get_schedule'),
        ('c2', 'propose_add_custom_course'),
        ('c3', 'get_exams'),
      ]);
      final started = <String>[];
      final gates = <Completer<AiToolExecutionResult>>[];
      final executor = _StubToolExecutor((name, args) {
        started.add(name);
        final gate = Completer<AiToolExecutionResult>();
        gates.add(gate);
        return gate.future;
      });
      final turn = AiAgentRunner(
        transport: transport,
        toolExecutor: executor,
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: <AiMessage>[_userMsg('u1', '加一门课')],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      for (var step = 0; step < 3; step++) {
        await pumpEventQueue();
        expect(started, hasLength(step + 1));
        gates[step].complete(
          const AiToolExecutionResult(outputJson: '{}', summary: ''),
        );
      }
      await turn;
      expect(started, <String>[
        'get_schedule',
        'propose_add_custom_course',
        'get_exams',
      ]);
    });

    test('选课目录类检索不参与并行，单批并发不超过 3 个', () async {
      expect(AiToolRegistry.isParallelSafe('get_schedule'), isTrue);
      expect(AiToolRegistry.isParallelSafe('search_selectable_courses'), isFalse);
      expect(
        AiToolRegistry.isParallelSafe('recommend_conflict_free_courses'),
        isFalse,
      );
      for (final tool in AiToolRegistry.allTools) {
        if (tool.isProposalTool) {
          expect(tool.parallelSafe, isFalse, reason: tool.name);
        }
      }

      final transport = toolRound(const <(String, String)>[
        ('c1', 'get_schedule'),
        ('c2', 'get_exams'),
        ('c3', 'get_grades_and_stats'),
        ('c4', 'get_academic_progress'),
        ('c5', 'get_enrolled_courses'),
      ]);
      final gates = <Completer<AiToolExecutionResult>>[];
      final executor = _StubToolExecutor((name, args) {
        final gate = Completer<AiToolExecutionResult>();
        gates.add(gate);
        return gate.future;
      });
      final turn = AiAgentRunner(
        transport: transport,
        toolExecutor: executor,
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: <AiMessage>[_userMsg('u1', '全面体检')],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );

      await pumpEventQueue();
      expect(gates, hasLength(3));
      for (final gate in gates.toList()) {
        gate.complete(const AiToolExecutionResult(outputJson: '{}', summary: ''));
      }
      await pumpEventQueue();
      expect(gates, hasLength(5));
      for (final gate in gates.skip(3)) {
        gate.complete(const AiToolExecutionResult(outputJson: '{}', summary: ''));
      }
      await turn;
    });

    test('AiToolOutputLimiter：未超限原样返回，超限时裁剪最大列表并保持合法 JSON', () {
      const small = '{"courses":[{"name":"高等数学"}],"conflicts":[]}';
      expect(AiToolOutputLimiter.limit(small, 14000), same(small));

      final big = jsonEncode(<String, Object?>{
        'termId': '2025-2026-1',
        'note': '',
        'unused': null,
        'conflicts': <Object?>[],
        'courses': <Object?>[
          for (var i = 0; i < 400; i++)
            <String, Object?>{
              'name': '课程$i',
              'teacher': '教师$i',
              'location': '',
              'periods': '${i % 6 + 1}-${i % 6 + 2}节',
            },
        ],
      });
      expect(big.length, greaterThan(4000));

      final limited = AiToolOutputLimiter.limit(big, 4000);
      expect(limited.length, lessThanOrEqualTo(4000));
      final decoded = jsonDecode(limited) as Map<String, dynamic>;
      final courses = decoded['courses'] as List<dynamic>;
      final meta = decoded['courses_truncated'] as Map<String, dynamic>;
      expect(meta['total'], 400);
      expect(meta['returned'], courses.length);
      expect(courses.length, inInclusiveRange(1, 399));
      // 保留开头的条目，且每条仍然完整。
      expect((courses.first as Map<String, dynamic>)['name'], '课程0');
      expect((courses.last as Map<String, dynamic>)['periods'], isNotNull);
      // 空列表带有「无冲突」语义必须保留；null 与空字符串字段被剔除以节省体积。
      expect(decoded['conflicts'], isEmpty);
      expect(decoded.containsKey('note'), isFalse);
      expect(decoded.containsKey('unused'), isFalse);
      expect(decoded['_notice'], contains('截断'));
      expect(decoded['termId'], '2025-2026-1');

      final plain = List<String>.filled(900, '非 JSON 文本').join();
      final hard = AiToolOutputLimiter.limit(plain, 1000);
      expect(hard.length, lessThanOrEqualTo(1000));
      expect(hard, contains('工具输出已截断'));
    });

    test('单条超长字段、非对象和小预算都返回可解析且未超限的截断结果', () {
      final longText = '课程📚"\\\n' * 4000;
      for (final raw in [
        jsonEncode({'courses': [{'summary': longText}]}),
        jsonEncode([longText]),
        longText,
      ]) {
        for (final budget in [2, 80, 160, 1000, 14000]) {
          final output = AiToolOutputLimiter.limit(raw, budget);
          expect(output.length, lessThanOrEqualTo(budget));
          final data = jsonDecode(output) as Map<String, dynamic>;
          if (budget >= 160) {
            expect(data['originalLength'], raw.length);
            expect(data['_notice'], contains('截断'));
            final preview = data['preview'] as String;
            expect(preview, isNotEmpty);
            expect(raw.startsWith(preview), isTrue);
            expect(preview.codeUnitAt(preview.length - 1), isNot(inInclusiveRange(0xd800, 0xdbff)));
          }
        }
      }
    });

    test('编排器回填给模型的超长工具输出仍是合法 JSON 并带截断元数据', () async {
      final transport = toolRound(const <(String, String)>[
        ('c1', 'get_grades_and_stats'),
      ]);
      final hugeOutput = jsonEncode(<String, Object?>{
        'grades': <Object?>[
          for (var i = 0; i < 600; i++)
            <String, Object?>{'name': '课程$i', 'score': '${60 + i % 40}'},
        ],
      });
      await AiAgentRunner(
        transport: transport,
        toolExecutor: _StubToolExecutor(
          (_, _) async =>
              AiToolExecutionResult(outputJson: hugeOutput, summary: '600 条'),
        ),
        maxToolOutputChars: 3000,
      ).runTurn(
        profile: profile,
        apiKey: 'sk',
        history: <AiMessage>[_userMsg('u1', '我的全部成绩')],
        systemContext: sysCtx,
        cancelToken: AiCancelToken(),
      );
      final toolContent = transport.recordedRequests[1].messages
          .firstWhere((m) => m['role'] == 'tool')['content']
          .toString();
      expect(toolContent.length, lessThanOrEqualTo(3000));
      final decoded = jsonDecode(toolContent) as Map<String, dynamic>;
      expect(
        (decoded['grades_truncated'] as Map<String, dynamic>)['total'],
        600,
      );
    });
  });

  group('AiHttpTransportIo 断流看门狗与 Retry-After', () {
    AiChatRequest request() => AiChatRequest(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          messages: const <Map<String, Object?>>[
            <String, Object?>{'role': 'user', 'content': 'hi'},
          ],
        );

    test('流建立后超过空闲时限无数据即中断，并保留此前已收到的内容', () async {
      final streamCtrl = StreamController<List<int>>();
      addTearDown(streamCtrl.close);
      final client = _ScriptedHttpClient(
        (_) async => http.StreamedResponse(
          streamCtrl.stream,
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        ),
      );
      final transport = AiHttpTransportIo(
        clientFactory: () => client,
        streamIdleTimeout: const Duration(milliseconds: 80),
      );

      final received = <AiStreamChunk>[];
      Object? failure;
      final done = Completer<void>();
      transport
          .streamChatCompletion(request: request(), cancelToken: AiCancelToken())
          .listen(
            received.add,
            onError: (Object error) {
              failure = error;
              if (!done.isCompleted) done.complete();
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
          );
      streamCtrl.add(
        utf8.encode('data: {"choices":[{"delta":{"content":"前半段"}}]}\n\n'),
      );
      // 此后服务端不再发送任何数据，也不关闭连接。
      await done.future.timeout(const Duration(seconds: 3));

      expect(
        received.whereType<AiContentDelta>().map((c) => c.text).join(),
        '前半段',
      );
      expect(failure, isA<AiTransportException>());
      final error = failure! as AiTransportException;
      expect(error.isTimeout, isTrue);
      expect(error.isNetworkError, isTrue);
      expect(error.isTransientServerError, isFalse);
    });

    test('错误响应解析 Retry-After 秒数并透传额度与参数兼容性标志', () async {
      Future<AiTransportException> failWith(
        int status,
        String body, {
        Map<String, String> headers = const <String, String>{},
      }) async {
        final client = _ScriptedHttpClient(
          (_) async => http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(body)),
            status,
            headers: <String, String>{
              'content-type': 'application/json',
              ...headers,
            },
          ),
        );
        try {
          await AiHttpTransportIo(clientFactory: () => client)
              .streamChatCompletion(
                request: request(),
                cancelToken: AiCancelToken(),
              )
              .toList();
        } on AiTransportException catch (error) {
          return error;
        }
        fail('应当抛出 AiTransportException');
      }

      final limited = await failWith(
        429,
        '{"error":{"message":"Rate limit reached"}}',
        headers: const <String, String>{'retry-after': '3'},
      );
      expect(limited.statusCode, 429);
      expect(limited.retryAfterMs, 3000);
      expect(limited.isTransientServerError, isTrue);

      final dated = await failWith(429, '{}', headers: {
        'retry-after': 'Fri, 01 Jan 2100 00:00:00 GMT',
      });
      expect(dated.retryAfterMs, greaterThan(AiAgentRunner.maxHonoredRetryAfterMs));

      final now = DateTime.utc(2026, 11, 29, 8, 20, 0, 500);
      for (final date in [
        'Sun, 29 Nov 2026 08:20:04 GMT',
        'Sunday, 29-Nov-26 08:20:04 GMT',
        'Sun Nov 29 08:20:04 2026',
      ]) {
        expect(AiTransportException.parseRetryAfterMs(date, now: now), 3500);
      }
      expect(AiTransportException.parseRetryAfterMs('Sun, 29 Nov 2026 08:19:59 GMT', now: now), 0);
      expect(AiTransportException.parseRetryAfterMs('1.25'), 1250);
      expect(AiTransportException.parseRetryAfterMs('Infinity'), isNull);
      expect(AiTransportException.parseRetryAfterMs('bad date'), isNull);

      final quota = await failWith(
        429,
        '{"error":{"message":"You exceeded your current quota","code":"insufficient_quota"}}',
      );
      expect(quota.isQuotaExhausted, isTrue);
      expect(quota.retryAfterMs, isNull);
      expect(quota.isTransientServerError, isFalse);

      final temperature = await failWith(
        400,
        '{"error":{"message":"Unsupported value: temperature","param":"temperature","code":"unsupported_value"}}',
      );
      expect(temperature.isTemperatureUnsupported, isTrue);
      expect(temperature.isTransientServerError, isFalse);
    });
  });
}

AiMessage _userMsg(
  String id,
  String content, {
  List<AiImageAttachment> attachments = const <AiImageAttachment>[],
}) =>
    AiMessage(
      id: id,
      role: AiRole.user,
      content: content,
      attachments: attachments,
      createdAtEpochMs: 1,
    );

AiMessage _assistantMsg(
  String id,
  String content, {
  String errorMessage = '',
}) =>
    AiMessage(
      id: id,
      role: AiRole.assistant,
      content: content,
      errorMessage: errorMessage,
      createdAtEpochMs: 1,
    );
