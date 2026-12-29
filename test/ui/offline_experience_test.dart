import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/apple/liquid_glass_theme.dart';
import 'package:courselens/ui/state/ai_academic_tool_bridge.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetBundle extends AssetBundle {
  _MemAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) throw FlutterError('Asset not found: $key');
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) throw FlutterError('Asset not found: $key');
    return utf8.decode(bytes);
  }
}

class _SilentResidency implements ResidencyService {
  @override
  String get capabilityDescription => '测试常驻服务';

  @override
  bool get supportsDesktopTray => false;

  @override
  bool get supportsLaunchAtStartup => false;

  @override
  Future<void> initialize({
    required bool closeToTray,
    required void Function() onShowRequested,
    required Future<void> Function() onQuitRequested,
    void Function(String tab)? onOpenTabRequested,
    bool useNativeMenuBar = false,
  }) async {}

  @override
  Future<bool> setCloseToTray(bool enabled) async => true;

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async => true;

  @override
  Future<void> updateGrabRunning({
    required bool running,
    required String statusSummary,
  }) async {}

  @override
  Future<void> updateGlanceSnapshot(GlanceSnapshot snapshot) async {}

  @override
  Future<void> clearGlanceSnapshot() async {}

  @override
  Future<void> showWindow() async {}

  @override
  Future<void> quitApp() async {}

  @override
  Future<void> dispose() async {}
}

class _SilentNotifications extends NotificationService {
  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<int> syncCourseReminders(List<CourseReminder> reminders) async => 0;

  @override
  Future<void> clearCourseReminders() async {}

  @override
  Future<void> notifyGrabOutcome({
    required String title,
    required String body,
  }) async {}
}

HttpResponse _htmlResp(
  String url,
  String body, {
  int status = 200,
  String? finalUrl,
  List<String> setCookies = const <String>[],
}) {
  final effectiveFinalUrl = finalUrl ?? url;
  final parsedSource = Urls.parseUrl(effectiveFinalUrl) ?? Urls.parseUrl(url);
  final parsedCookies = <StoredCookie>[
    if (parsedSource != null)
      for (final raw in setCookies)
        ?SetCookie.parse(raw, parsedSource, 1794700000),
  ];
  return HttpResponse(
    status: status,
    headers: <String, List<String>>{
      'Content-Type': const <String>['text/html; charset=utf-8'],
      if (setCookies.isNotEmpty) 'Set-Cookie': setCookies,
    },
    body: Uint8List.fromList(utf8.encode(body)),
    finalUrl: effectiveFinalUrl,
    cookies: parsedCookies,
  );
}

HttpResponse _jsonResp(String url, String body, {int status = 200}) =>
    HttpResponse(
      status: status,
      headers: const <String, List<String>>{
        'Content-Type': <String>['application/json; charset=utf-8'],
      },
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: url,
    );

class _MultiNodeQustRouter implements HttpEngine {
  _MultiNodeQustRouter(this.fixtures);

  final Map<String, String> fixtures;
  final Set<String> offlineHosts = <String>{};
  bool allOffline = false;
  bool selectionOpen = true;
  bool failSections = false;
  final List<String> seenUrls = <String>[];

