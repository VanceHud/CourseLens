import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryAssetBundle extends AssetBundle {
  _InMemoryAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return utf8.decode(bytes);
  }
}

class _NoopResidencyService implements ResidencyService {
  @override
  String get capabilityDescription => '测试沙盒常驻服务';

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

class _NoopNotificationService extends NotificationService {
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

class _InstrumentedQustRouter implements HttpEngine {
  _InstrumentedQustRouter(this.fixtures);

  final Map<String, String> fixtures;
  final List<String> seenPaths = <String>[];
  bool offline = false;
  bool selectionOpen = false;
  String? scheduleJsonOverride;
  String? initMenuHtmlOverride;

  int countMatching(String fragment) =>
      seenPaths.where((p) => p.contains(fragment)).length;

  @override
  Future<HttpResponse> execute(HttpRequest req) async {
    final uri = Uri.parse(req.url);
    seenPaths.add(uri.path);

    if (offline) {
      throw const AcademicException(
        AcademicStatus.NETWORK_RETRYABLE,
        'Simulated offline network',
      );
    }

    if (uri.path == '' || uri.path == '/') {
      return _htmlResp(req.url, fixtures['qust-root-meta-refresh.html']!);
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
      return _htmlResp(
        req.url,
        initMenuHtmlOverride ?? fixtures['qust-init-menu-v9.html']!,
      );
    }
    if (uri.path == '/jwglxt/kbcx/xskbcx_cxRjc.html') {
      return _jsonResp(
        req.url,
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'jcdm': '1',
            'qssj': '08:00',
            'jssj': '08:50',
          },
          <String, Object?>{
            'jcdm': '2',
            'qssj': '09:00',
            'jssj': '09:50',
          },
        ]),
      );
    }
    if (uri.path == '/jwglxt/xtgl/index_cxYhxxIndex.html') {
      return _htmlResp(req.url, fixtures['qust-user-card.html']!);
    }
    if (uri.path == '/jwglxt/kbcx/xskbcx_cxXsgrkb.html') {
      return _jsonResp(
        req.url,
        scheduleJsonOverride ?? fixtures['qust-timetable-2026-1.json']!,
      );
    }
    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsgrcj.html') {
      return _jsonResp(req.url, fixtures['qust-grades.json']!);
    }
    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsKccjList.html') {
      return _jsonResp(req.url, fixtures['qust-grade-subitems.json']!);
    }
    if (uri.path == '/jwglxt/kwgl/kscx_cxXsksxxIndex.html') {
      return _jsonResp(req.url, fixtures['qust-exams.json']!);
    }
    if (uri.path == '/jwglxt/xsxy/xsxyqk_cxXsxyqkIndex.html') {
      return _htmlResp(req.url, fixtures['qust-xsxy-index.html']!);
    }
    if (uri.path == '/jwglxt/xsxy/xsxyqk_cxJxzxjhxfyqKcxx.html') {
      return _jsonResp(req.url, fixtures['qust-xsxy-courses.json']!);
    }
    if (uri.path == '/jwglxt/xkcx/xkmdcx_cxXkmdcxIndex.html') {
      return _jsonResp(req.url, fixtures['qust-enrolled-courses.json']!);
    }
    if (uri.path == '/jwglxt/cdjy/cdjy_cxKxcdlb.html') {
      if (req.method == HttpMethod.get) {
        return _htmlResp(
          req.url,
          '<select id="xqh_id"><option value="1">四方校区</option></select>'
          '<select id="cdjylx"><option value="001">多媒体教室</option></select>',
        );
      }
      return _jsonResp(req.url, fixtures['qust-empty-classrooms.json']!);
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
    if (uri.path == '/jwglxt/xsxk/zzxkyzbjk_xkBcZyZzxkYzb.html') {
      return _jsonResp(req.url, '{"flag":"1","msg":"选课成功"}');
    }
    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html') {
      return _jsonResp(req.url, '[]');
    }
    return _htmlResp(req.url, 'Not Found: ${req.url}', status: 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> qustFixtures;
  late Map<String, Uint8List> rawAssetBytes;

  setUpAll(() {
    const names = <String>[
      'qust-empty-classrooms.json',
      'qust-enrolled-courses.json',
      'qust-exams.json',
      'qust-grade-subitems.json',
      'qust-grades.json',
      'qust-init-menu-v9.html',
      'qust-login-jwglxt.html',
      'qust-publickey.json',
      'qust-root-meta-refresh.html',
      'qust-timetable-2026-1.json',
      'qust-user-card.html',
      'qust-xsxy-courses.json',
      'qust-xsxy-index.html',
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

  group('On-Demand Lazy Loading, Local Cache & SWR Cold Startup', () {
    test('Settings login makes zero eager business requests and each tab/sub-tab loads strictly on demand', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _InstrumentedQustRouter(qustFixtures);
      final clock = DateTime(2026, 11, 15, 10, 0);

      final controller = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router,
        nowProvider: () => clock,
      );
      addTearDown(controller.dispose);
      await controller.bootstrap();

      // User navigates to Settings and logs in
      controller.openSettings();
      final ok = await controller.loginWithCredentials(
        profile: AccountProfile.qustTemplate,
        username: '2024000001',
        password: 'pw',
      );
      expect(ok, isTrue);
      await pumpEventQueue();

      // Zero business module endpoints hit during Settings login
      expect(router.countMatching('xskbcx_cxXsgrkb'), equals(0));
      expect(router.countMatching('cjcx_cxXsgrcj'), equals(0));
      expect(router.countMatching('kscx_cxXsksxxIndex'), equals(0));
      expect(router.countMatching('xsxyqk_cxXsxyqkIndex'), equals(0));
      expect(router.countMatching('xkmdcx_cxXkmdcxIndex'), equals(0));
      expect(router.countMatching('zzxkyzb'), equals(0));
      expect(router.countMatching('cdjy'), equals(0));

      // Visiting Schedule loads ONLY catalog + schedule
      controller.selectTab(CourseLensTabs.schedule);
      await pumpEventQueue();
      expect(router.countMatching('xskbcx_cxXsgrkb'), equals(1));
      expect(router.countMatching('cjcx_cxXsgrcj'), equals(0));
      expect(router.countMatching('kscx_cxXsksxxIndex'), equals(0));
      expect(router.countMatching('xsxyqk_cxXsxyqkIndex'), equals(0));
      expect(router.countMatching('xkmdcx_cxXkmdcxIndex'), equals(0));
      expect(controller.schedule.entries, isNotEmpty);

      // Re-visiting Schedule within TTL (12h) hits fresh local cache (0 extra requests)
      controller.openSettings();
      controller.selectTab(CourseLensTabs.schedule);
      await pumpEventQueue();
      expect(router.countMatching('xskbcx_cxXsgrkb'), equals(1));

      // Visiting Academic Hub (-> default sub-tab 0 Grades) loads ONLY grades
      controller.selectTab(CourseLensTabs.academic);
      await pumpEventQueue();
      expect(router.countMatching('cjcx_cxXsgrcj'), equals(1));
      expect(router.countMatching('kscx_cxXsksxxIndex'), equals(0));
      expect(router.countMatching('xsxyqk_cxXsxyqkIndex'), equals(0));

      // Switching sub-tab to Exams (1) loads ONLY exams
      controller.setAcademicHubTabIndex(1);
      await pumpEventQueue();
      expect(router.countMatching('kscx_cxXsksxxIndex'), equals(1));
      expect(router.countMatching('xsxyqk_cxXsxyqkIndex'), equals(0));

      // Switching sub-tab to Progress (2) loads ONLY progress
      controller.setAcademicHubTabIndex(2);
      await pumpEventQueue();
      expect(router.countMatching('xsxyqk_cxXsxyqkIndex'), equals(1));
      expect(controller.academicProgress, isNotNull);

      // Visiting Tab 0 (Courses -> default sub-view 0 Selection) loads ONLY selection
      controller.selectTab(0);
      await pumpEventQueue();
      expect(router.countMatching('zzxkyzb'), greaterThan(0));
      expect(router.countMatching('xkmdcx_cxXkmdcxIndex'), equals(0));
      expect(router.countMatching('cdjy'), equals(0));

      // Switching to Enrolled (1) loads enrolled courses
      controller.setCoursesSubViewIndex(1);
      await pumpEventQueue();
      expect(router.countMatching('xkmdcx_cxXkmdcxIndex'), equals(1));
      expect(controller.enrolledCourses, isNotEmpty);

      // Switching to Classrooms (2) loads classroom filter options
      controller.setCoursesSubViewIndex(2);
      await pumpEventQueue();
      expect(router.countMatching('cdjy_cxKxcdlb'), equals(1));
      expect(controller.availableCampuses, isNotEmpty);
    });

    test('Optimistic cold restart paints fresh cached schedule with 0 network requests, and SWR refreshes stale cache safely offline/online', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      var clock = DateTime(2026, 11, 15, 10, 0);

      // Session 1: login and populate local schedule cache
      final router1 = _InstrumentedQustRouter(qustFixtures);
      final ctrl1 = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router1,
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
      await pumpEventQueue();
      expect(ctrl1.schedule.entries, isNotEmpty);
      expect(ctrl1.scheduleTermId, equals('2026-2027-1'));
      final initialCount = ctrl1.schedule.entries.length;
      ctrl1.dispose();

      // Session 2 (cold restart 1 hour later, within 6h catalog & 12h schedule TTL):
      // Expect ZERO network requests and instant full schedule + identity hydration!
      clock = clock.add(const Duration(hours: 1));
      final router2 = _InstrumentedQustRouter(qustFixtures);
      final ctrl2 = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => router2,
        nowProvider: () => clock,
      );
      await ctrl2.bootstrap();
      await pumpEventQueue();
      expect(ctrl2.isDemoMode, isFalse);
      expect(ctrl2.scheduleTermId, equals('2026-2027-1'));
      expect(ctrl2.schedule.entries.length, equals(initialCount));
      expect(ctrl2.identity.name, equals('测试同学'));
      expect(router2.seenPaths, isEmpty);
      ctrl2.dispose();

      // Session 3 (13 hours later -> stale cache, device offline):
      // Cached schedule paints immediately and is NOT wiped on silent SWR error.
      clock = clock.add(const Duration(hours: 13));
      final routerOffline = _InstrumentedQustRouter(qustFixtures)
        ..offline = true;
      final ctrl3 = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => routerOffline,
        nowProvider: () => clock,
      );
      await ctrl3.bootstrap();
      await pumpEventQueue();
      expect(ctrl3.isDemoMode, isFalse);
      expect(ctrl3.schedule.entries.length, equals(initialCount));
      expect(ctrl3.lastError, isNull);
      ctrl3.dispose();

      // Session 4 (back online -> SWR silently replaces cached schedule with fresh upstream data)
      final updatedScheduleMap = jsonDecode(
        qustFixtures['qust-timetable-2026-1.json']!,
      ) as Map<String, dynamic>;
      final updatedKbList = List<Map<String, dynamic>>.from(
        (updatedScheduleMap['kbList'] as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map<dynamic, dynamic>)),
      );
      updatedKbList.first['kcmc'] = '更新后的基因编辑技术';
      updatedScheduleMap['kbList'] = updatedKbList;

      final routerOnline = _InstrumentedQustRouter(qustFixtures)
        ..scheduleJsonOverride = jsonEncode(updatedScheduleMap);
      final ctrl4 = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        liveHttpEngineBuilder: (_, _) => routerOnline,
        nowProvider: () => clock,
      );
      await ctrl4.bootstrap();
      await pumpEventQueue();
      expect(routerOnline.countMatching('xskbcx_cxXsgrkb'), equals(1));
      expect(
        ctrl4.schedule.entries.any((e) => e.name == '更新后的基因编辑技术'),
        isTrue,
      );
      ctrl4.dispose();
    });

    test('Worker mode: zero-network cold restart, bypassCache on manual refresh, enrollment invalidation, and clearLocalAcademicCache', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final clock = DateTime(2026, 11, 15, 10, 0);
      final router = _InstrumentedQustRouter(qustFixtures)
        ..selectionOpen = true;

      const workerUrl = 'https://session.example.workers.dev';
      const apiKey = 'cl_worker_lazy_test_key';
      final workerRequests = <String>[];
      final proxyPayloads = <Map<String, Object?>>[];
      final proxyOuterHeaders = <Map<String, String>>[];

      MockClient buildWorkerMock() => MockClient((req) async {
            workerRequests.add('${req.method} ${req.url.path}');
            if (req.url.path == '/v1/session') {
              return http.Response.bytes(
                utf8.encode(
                  jsonEncode(<String, Object?>{
                    'ok': true,
                    'authenticated': true,
                    'systemId': 'zf',
                    'baseUrl': 'https://jwglxt.qust.edu.cn/jwglxt',
                    'casBaseUrl': '',
                    'username': '2024000001',
                    'identity': const <String, String>{
                      'name': '测试同学',
                      'studentId': '2024000001',
                      'department': '示例工程学院',
                      'className': '示例241',
                    },
                  }),
                ),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json; charset=utf-8',
                },
              );
            }
            if ((req.url.path == '/v1/proxy' || req.url.path == '/v1/selection') &&
                req.method == 'POST') {
              final payload = jsonDecode(req.body) as Map<String, Object?>;
              if (req.url.path == '/v1/selection') expect(payload['confirmed'], isTrue);
              proxyPayloads.add(payload);
              proxyOuterHeaders.add(Map<String, String>.from(req.headers));
              final targetUrl = payload['url'] as String;
              final methodStr =
                  (payload['method'] as String? ?? 'GET').toUpperCase();
              final bodyB64 = payload['bodyBase64'] as String?;
              final inner = await router.execute(
                HttpRequest(
                  method:
                      methodStr == 'POST' ? HttpMethod.post : HttpMethod.get,
                  url: targetUrl,
                  body: bodyB64 != null && bodyB64.isNotEmpty
                      ? base64Decode(bodyB64)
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

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        workerHttpClient: buildWorkerMock(),
        nowProvider: () => clock,
      );
      await ctrl.bootstrap();

      // 1) Connect on Settings: ONLY GET /v1/session, 0 proxy calls, 0 /v1/tasks calls
      ctrl.openSettings();
      final connected = await ctrl.loginWithWorkerApiKey(
        workerUrl: workerUrl,
        apiKey: apiKey,
      );
      expect(connected, isTrue);
      await pumpEventQueue();
      expect(workerRequests, equals(const <String>['GET /v1/session']));
      expect(proxyPayloads, isEmpty);

      // 2) Visit Schedule (Tab 1): normal proxy loads do NOT set bypassCache
      ctrl.selectTab(1);
      await pumpEventQueue();
      expect(ctrl.schedule.entries, isNotEmpty);
      expect(proxyPayloads, isNotEmpty);
      expect(
        proxyPayloads.every((p) => p['bypassCache'] != true),
        isTrue,
      );

      // 3) Manual forceRefresh bypasses session catalog memory cache + local disk cache + Worker proxy cache
      final beforeForce = proxyPayloads.length;
      router.initMenuHtmlOverride = qustFixtures['qust-init-menu-v9.html']!
          .replaceFirst('value="11"', 'value="12"');
      final updatedScheduleMap = jsonDecode(
        qustFixtures['qust-timetable-2026-1.json']!,
      ) as Map<String, dynamic>;
      final updatedKbList = List<Map<String, dynamic>>.from(
        (updatedScheduleMap['kbList'] as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map<dynamic, dynamic>)),
      );
      updatedKbList.first['kcmc'] = '手动刷新最新课表';
      updatedScheduleMap['kbList'] = updatedKbList;
      router.scheduleJsonOverride = jsonEncode(updatedScheduleMap);

      await ctrl.loadSchedule(forceRefresh: true);
      final forcePayloads = proxyPayloads.sublist(beforeForce);
      final forceHeaders = proxyOuterHeaders.sublist(beforeForce);
      expect(forcePayloads.length, greaterThanOrEqualTo(2));
      expect(forcePayloads.every((p) => p['bypassCache'] == true), isTrue);
      expect(
        forceHeaders.every(
          (h) => (h['X-CourseLens-Cache'] ?? h['x-courselens-cache']) == 'bypass',
        ),
        isTrue,
      );
      expect(
        forcePayloads.any(
          (p) => (p['url'] as String).contains('index_initMenu.html'),
        ),
        isTrue,
        reason: 'Manual schedule refresh must bypass in-memory zfHomeMetadata and re-fetch catalog',
      );
      expect(
        forcePayloads.any(
          (p) => (p['url'] as String).contains('xskbcx_cxXsgrkb.html'),
        ),
        isTrue,
      );
      expect(ctrl.actualCurrentWeek, equals(12));
      expect(
        ctrl.schedule.entries.any((e) => e.name == '手动刷新最新课表'),
        isTrue,
      );

      // 3b) Manual bell schedule sync also bypasses Worker 24h static cache
      final beforeBell = proxyPayloads.length;
      await ctrl.syncCampusBellSchedule('1');
      final bellPayloads = proxyPayloads.sublist(beforeBell);
      final bellHeaders = proxyOuterHeaders.sublist(beforeBell);
      expect(bellPayloads, hasLength(1));
      expect(bellPayloads.first['bypassCache'], isTrue);
      expect(
        bellHeaders.first['X-CourseLens-Cache'] ??
            bellHeaders.first['x-courselens-cache'],
        equals('bypass'),
      );
      expect(
        (bellPayloads.first['url'] as String).contains('xskbcx_cxRjc.html'),
        isTrue,
      );

      // 4) Cold restart Worker session with fresh cache: ZERO network calls (not even /v1/session!)
      ctrl.dispose();
      workerRequests.clear();
      proxyPayloads.clear();
      proxyOuterHeaders.clear();
      final ctrlCold = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
        workerHttpClient: buildWorkerMock(),
        nowProvider: () => clock,
      );
      await ctrlCold.bootstrap();
      await pumpEventQueue();
      expect(ctrlCold.isDemoMode, isFalse);
      expect(ctrlCold.isWorkerSessionActive, isTrue);
      expect(ctrlCold.schedule.entries, isNotEmpty);
      expect(workerRequests, isEmpty);
      expect(proxyPayloads, isEmpty);

      // 5) Confirmed course selection invalidates local schedule cache
      ctrlCold.selectTab(0);
      await pumpEventQueue();
      expect(ctrlCold.courseOffers, isNotEmpty);
      final offer = ctrlCold.courseOffers.first;
      final sections = await ctrlCold.loadSectionsForCourse(offer.id);
      expect(sections, isNotEmpty);
      final outcome = await ctrlCold.selectCourseConfirmed(
        offer,
        sections.first,
      );
      expect(outcome.isSuccess, isTrue);
      expect(ctrlCold.hasLoadedSchedule, isFalse);
      final cacheInspector = AcademicCacheStore(prefs, nowProvider: () => clock);
      expect(
        cacheInspector.readSchedule('qust::2024000001', '2026-2027-1'),
        isNull,
      );
      expect(
        cacheInspector.readEnrolledCourses('qust::2024000001', '2026-2027-1'),
        isNotNull,
      );

      // 6) clearLocalAcademicCache removes cached entries without touching savedSessions or customCourses
      await ctrlCold.upsertCustomCourse(
        const CustomCourseItem(
          id: 'custom-1',
          name: '自习',
          day: 1,
          startPeriod: 1,
          endPeriod: 2,
          weeksText: '1-16周',
        ),
      );
      final cleared = await ctrlCold.clearLocalAcademicCache();
      expect(cleared, greaterThan(0));
      expect(ctrlCold.localCacheStats.entryCount, equals(0));
      expect(ctrlCold.savedSessions, isNotEmpty);
      expect(ctrlCold.customCourses, hasLength(1));
      ctrlCold.dispose();
    });

    test('Direct mode: manual schedule refresh bypasses in-memory zfHomeMetadata and local disk cache while term switch still hits fresh cache', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await PreferencesStore.open();
      final secureStore = InMemorySecureStore();
      final router = _InstrumentedQustRouter(qustFixtures);
      final clock = DateTime(2026, 11, 15, 10, 0);

      final ctrl = AppController(
        preferences: prefs,
        secureStore: secureStore,
        notifications: _NoopNotificationService(),
        residency: _NoopResidencyService(),
        assetBundle: _InMemoryAssetBundle(rawAssetBytes),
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
      expect(ctrl.actualCurrentWeek, equals(11));
      final initMenuBefore = router.countMatching('index_initMenu.html');
      final scheduleBefore = router.countMatching('xskbcx_cxXsgrkb.html');

      // Update upstream menu (week 11 -> 13) and timetable
      router.initMenuHtmlOverride = qustFixtures['qust-init-menu-v9.html']!
          .replaceFirst('value="11"', 'value="13"');
      final updatedScheduleMap = jsonDecode(
        qustFixtures['qust-timetable-2026-1.json']!,
      ) as Map<String, dynamic>;
      final updatedKbList = List<Map<String, dynamic>>.from(
        (updatedScheduleMap['kbList'] as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map<dynamic, dynamic>)),
      );
      updatedKbList.first['kcmc'] = '直连手动刷新最新课表';
      updatedScheduleMap['kbList'] = updatedKbList;
      router.scheduleJsonOverride = jsonEncode(updatedScheduleMap);

      await ctrl.loadSchedule(forceRefresh: true);
      expect(
        router.countMatching('index_initMenu.html'),
        equals(initMenuBefore + 1),
      );
      expect(
        router.countMatching('xskbcx_cxXsgrkb.html'),
        equals(scheduleBefore + 1),
      );
      expect(ctrl.actualCurrentWeek, equals(13));
      expect(
        ctrl.schedule.entries.any((e) => e.name == '直连手动刷新最新课表'),
        isTrue,
      );

      // Switching to the same cached term within TTL still uses local cache (0 extra requests)
      final schedCountAfterForce = router.countMatching('xskbcx_cxXsgrkb.html');
      await ctrl.switchScheduleTerm(ctrl.scheduleTermId);
      expect(
        router.countMatching('xskbcx_cxXsgrkb.html'),
        equals(schedCountAfterForce),
      );
    });
  });
}