  @override
  Future<HttpResponse> execute(HttpRequest req) async {
    seenUrls.add(req.url);
    final uri = Uri.parse(req.url);
    if (allOffline || offlineHosts.contains(uri.host.toLowerCase())) {
      throw AcademicException(
        AcademicStatus.NETWORK_RETRYABLE,
        "网络连接失败：Failed host lookup: '${uri.host}' (OS Error: No address associated with hostname, errno = 7)",
      );
    }

    if (uri.path == '/jwglxt' || uri.path == '/jwglxt/') {
      return _htmlResp(
        req.url,
        fixtures['qust-login-jwglxt.html']!,
        finalUrl: '${uri.scheme}://${uri.host}/jwglxt/xtgl/login_slogin.html',
      );
    }
    if (uri.path == '/jwglxt/xtgl/login_slogin.html' &&
        req.method == HttpMethod.get) {
      return _htmlResp(
        req.url,
        fixtures['qust-login-jwglxt.html']!,
        setCookies: const <String>[
          'JSESSIONID=JW_PRELOGIN; Path=/jwglxt; HttpOnly',
        ],
      );
    }
    if (uri.path == '/jwglxt/xtgl/login_getPublicKey.html') {
      return _jsonResp(req.url, fixtures['qust-publickey.json']!);
    }
    if (uri.path == '/jwglxt/xtgl/login_slogin.html' &&
        req.method == HttpMethod.post) {
      return _htmlResp(
        req.url,
        fixtures['qust-init-menu-v9.html']!,
        status: 302,
        finalUrl: '${uri.scheme}://${uri.host}/jwglxt/xtgl/index_initMenu.html',
        setCookies: const <String>[
          'JSESSIONID=JW_AUTHED; Path=/jwglxt; HttpOnly',
        ],
      );
    }
    if (uri.path == '/jwglxt/xtgl/index_initMenu.html') {
      return _htmlResp(req.url, fixtures['qust-init-menu-v9.html']!);
    }
    if (uri.path == '/jwglxt/xtgl/index_cxYhxxIndex.html') {
      return _htmlResp(req.url, fixtures['qust-user-card.html']!);
    }
    if (uri.path == '/jwglxt/kbcx/xskbcx_cxXsgrkb.html') {
      return _jsonResp(req.url, fixtures['qust-timetable-2026-1.json']!);
    }
    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsgrcj.html') {
      return _jsonResp(req.url, fixtures['qust-grades.json']!);
    }
    if (uri.path == '/jwglxt/kwgl/kscx_cxXsksxxIndex.html') {
      return _jsonResp(req.url, fixtures['qust-exams.json']!);
    }
    if (uri.path == '/jwglxt/xkcx/xkmdcx_cxXkmdcxIndex.html') {
      return _jsonResp(req.url, fixtures['qust-enrolled-courses.json']!);
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbIndex.html') {
      if (!selectionOpen) {
        return _htmlResp(req.url, fixtures['qust-zzxk-closed.html']!);
      }
      return _htmlResp(
        req.url,
        '''
        <html><body>
          <input type="hidden" name="iskxk" id="iskxk" value="1"/>
          <input type="hidden" name="xkxnm" id="xkxnm" value="2026"/>
          <input type="hidden" name="xkxqm" id="xkxqm" value="3"/>
          <input type="hidden" name="rwlx" value="1"/>
          <input type="hidden" name="xkly" value="1"/>
          <ul class="nav-tabs">
            <li><a onclick="queryCourse(this,'01','XKKZ_MAJOR','2024','2805','1')">主修课程</a></li>
          </ul>
        </body></html>
        ''',
      );
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbDisplay.html') {
      return _htmlResp(req.url, '<input type="hidden" name="rwlx" value="1"/>');
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html') {
      return _jsonResp(
        req.url,
        jsonEncode(<String, Object?>{
          'tmpList': <Map<String, Object?>>[
            <String, Object?>{
              'kch_id': 'QBIO301',
              'kcmc': '示例工程实验',
              'xf': '2.5',
              'jxb_id': 'JXB_QBIO301',
            },
          ],
        }),
      );
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzbjk_cxJxbWithKchZzxkYzb.html') {
      if (failSections) {
        throw const AcademicException(
          AcademicStatus.NETWORK_RETRYABLE,
          '请求教务服务器超时，请检查校园网或 VPN 连接',
        );
      }
      return _jsonResp(
        req.url,
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'do_jxb_id': 'DO_JXB_QBIO301',
            'jxb_id': 'JXB_QBIO301',
            'jxbmc': '合生实验01班',
            'jsxm': '张云教授',
            'jxbrl': '40',
            'yxzrs': '12',
          },
        ]),
      );
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html') {
      return _jsonResp(req.url, '[]');
    }
    return _htmlResp(req.url, 'Not Found: ${req.url}', status: 404);
  }
}

class _FlakyAiTransport implements AiTransport {
  bool shouldFail = true;
  int callCount = 0;

  @override
  Stream<AiStreamChunk> streamChatCompletion({
    required AiChatRequest request,
    required AiCancelToken cancelToken,
  }) async* {
    callCount += 1;
    if (shouldFail) {
      throw const AiTransportException(
        '无法连接 AI 模型服务：当前网络不可用',
        isNetworkError: true,
      );
    }
    yield const AiContentDelta('网络恢复后已成功生成回复！');
    yield const AiFinishChunk('stop');
  }

  @override
  Future<AiConnectionTestResult> testConnectionAndFetchModels({
    required String baseUrl,
    required String apiKey,
    String? preferredModel,
  }) async {
    return AiConnectionTestResult(ok: true, message: 'ok');
  }

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> qustFixtures;
  late Map<String, Uint8List> rawAssetBytes;

  setUpAll(() {
    const names = <String>[
      'qust-enrolled-courses.json',
      'qust-exams.json',
      'qust-grades.json',
      'qust-init-menu-v9.html',
      'qust-login-jwglxt.html',
      'qust-publickey.json',
      'qust-timetable-2026-1.json',
      'qust-user-card.html',
      'qust-zzxk-closed.html',
    ];
    qustFixtures = <String, String>{
      for (final name in names)
        name: File('test/fixtures/academic/$name').readAsStringSync(),
    };
    rawAssetBytes = <String, Uint8List>{
      'assets/fixtures/demo.fixtures.json':
          File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
    };
  });

  group('Offline & Unreachable Server Experience', () {
    test('Offline exam SWR and forceRefresh preserve cached exams and seats without wiping disk cache', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _MultiNodeQustRouter(qustFixtures);
      var clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      addTearDown(ctrl.dispose);
      await ctrl.bootstrap();

      expect(
        await ctrl.loginWithCredentials(
          profile: AccountProfile.qustTemplate,
          username: '2024000001',
          password: 'pw',
        ),
        isTrue,
      );
      await ctrl.loadExams();
      expect(ctrl.exams, isNotEmpty);
      final cachedCount = ctrl.exams.length;

      // Advance past 2h TTL and disconnect network
      clock = clock.add(const Duration(hours: 3));
      router.allOffline = true;

      // 1) Stale SWR silent refresh
      await ctrl.loadExams();
      await pumpEventQueue();
      expect(ctrl.exams.length, equals(cachedCount));
      expect(ctrl.lastError, isNull);
      expect(ctrl.isServerUnreachable, isTrue);
      expect(
        ctrl.serverConnectionState,
        equals(ServerConnectionState.offlineCached),
      );

      // 2) Manual forceRefresh while offline
      await ctrl.loadExams(forceRefresh: true);
      expect(ctrl.exams.length, equals(cachedCount));
      expect(ctrl.lastError, isNotNull);
      expect(ctrl.lastError, contains('本地缓存'));
      expect(ctrl.lastError, isNot(contains('NETWORK_RETRYABLE')));

      final cacheInspector = AcademicCacheStore(prefs, nowProvider: () => clock);
      expect(
        cacheInspector.readExams('qust::2024000001')?.value.length,
        equals(cachedCount),
      );
    });

    test('Cold start without live credentials/cookies enters isOfflineReadOnly and never overwrites isDemoMode=true', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final initialStore = InMemorySecureStore();
      final router = _MultiNodeQustRouter(qustFixtures);
      final clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl1 = AppController(
        preferences: prefs,
        secureStore: initialStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      await ctrl1.bootstrap();
      expect(
        await ctrl1.loginWithCredentials(
          profile: AccountProfile.qustTemplate,
          username: '2024000001',
          password: 'pw',
        ),
        isTrue,
      );
      await ctrl1.loadGrades();
      await ctrl1.loadExams();
      final expectedScheduleLen = ctrl1.schedule.entries.length;
      final expectedGradesLen = ctrl1.gradeReport.grades.length;
      final expectedExamsLen = ctrl1.exams.length;
      ctrl1.dispose();

      // Simulate Web page reload: prefs still has AccountProfile + AcademicCacheStore,
      // while fresh InMemorySecureStore has zero credentials/cookies and network is down.
      router.allOffline = true;
      final ctrlReloaded = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock.add(const Duration(minutes: 25)),
      );
      addTearDown(ctrlReloaded.dispose);
      await ctrlReloaded.bootstrap();

      expect(ctrlReloaded.isDemoMode, isFalse);
      expect(prefs.isDemoMode, isFalse);
      expect(ctrlReloaded.isOfflineReadOnly, isTrue);
      expect(
        ctrlReloaded.serverConnectionState,
        equals(ServerConnectionState.offlineCached),
      );
      expect(ctrlReloaded.identity.name, equals('测试同学'));
      expect(ctrlReloaded.schedule.entries.length, equals(expectedScheduleLen));
      expect(
        ctrlReloaded.gradeReport.grades.length,
        equals(expectedGradesLen),
      );
      expect(ctrlReloaded.exams.length, equals(expectedExamsLen));
    });

    test('Worker offline cold start with AUTO systemId falls back to cached schedule instead of demo mode', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final clock = DateTime(2026, 11, 15, 10, 0);
      final router = _MultiNodeQustRouter(qustFixtures);
      const workerUrl = 'https://offline-test.example.workers.dev';
      const apiKey = 'cl_worker_offline_auto_key';
      var workerOffline = false;

      MockClient buildWorkerMock() => MockClient((req) async {
            if (workerOffline) {
              throw const SocketException(
                "Failed host lookup: 'offline-test.example.workers.dev'",
              );
            }
            if (req.url.path == '/v1/session') {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode(<String, Object?>{
                    'ok': true,
                    'authenticated': true,
                    'systemId': 'AUTO',
                    'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
                    'casBaseUrl': '',
                    'username': '2024000001',
                    'identity': const <String, String>{
                      'name': '测试同学',
                      'studentId': '2024000001',
                    },
                  }),
                ),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            if (req.url.path == '/v1/proxy') {
              final payload = jsonDecode(req.body) as Map<String, Object?>;
              final inner = await router.execute(
                HttpRequest(
                  method: (payload['method'] as String? ?? 'GET') == 'POST'
                      ? HttpMethod.post
                      : HttpMethod.get,
                  url: payload['url'] as String,
                  body: (payload['bodyBase64'] as String?)?.isNotEmpty == true
                      ? base64Decode(payload['bodyBase64'] as String)
                      : null,
                ),
              );
              return http.Response(
                jsonEncode(<String, Object?>{
                  'ok': true,
                  'status': inner.status,
                  'finalUrl': inner.finalUrl,
                  'headers': inner.headers,
                  'bodyBase64': base64Encode(inner.body),
                }),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json',
                },
              );
            }
            return http.Response('Not Found', 404);
          });

      final ctrl1 = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        workerHttpClient: buildWorkerMock(),
        nowProvider: () => clock,
      );
      await ctrl1.bootstrap();
      expect(
        await ctrl1.loginWithWorkerApiKey(workerUrl: workerUrl, apiKey: apiKey),
        isTrue,
      );
      await pumpEventQueue();
      expect(ctrl1.schedule.entries, isNotEmpty);
      final savedScheduleLen = ctrl1.schedule.entries.length;

      // Force archived systemId back to AUTO to exercise non-optimistic /v1/session fallback
      final archive = SessionArchive(
        store: secureStore,
        service: 'dev.courselens.sessions',
      );
      await archive.save(
        const SavedAccount(
          schoolId: 'qust',
          accountKey: '2024000001',
          protocol: 'worker',
          baseUrl: 'https://jwglxt.qust.edu.cn/jwglxt',
          workerUrl: workerUrl,
          username: '2024000001',
          systemId: '',
          scheduleTermId: '2026-2027-1',
        ),
        const <StoredCookie>[],
      );
      await prefs.saveAccounts(<AccountProfile>[
        ctrl1.profiles.first.copyWith(systemId: 'AUTO'),
      ]);
      ctrl1.dispose();

      workerOffline = true;
      final ctrlOffline = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        workerHttpClient: buildWorkerMock(),
        nowProvider: () => clock.add(const Duration(minutes: 10)),
      );
      addTearDown(ctrlOffline.dispose);
      await ctrlOffline.bootstrap();

      expect(ctrlOffline.isDemoMode, isFalse);
      expect(ctrlOffline.isWorkerSessionActive, isTrue);
      expect(ctrlOffline.isServerUnreachable, isTrue);
      expect(
        ctrlOffline.serverConnectionState,
        equals(ServerConnectionState.offlineCached),
      );
      expect(ctrlOffline.schedule.entries.length, equals(savedScheduleLen));
    });

    test('Multi-node fallback switches from unreachable primary node to online secondary node', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _MultiNodeQustRouter(qustFixtures);
      final clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      addTearDown(ctrl.dispose);
      await ctrl.bootstrap();

      expect(
        await ctrl.loginWithCredentials(
          profile: AccountProfile.qustTemplate,
          username: '2024000001',
          password: 'pw',
        ),
        isTrue,
      );
      await pumpEventQueue();
      expect(ctrl.canSwitchFallbackNode, isTrue);

      // Take primary host down while secondary jwglxt2.qust.edu.cn stays online
      router.offlineHosts.add('jwglxt.qust.edu.cn');
      await ctrl.loadSchedule(forceRefresh: true);
      expect(ctrl.isServerUnreachable, isTrue);
      expect(ctrl.lastError, isNotNull);

      final switched = await ctrl.switchToFallbackAcademicNode();
      expect(switched, isTrue);
      expect(
        ctrl.activeAcademicBaseUrl,
        equals('https://jwglxt2.qust.edu.cn/jwglxt'),
      );
      expect(ctrl.isServerUnreachable, isFalse);
      expect(ctrl.lastError, isNull);
      expect(
        router.seenUrls.any((u) => u.contains('jwglxt2.qust.edu.cn')),
        isTrue,
      );
    });

    testWidgets('UI renders amber offline banner, cache age pill, offline selection empty state, section retry, and AI retry', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'cl.apple_glass_preference': AppleGlassPreference.auto.name,
      });
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _MultiNodeQustRouter(qustFixtures);
      final aiTransport = _FlakyAiTransport();
      var clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        aiTransport: aiTransport,
        nowProvider: () => clock,
      );
      addTearDown(ctrl.dispose);
      await ctrl.bootstrap();

      await ctrl.loginWithCredentials(
        profile: AccountProfile.qustTemplate,
        username: '2024000001',
        password: 'pw',
      );
      await ctrl.loadEnrolledCourses();
      clock = clock.add(const Duration(minutes: 12));

      // Go offline and trigger manual schedule refresh
      router.allOffline = true;
      await ctrl.loadSchedule(forceRefresh: true);

      await tester.pumpWidget(CourseLensApp(controller: ctrl));
      await tester.pumpAndSettle();

      // 1) Schedule screen shows amber offline banner + retry + fallback node + cache age pill
      expect(find.byKey(const Key('status-banner-offline-warning')), findsOneWidget);
      expect(find.byKey(const Key('status-banner-retry-button')), findsOneWidget);
      expect(
        find.byKey(const Key('status-banner-fallback-node-button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('schedule-cache-age-pill')), findsOneWidget);
      expect(find.textContaining('离线缓存'), findsWidgets);

      // Dismiss banner
      await tester.tap(find.byKey(const Key('status-banner-dismiss-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('status-banner-offline-warning')), findsNothing);

      // 2) Switch to Courses -> Selection while offline & uncached: shows offline empty card
      ctrl.selectTab(CourseLensTabs.courses);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('courses-selection-offline-empty')),
        findsOneWidget,
      );

      // Tap "查看本地已选名单" -> jumps to cached Enrolled sub-view
      await tester.tap(find.text('查看本地已选名单'));
      await tester.pumpAndSettle();
      expect(ctrl.coursesSubViewIndex, equals(1));
      expect(find.textContaining('缓存 ·'), findsWidgets);

      // 3) Bring network online for catalog, but fail section loading -> shows retry button instead of infinite spinner
      router.allOffline = false;
      router.failSections = true;
      ctrl.setCoursesSubViewIndex(0);
      await tester.pumpAndSettle();
      expect(find.text('示例工程实验'), findsOneWidget);

      await tester.tap(find.text('示例工程实验'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('retry-sections-QBIO301')), findsOneWidget);

      router.failSections = false;
      await tester.tap(find.byKey(const Key('retry-sections-QBIO301')));
      await tester.pumpAndSettle();
      expect(find.text('合生实验01班'), findsOneWidget);

      // 4) AI tool bridge offline source metadata & AiMessageBubble retry button
      router.allOffline = true;
      await ctrl.loadSchedule(forceRefresh: true);
      final bridge = AiAcademicToolBridge(ctrl);
      final schedTool = await bridge.executeTool('get_schedule', <String, dynamic>{});
      final schedJson = jsonDecode(schedTool.outputJson) as Map<String, dynamic>;
      expect(schedJson['dataSource'], equals('local_cache'));
      expect(schedJson['offlineNotice'], isNotNull);

      final gradesTool =
          await bridge.executeTool('get_grades_and_stats', <String, dynamic>{});
      final gradesJson =
          jsonDecode(gradesTool.outputJson) as Map<String, dynamic>;
      expect(gradesJson['dataSource'], equals('offline_uncached'));

      // Configure AI profile and test failed message one-tap retry
      await ctrl.ai.saveProfile(
        presetId: 'deepseek',
        name: 'Test AI',
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-chat',
        apiKey: 'sk-test-123456',
      );
      ctrl.selectTab(CourseLensTabs.ai);
      await tester.pumpAndSettle();

      aiTransport.shouldFail = true;
      await ctrl.ai.sendMessage('帮我看下明天的课');
      await tester.pumpAndSettle();
      expect(aiTransport.callCount, equals(1));
      final failedMsg = ctrl.ai.activeMessages.last;
      expect(failedMsg.errorMessage, contains('无法连接 AI 模型服务'));
      final retryFinder = find.byKey(Key('ai-msg-retry-${failedMsg.id}'));
      expect(retryFinder, findsOneWidget);

      aiTransport.shouldFail = false;
      await tester.tap(retryFinder);
      await tester.pumpAndSettle();
      expect(aiTransport.callCount, equals(2));
      expect(find.textContaining('网络恢复后已成功生成回复'), findsOneWidget);
    });

    test('Offline manual schedule refresh preserves disk cache timestamps, and isOfflineReadOnly surfaces clear feedback instead of silent no-op', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _MultiNodeQustRouter(qustFixtures);
      var clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      await ctrl.bootstrap();
      expect(
        await ctrl.loginWithCredentials(
          profile: AccountProfile.qustTemplate,
          username: '2024000001',
          password: 'pw',
        ),
        isTrue,
      );
      await pumpEventQueue();
      final cacheInspector = AcademicCacheStore(prefs, nowProvider: () => clock);
      final initialCatalogAt =
          cacheInspector.readCatalog('qust::2024000001')?.cachedAtMs;
      final initialScheduleAt = cacheInspector
          .readSchedule('qust::2024000001', '2026-2027-1')
          ?.cachedAtMs;
      final initialScheduleCount = ctrl.schedule.entries.length;
      expect(initialCatalogAt, isNotNull);
      expect(initialScheduleAt, isNotNull);

      // Advance clock by 20m, go offline, and manually refresh schedule:
      // catalog & schedule timestamps MUST NOT be overwritten with newer offline time.
      clock = clock.add(const Duration(minutes: 20));
      router.allOffline = true;
      await ctrl.loadSchedule(forceRefresh: true);
      expect(ctrl.isServerUnreachable, isTrue);
      expect(ctrl.lastError, isNotNull);
      expect(ctrl.schedule.entries.length, equals(initialScheduleCount));
      expect(
        cacheInspector.readCatalog('qust::2024000001')?.cachedAtMs,
        equals(initialCatalogAt),
      );
      expect(
        cacheInspector
            .readSchedule('qust::2024000001', '2026-2027-1')
            ?.cachedAtMs,
        equals(initialScheduleAt),
      );
      ctrl.dispose();

      // Reload into isOfflineReadOnly (no credentials/cookies in store)
      final ctrlReadOnly = AppController(
        preferences: prefs,
        secureStore: InMemorySecureStore(),
        notifications: _SilentNotifications(),
        residency: _SilentResidency(),
        assetBundle: _MemAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      addTearDown(ctrlReadOnly.dispose);
      await ctrlReadOnly.bootstrap();
      expect(ctrlReadOnly.isOfflineReadOnly, isTrue);
      expect(ctrlReadOnly.lastError, isNull);

      // Manual schedule refresh in isOfflineReadOnly must surface clear error (not silent no-op)
      await ctrlReadOnly.loadSchedule(forceRefresh: true);
      expect(ctrlReadOnly.lastError, isNotNull);
      expect(ctrlReadOnly.lastError, contains('离线只读缓存模式'));
      expect(
        ctrlReadOnly.schedule.entries.length,
        equals(initialScheduleCount),
      );
    });
  });
}
