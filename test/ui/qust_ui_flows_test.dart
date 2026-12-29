import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 1x1 透明 PNG 字节，供 Image.memory 渲染验证码图片而无解码异常
final Uint8List _kTinyPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _InMemoryAssetBundle extends AssetBundle {
  _InMemoryAssetBundle(this._assets);

  final Map<String, Uint8List> _assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found in _InMemoryAssetBundle: $key');
    }
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final bytes = _assets[key];
    if (bytes == null) {
      throw FlutterError('Asset not found in _InMemoryAssetBundle: $key');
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

Map<String, String> _decodeFormBody(HttpRequest req) {
  final raw = req.body == null ? '' : utf8.decode(req.body!);
  final out = <String, String>{};
  for (final pair in raw.split('&')) {
    if (pair.isEmpty) continue;
    final eq = pair.indexOf('=');
    if (eq < 0) {
      out[Uri.decodeQueryComponent(pair)] = '';
    } else {
      out[Uri.decodeQueryComponent(pair.substring(0, eq))] =
          Uri.decodeQueryComponent(pair.substring(eq + 1));
    }
  }
  return out;
}

HttpResponse _htmlResp(
  String url,
  String body, {
  int status = 200,
  String? finalUrl,
  List<String> setCookies = const <String>[],
}) =>
    HttpResponse(
      status: status,
      headers: <String, List<String>>{
        'Content-Type': const <String>['text/html; charset=utf-8'],
        if (setCookies.isNotEmpty) 'Set-Cookie': setCookies,
      },
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: finalUrl ?? url,
    );

HttpResponse _jsonResp(
  String url,
  String body, {
  int status = 200,
  List<String> setCookies = const <String>[],
}) =>
    HttpResponse(
      status: status,
      headers: <String, List<String>>{
        'Content-Type': const <String>['application/json; charset=utf-8'],
        if (setCookies.isNotEmpty) 'Set-Cookie': setCookies,
      },
      body: Uint8List.fromList(utf8.encode(body)),
      finalUrl: url,
    );

/// 离线回放真实脱敏青科大夹具的可编程测试引擎（零公网请求）。
class _QustFixtureRouter implements HttpEngine {
  _QustFixtureRouter(this.fixtures);

  final Map<String, String> fixtures;
  final List<HttpRequest> requests = <HttpRequest>[];
  final List<Map<String, String>> classroomForms = <Map<String, String>>[];

  bool requireCaptcha = false;
  String expectedCaptcha = '8848';
  int kaptchaCalls = 0;

  bool selectionOpen = false;
  int failNextDataCallWith901 = 0;
  bool failReloginToo = false;
  int loginPostCount = 0;

  @override
  Future<HttpResponse> execute(HttpRequest req) async {
    requests.add(req);
    final uri = Uri.parse(req.url);

    // 模拟会话过期 HTTP 901（放行登录页与公钥接口以便测试自动重登）
    final isLoginEndpoint = uri.path == '' ||
        uri.path == '/' ||
        uri.path.contains('login_slogin') ||
        uri.path.contains('login_getPublicKey') ||
        uri.path.contains('kaptcha');
    if (!isLoginEndpoint && failNextDataCallWith901 > 0) {
      failNextDataCallWith901--;
      return _htmlResp(req.url, '', status: 901);
    }

    if (uri.path == '' || uri.path == '/') {
      return _htmlResp(
        req.url,
        fixtures['qust-root-meta-refresh.html']!,
        setCookies: const <String>[
          'JSESSIONID=ROOT_UNAUTH; Path=/; HttpOnly',
        ],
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
      if (requireCaptcha) {
        return _htmlResp(
          req.url,
          '''
          <html><body>
            <input type="hidden" id="mmsfjm" value="1">
            <input type="hidden" id="dlsfbxyzm" value="1">
            <form action="/jwglxt/xtgl/login_slogin.html" method="post">
              <input type="hidden" id="csrftoken" name="csrftoken" value="t1,t2">
              <input type="text" name="yhm">
              <input type="password" name="mm">
              <div id="yzmDiv"><input type="text" name="yzm"><img id="yzmPic" src="/jwglxt/kaptcha"></div>
            </form>
          </body></html>
          ''',
          setCookies: const <String>[
            'JSESSIONID=JW_PRELOGIN; Path=/jwglxt; HttpOnly',
          ],
        );
      }
      return _htmlResp(
        req.url,
        fixtures['qust-login-jwglxt.html']!,
        setCookies: const <String>[
          'JSESSIONID=JW_PRELOGIN; Path=/jwglxt; HttpOnly',
        ],
      );
    }

    if (uri.path == '/jwglxt/kaptcha') {
      kaptchaCalls++;
      return HttpResponse(
        status: 200,
        headers: const <String, List<String>>{
          'Content-Type': <String>['image/png'],
          'Set-Cookie': <String>['KAPTCHA_KEY=K1; Path=/jwglxt'],
        },
        body: _kTinyPngBytes,
        finalUrl: req.url,
      );
    }

    if (uri.path == '/jwglxt/xtgl/login_getPublicKey.html') {
      return _jsonResp(req.url, fixtures['qust-publickey.json']!);
    }

    if (uri.path == '/jwglxt/xtgl/login_slogin.html' &&
        req.method == HttpMethod.post) {
      loginPostCount++;
      if (failReloginToo) {
        return _htmlResp(req.url, fixtures['qust-login-failed.html']!);
      }
      final form = _decodeFormBody(req);
      if (requireCaptcha && form['yzm'] != expectedCaptcha) {
        return _htmlResp(
          req.url,
          '<html><body><p id="tips">验证码输入错误！</p>'
          '<form action="/jwglxt/xtgl/login_slogin.html"><input name="yhm"><input name="mm">'
          '<div id="yzmDiv"><input name="yzm"><img id="yzmPic" src="/jwglxt/kaptcha"></div></form></body></html>',
        );
      }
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

    if (uri.path == '/jwglxt/kbcx/xskbcx_cxRjc.html') {
      final form = _decodeFormBody(req);
      final body = form['xqh_id'] == '3'
          ? fixtures['qust-bell-campus3.json']!
          : fixtures['qust-bell-campus1.json']!;
      return _jsonResp(req.url, body);
    }

    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsgrcj.html') {
      return _jsonResp(req.url, fixtures['qust-grades.json']!);
    }

    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsKccjList.html') {
      return _jsonResp(req.url, fixtures['qust-grade-subitems.json']!);
    }

    if (uri.path == '/jwglxt/cjcx/cjcx_cxXsXmcjList.html') {
      return _jsonResp(
        req.url,
        '{"items":[{"xmblmc":"平时(30%)","xmcj":"92"},{"xmblmc":"期末(70%)","xmcj":"85"}]}',
      );
    }

    if (uri.path == '/jwglxt/cjcx/cjcx_cxCjxqGjh.html') {
      return _htmlResp(req.url, fixtures['qust-grade-modal.html']!);
    }

    if (uri.path == '/jwglxt/kwgl/kscx_cxXsksxxIndex.html') {
      // 在真实夹具基础上附加一场 5 天后的待考科目，同时覆盖「还有 5 天」与「已结束」分组
      final parsed =
          jsonDecode(fixtures['qust-exams.json']!) as Map<String, Object?>;
      final rawItems = List<Object?>.from(parsed['items'] as List<Object?>);
      rawItems.add(<String, Object?>{
        'xnm': '2026',
        'xqm': '3',
        'xqmmc': '1',
        'kch': 'D219031900',
        'kcmc': '*基因编辑技术',
        'ksmc': '2026-2027-1课程考核',
        'kssj': '2026-11-20(14:00-16:00)',
        'xqmc': '四方校区',
        'cdmc': '群芳楼B208',
        'zwh': '18',
        'ksfs': '闭卷',
        'xf': '2.0',
        'jsxx': '120088/张云教授',
      });
      rawItems.add(<String, Object?>{
        'xnm': '2024',
        'xqm': '12',
        'xqmmc': '2',
        'kch': 'D201010130',
        'kcmc': '化工原理C(旧补考归档)',
        'ksmc': '2024-2025-2补考',
        'kssj': '未放开不可查',
        'cdxqmc': '未放开不可查',
        'cdmc': '未放开不可查',
        'zwh': '未放开不可查',
        'ksfs': '闭卷',
        'xf': '2.0',
      });
      return _jsonResp(req.url, jsonEncode(<String, Object?>{'items': rawItems}));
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
      classroomForms.add(_decodeFormBody(req));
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

    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html') {
      return _jsonResp(req.url, '[]');
    }

    if (uri.path == '/jwglxt/xsxk/zzxkyzb_cxZzxkYzbPartDisplay.html') {
      return _jsonResp(
        req.url,
        jsonEncode(<String, Object>{
          'tmpList': <Map<String, String>>[
            <String, String>{
              'kch_id': 'QBIO301',
              'kcmc': '示例工程实验',
              'xf': '2.5',
            },
          ],
        }),
      );
    }

    if (uri.path == '/jwglxt/ logout' || uri.path.contains('logout')) {
      return _htmlResp(req.url, 'logged out');
    }

    return _htmlResp(req.url, 'Not Found: ${req.url}', status: 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> qustFixtures;
  late Map<String, Uint8List> rawAssetBytes;

  // 固定参考时间：2026-11-15（周日，2026-2027-1 学期第 11 周最后一天）
  final fixedNow = DateTime(2026, 11, 15, 14, 0);

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  setUpAll(() {
    const names = <String>[
      'qust-bell-campus1.json',
      'qust-bell-campus3.json',
      'qust-empty-classrooms.json',
      'qust-enrolled-courses.json',
      'qust-exams.json',
      'qust-grade-modal.html',
      'qust-grade-subitems.json',
      'qust-grades.json',
      'qust-init-menu-v9.html',
      'qust-login-failed.html',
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
      'assets/fixtures/qust-native.fixtures.json':
          File('assets/fixtures/qust-native.fixtures.json').readAsBytesSync(),
    };
  });

  Future<(AppController, _QustFixtureRouter, PreferencesStore)>
      createTestHarness({
    RelayProbeFn? relayProber,
    http.Client? Function(_QustFixtureRouter router)? workerClientBuilder,
    IcsExporterFn? icsExporter,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'cl.onboarding_completed': true,
      'cl.apple_glass_preference': 'off',
    });
    final prefs = await PreferencesStore.open();
    final router = _QustFixtureRouter(qustFixtures);
    final controller = AppController(
      preferences: prefs,
      secureStore: InMemorySecureStore(),
      notifications: _NoopNotificationService(),
      residency: _NoopResidencyService(),
      assetBundle: _InMemoryAssetBundle(rawAssetBytes),
      liveHttpEngineBuilder: (_, _) => router,
      relayProber: relayProber ??
          (url) async => RelayHealthStatus(
                ok: true,
                endpoint: '$url/health',
                statusCode: 200,
                latencyMs: 18,
                service: 'courselens-relay',
                message: '中继在线 (200)',
              ),
      workerHttpClient: workerClientBuilder?.call(router),
      icsExporter: icsExporter ??
          ({required icsContent, required suggestedFileName}) async =>
              '/mock/$suggestedFileName',
      nowProvider: () => fixedNow,
      grabCourseEnabled: grabCourseEnabled,
    );
    await controller.bootstrap();
    return (controller, router, prefs);
  }

  testWidgets(
    '1. 演示 -> 青科大实连零污染切换、2026-2027-1 校历第 11 周自动对齐、顶栏身份/CTA 与演示模式已保存账号管理',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 900);

      final (controller, _, prefs) = await createTestHarness();
      addTearDown(controller.dispose);

      // 演示模式绝不污染持久化 selectedTerm
      expect(controller.isDemoMode, isTrue);
      expect(prefs.selectedTerm, isNull);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 演示模式顶栏展示「登录教务系统」通用一键跳转 CTA（不绑定特定高校）
      expect(find.text('登录教务系统'), findsOneWidget);
      expect(find.text('登录青科大教务'), findsNothing);
      await tester.tap(find.text('登录教务系统'));
      await tester.pumpAndSettle();
      expect(controller.selectedTabIndex, CourseLensTabs.settings);

      // 默认选中「正方原生直连 (jwglxt)」，隐藏 CAS 地址框；未填学号密码时登录按钮禁用
      expect(find.textContaining('CAS 统一认证地址'), findsNothing);
      final loginBtnFinder =
          find.ancestor(
            of: find.text('直连协议登录'),
            matching: find.bySubtype<ButtonStyleButton>(),
          );
      expect(
        tester.widget<ButtonStyleButton>(loginBtnFinder).onPressed,
        isNull,
      );

      // 通过通用预设模板弹窗选择内置示例高校（青岛科技大学 · 主节点）并输入学号密码登录
      await tester.tap(find.text('选择预设模板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('青岛科技大学 · 主节点'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '学号 / 工号'),
        '2024000001',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '登录密码'),
        'qust-pass-123',
      );
      await tester.pump();
      expect(
        tester.widget<ButtonStyleButton>(loginBtnFinder).onPressed,
        isNotNull,
      );

      await tester.ensureVisible(loginBtnFinder);
      await tester.tap(loginBtnFinder);
      await tester.pumpAndSettle();

      // 1) 在设置页登录成功后仅完成认证（零多余业务请求，未切至课表/学业/课程页不提前拉取）
      expect(controller.isDemoMode, isFalse);
      expect(
        controller.activeAcademicBaseUrl,
        'https://jwglxt.qust.edu.cn/jwglxt',
      );
      expect(controller.hasLoadedSchedule, isFalse);
      expect(controller.hasLoadedGrades, isFalse);
      expect(controller.hasLoadedExams, isFalse);
      expect(controller.hasLoadedCourseCatalog, isFalse);
      expect(controller.hasLoadedEnrolledCourses, isFalse);
      expect(controller.courseOffers, isEmpty);
      expect(controller.selectedCourses, isEmpty);

      // 2) 切至课表页按需拉取校历与课表：精准落入 2026-2027-1、开学日 2026-08-31、第 11 周与完整学籍身份
      controller.selectTab(1);
      await tester.pumpAndSettle();
      expect(controller.hasLoadedSchedule, isTrue);
      expect(controller.scheduleTermId, '2026-2027-1');
      expect(controller.semesterStart, SemesterStart(2026, 8, 31));
      expect(controller.actualCurrentWeek, 11);
      expect(controller.currentWeek, 11);
      expect(controller.practicalCourses.length, 5);
      expect(
        find.text('测试同学 · 2024000001 · 示例工程学院 / 示例241'),
        findsOneWidget,
      );

      // 3) 切至课程页按需加载自主选课状态与已选名单
      controller.selectTab(0);
      await tester.pumpAndSettle();
      expect(controller.selectionRoundClosed, isTrue);
      expect(controller.courseOffers, isEmpty);
      expect(controller.selectedCourses, isEmpty);
      controller.setCoursesSubViewIndex(1);
      await tester.pumpAndSettle();
      expect(controller.enrolledCourses, isNotEmpty);

      // 切回演示模式后，_liveSecureStore 中已保存的青科大账号依然可见且可彻底删除
      await controller.startDemoMode();
      await tester.pumpAndSettle();
      expect(controller.isDemoMode, isTrue);
      expect(
        controller.savedSessions.any(
          (s) => s.schoolId == 'qust' && s.accountKey == '2024000001',
        ),
        isTrue,
      );

      await controller.removeSavedSession(controller.savedSessions.first);
      await tester.pumpAndSettle();
      expect(controller.savedSessions, isEmpty);
    },
  );

  testWidgets(
    '2. 设置页协议切换、验证码点击刷新、行内错误横幅、浏览器无学号接管重命名与中继连通性探测',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 1000);

      var probedRelayUrl = '';
      final (controller, router, _) = await createTestHarness(
        relayProber: (url) async {
          probedRelayUrl = url;
          return RelayHealthStatus(
            ok: true,
            endpoint: '$url/health',
            statusCode: 200,
            latencyMs: 24,
            service: 'courselens-relay',
            message: '中继在线 (HTTP 200 · 24ms)',
          );
        },
      );
      addTearDown(controller.dispose);

      controller.openSettings();
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 切换至 CAS 模式时显示 CAS 地址框，切回正方原生直连时隐藏并忽略 CAS 地址
      await tester.tap(find.text('CAS 统一认证'));
      await tester.pumpAndSettle();
      expect(find.textContaining('CAS 统一认证地址'), findsOneWidget);

      await tester.tap(find.text('正方原生直连 (jwglxt)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('CAS 统一认证地址'), findsNothing);

      // 开启服务端动态验证码挑战
      router.requireCaptcha = true;
      router.expectedCaptcha = '9527';

      await tester.tap(find.text('选择预设模板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('青岛科技大学 · 备用节点'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '学号 / 工号'),
        '2024000001',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '登录密码'),
        'qust-pass-123',
      );
      await tester.pump();

      final loginBtn = find.text('直连协议登录');
      await tester.ensureVisible(loginBtn);
      await tester.tap(loginBtn);
      await tester.pumpAndSettle();

      // 首次请求触发 CAPTCHA_REQUIRED，展示行内提示与验证码图片
      expect(controller.pendingCaptcha, isNotNull);
      expect(router.kaptchaCalls, 1);
      expect(find.text('请输入图片验证码'), findsOneWidget);

      // 点击刷新验证码按钮重新获取图片并清空输入
      await tester.enterText(
        find.widgetWithText(TextField, '请输入图片验证码'),
        '0000',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('换一张验证码'));
      await tester.pumpAndSettle();
      expect(router.kaptchaCalls, 2);

      // 填入正确验证码完成登录
      await tester.enterText(
        find.widgetWithText(TextField, '请输入图片验证码'),
        '9527',
      );
      await tester.pump();
      await tester.ensureVisible(loginBtn);
      await tester.tap(loginBtn);
      await tester.pumpAndSettle();
      expect(controller.isDemoMode, isFalse);

      // 测试修改中继地址后直接点击「测试中继连通性」自动持久化至 relayBaseUrl
      final relayField = find.widgetWithText(TextField, '中继服务地址');
      await tester.ensureVisible(relayField);
      await tester.enterText(relayField, 'http://127.0.0.1:18787');
      await tester.pump();
      final probeBtn = find.text('测试中继连通性');
      await tester.ensureVisible(probeBtn);
      await tester.tap(probeBtn);
      await tester.pumpAndSettle();
      expect(probedRelayUrl, 'http://127.0.0.1:18787');
      expect(controller.relayBaseUrl, 'http://127.0.0.1:18787');
      expect(find.textContaining('中继在线'), findsWidgets);

      // 测试浏览器接管：未预填学号且使用裸域名时，自动提取示例学号 2024000001 并升级 /jwglxt
      await controller.startDemoMode();
      final adopted = await controller.adoptBrowserCapture(
        profile: AccountProfile.qustTemplate.copyWith(
          accountKey: '',
          academicBaseUrl: 'https://jwglxt.qust.edu.cn/',
        ),
        capture: const BrowserLoginCapture(
          finalUrl:
              'https://jwglxt.qust.edu.cn/jwglxt/xtgl/index_initMenu.html',
          cookies: <StoredCookie>[
            StoredCookie(
              name: 'JSESSIONID',
              value: 'BROWSER_COOKIE',
              domain: 'jwglxt.qust.edu.cn',
              path: '/jwglxt',
              secure: true,
            ),
          ],
        ),
      );
      expect(adopted, isTrue);
      expect(controller.accountKey, '2024000001');
      expect(
        controller.activeAcademicBaseUrl,
        'https://jwglxt.qust.edu.cn/jwglxt',
      );
      expect(controller.profiles.first.accountKey, '2024000001');
      expect(
        controller.profiles.first.academicBaseUrl,
        'https://jwglxt.qust.edu.cn/jwglxt',
      );
    },
  );

  testWidgets(
    '3. 课表页日期/今日高亮、回到本周、非本周课程开关、实践课 sjkList、详情弹窗、11 节作息同步与 .ics 导出预检',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 960);

      String? exportedFileName;
      String? exportedIcsBody;
      final (controller, _, _) = await createTestHarness(
        icsExporter: ({required icsContent, required suggestedFileName}) async {
          exportedIcsBody = icsContent;
          exportedFileName = suggestedFileName;
          return '/tmp/$suggestedFileName';
        },
      );
      addTearDown(controller.dispose);

      final loggedIn = await controller.loginWithCredentials(
        profile: AccountProfile.qustTemplate,
        username: '2024000001',
        password: 'pw',
      );
      expect(loggedIn, isTrue);
      // 青科大登录自动挂载 11 节校区标准作息（第 5 节 13:30 上课）
      expect(controller.periodTimes.length, 11);
      expect(controller.periodTimes[4].start, '13:30');
      controller.selectTab(1);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 验证第 11 周（2026-11-09 ~ 2026-11-15）左上角 11月、表头日期、今日高亮
      expect(find.text('11月'), findsOneWidget);
      expect(find.text('8月'), findsNothing);
      expect(find.text('第 11 / 20 周'), findsOneWidget);
      expect(find.text('11/09'), findsOneWidget);
      expect(find.text('周日·今日'), findsOneWidget);
      expect(find.text('11/15'), findsOneWidget);

      // 翻到第 12 周后出现「本周」回到本周按钮（tooltip 含第11周），点击一键归位
      await tester.tap(find.byTooltip('下一周'));
      await tester.pumpAndSettle();
      expect(controller.currentWeek, 12);
      expect(find.byTooltip('回到本周 (第11周)'), findsOneWidget);

      await tester.tap(find.byTooltip('回到本周 (第11周)'));
      await tester.pumpAndSettle();
      expect(controller.currentWeek, 11);

      // 开启「显示非本周课程」开关，零溢出渲染
      await tester.tap(find.text('显示非本周课程'));
      await tester.pumpAndSettle();
      expect(controller.showNonCurrentWeekCourses, isTrue);
      expect(tester.takeException(), isNull);

      // 点击网格中的「*基因编辑技术」查看丰富课程详情弹窗
      final geneFinder = find.text('*基因编辑技术').first;
      await tester.ensureVisible(geneFinder);
      await tester.tap(geneFinder);
      await tester.pumpAndSettle();
      expect(find.text('D219031900'), findsOneWidget);
      expect(find.text('专选(必选)'), findsOneWidget);
      expect(find.textContaining('四方校区'), findsWidgets);
      expect(find.textContaining('四方校区 · 四方校区'), findsNothing);
      Navigator.of(tester.element(find.text('D219031900'))).pop();
      await tester.pumpAndSettle();

      // 滚动至底部验证「实践与未排时间课程」卡片（劳动实践、有机化学B [重修]、认识实习）
      await tester.scrollUntilVisible(
        find.text('实践与未排时间课程（5）'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('实践与未排时间课程（5）'), findsOneWidget);
      expect(find.text('劳动实践'), findsOneWidget);
      expect(find.text('有机化学B'), findsOneWidget);
      expect(find.text('认识实习(无排课时间)'), findsOneWidget);
      expect(find.text('重修'), findsWidgets);

      // 打开作息设置弹窗，一键从教务同步青科大 11 节作息，并验证自定义课程支持第 11 节
      await tester.tap(find.byTooltip('作息与周数设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从教务同步作息'));
      await tester.pumpAndSettle();
      expect(controller.periodTimes.length, 11);
      expect(controller.periodTimes.first.start, '08:00');
      expect(controller.periodTimes.last.end, '20:35');
      Navigator.of(tester.element(find.text('学期与作息时间设置'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('添加自定义课'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 节起'), findsWidgets);
      Navigator.of(tester.element(find.text('添加自定义课程'))).pop();
      await tester.pumpAndSettle();

      // 点击导出日历 (.ics)，弹出包含 2026-2027-1 与 2026-08-31 的预检确认框
      await tester.tap(find.byTooltip('导出 .ics 日历'));
      await tester.pumpAndSettle();
      expect(find.text('确认导出 .ics 日历文件'), findsOneWidget);
      expect(find.text('2026-08-31'), findsOneWidget);
      await tester.tap(find.text('确认导出 .ics'));
      await tester.pumpAndSettle();
      expect(exportedFileName, 'courselens_2026-2027-1.ics');
      expect(exportedIcsBody, contains('BEGIN:VCALENDAR'));
    },
  );

  testWidgets(
    '4. 学业中心三视图：成绩单（并集学期/加权均分/补考 1.00 封顶/分项明细）、考试安排（倒计时/座位待定）与学业进度（3.42/培养方案树）',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 960);

      final (controller, _, _) = await createTestHarness();
      addTearDown(controller.dispose);

      await controller.loginWithCredentials(
        profile: AccountProfile.qustTemplate,
        username: '2024000001',
        password: 'pw',
      );
      controller.selectTab(CourseLensTabs.academic);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 1) 成绩单：学期筛选包含当前学期 2026-2027-1，统计卡片展示加权平均分与必修绩点
      expect(find.text('2026-2027-1'), findsWidgets);
      expect(find.text('加权平均分'), findsOneWidget);
      expect(find.text('必修绩点'), findsOneWidget);
      expect(find.text('补考绩点封顶 1.00'), findsWidgets);

      // 通过搜索栏定位并展开「化工原理C」初修记录，核对平时/期末分项明细展示
      final gradeSearchField = find.widgetWithText(
        TextField,
        '搜索课程名称 / 课程号 / 任课教师 / 课程性质',
      );
      await tester.enterText(gradeSearchField, '化工原理C');
      await tester.pumpAndSettle();

      final chemInitialKey = AppController.gradeEntryKey(
        controller.gradeReport.grades.firstWhere(
          (g) => g.courseCode == 'D201010130' && g.examNature == '正常考试',
        ),
      );
      final chemRow = find.byKey(ValueKey<String>('grade-row-$chemInitialKey'));
      await Scrollable.ensureVisible(
        tester.element(chemRow),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(chemRow);
      await tester.pumpAndSettle();
      expect(find.textContaining('作业(50%)：88.1'), findsOneWidget);

      // 切换搜索至无预载分项的课程，验证按需点击「查询平时/期末分项明细」可动态回填
      final noSubEntry = controller.gradeReport.grades.firstWhere(
        (g) => g.subItems.isEmpty,
      );
      await tester.enterText(gradeSearchField, noSubEntry.courseCode);
      await tester.pumpAndSettle();
      final noSubKey = AppController.gradeEntryKey(noSubEntry);
      final noSubFinder = find.byKey(ValueKey<String>('grade-row-$noSubKey'));
      await Scrollable.ensureVisible(
        tester.element(noSubFinder),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(noSubFinder);
      await tester.pumpAndSettle();
      final fetchSubBtn = find.text('查询平时/期末分项明细');
      await Scrollable.ensureVisible(
        tester.element(fetchSubBtn),
        alignment: 0.4,
      );
      await tester.pumpAndSettle();
      await tester.tap(fetchSubBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('平时(30%)：92'), findsOneWidget);

      // 清空搜索词并滚回顶部切换至「考试安排」
      final gradesScroll = tester.state<ScrollableState>(
        find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      gradesScroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      gradesScroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('考试安排'));
      await tester.pumpAndSettle();
      expect(find.text('即将进行 / 待考安排（1）'), findsOneWidget);
      expect(find.text('还有 5 天'), findsOneWidget);
      expect(find.text('历史归档'), findsWidgets);
      expect(find.text('已结束'), findsWidgets);
      expect(find.text('座位 18'), findsOneWidget);
      expect(find.text('座位待定'), findsWidgets);
      expect(find.textContaining('四方校区'), findsWidgets);

      // 3) 切换至「学业进度」：验证学校官方平均绩点 3.42、主修 100.0 / 160.0 学分与末级模块课程展开
      gradesScroll.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('学业进度'));
      await tester.pumpAndSettle();
      expect(find.text('3.42'), findsOneWidget);
      expect(find.text('100.0 / 160.0 学分'), findsOneWidget);
      expect(find.text('已达标'), findsWidgets);

      final compulsoryNode = find.text('必修').first;
      await Scrollable.ensureVisible(
        tester.element(compulsoryNode),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(compulsoryNode);
      await tester.pumpAndSettle();
      expect(find.textContaining('培养方案课程列表'), findsOneWidget);
      expect(find.text('基础化学原理B1'), findsOneWidget);
      expect(find.textContaining('建议学期 2024-2025-1'), findsWidgets);
    },
  );

  testWidgets(
    '5. 课程页（非选课阶段友好卡片 | 全天候已选名单 | 空教室查询）、窄屏 375px 抢课实连确认/定时编辑与 901 自动重登',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 960);

      final (controller, router, _) =
          await createTestHarness(grabCourseEnabled: true);
      addTearDown(controller.dispose);

      await controller.loginWithCredentials(
        profile: AccountProfile.qustTemplate,
        username: '2024000001',
        password: 'pw',
      );
      controller.selectTab(0);

      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();

      // 1) 自主选课关闭时展示「当前非选课阶段」，绝不误显「未找到匹配课程」或演示课 CS301
      expect(find.text('当前非选课阶段'), findsOneWidget);
      expect(find.text('未找到匹配课程'), findsNothing);
      expect(find.text('编译原理与实践'), findsNothing);

      // 点击快捷按钮跳转至「已选名单」，全天候展示本学期已选/配课列表
      await tester.tap(find.text('查看已选名单'));
      await tester.pumpAndSettle();
      expect(find.text('*基因编辑技术'), findsOneWidget);
      expect(find.text('配课'), findsWidgets);

      // 2) 切换至「空教室查询」：默认第 11 周 + 周日，切换 3-4 节并填写关键字「1教」检索（仅传 cdmc 而不污染 lh 外键）
      await tester.tap(find.text('空教室查询'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '教学楼 / 教室号（可选）'),
        '1教',
      );
      await tester.tap(find.text('3-4节'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查询空闲教室'));
      await tester.pumpAndSettle();

      expect(router.classroomForms, isNotEmpty);
      expect(router.classroomForms.last['zcd'], '1024'); // 2^(11-1)
      expect(router.classroomForms.last['jcd'], '12'); // 2^2 + 2^3
      expect(router.classroomForms.last['cdmc'], '1教');
      expect(router.classroomForms.last['lh'] ?? '', isEmpty);
      expect(find.text('1教204'), findsOneWidget);
      expect(find.text('座位 74 / 考位 37'), findsOneWidget);

      // 3) 会话过期 HTTP 901 自动重登验证：首次 901 自动静默重登成功；重登亦失败时置位 sessionExpired 横幅
      final loginPostsBefore = router.loginPostCount;
      router.failNextDataCallWith901 = 1;
      await controller.loadEnrolledCourses(forceRefresh: true);
      await tester.pumpAndSettle();
      expect(router.loginPostCount, loginPostsBefore + 1);
      expect(controller.sessionExpired, isFalse);

      router.failNextDataCallWith901 = 1;
      router.failReloginToo = true;
      await controller.loadEnrolledCourses(forceRefresh: true);
      await tester.pumpAndSettle();
      expect(controller.sessionExpired, isTrue);
      expect(find.text('去重新登录'), findsOneWidget);
      router.failReloginToo = false;
      controller.clearLastError();

      // 4) 窄屏 <390px (375x812) 下抢课页任务卡片零溢出 + 定时开抢时刻编辑 + 实连二次确认弹窗
      tester.view.physicalSize = const Size(375, 812);
      await controller.enqueueGrab(
        offer: const CourseOffer(
          id: 'QBIO301',
          name: '示例工程实验',
          teacher: '张云教授',
          time: '星期三第3-4节',
          location: '生工楼202',
          credit: '2.5',
          capacity: 40,
          selected: 40,
          scopeId: 'XKKZ_MAJOR',
        ),
        section: const CourseSection(
          id: 'DO_JXB_QBIO301',
          courseId: 'QBIO301',
          name: '合生实验01班',
          teacher: '张云教授',
          capacity: 40,
          selected: 40,
        ),
        mode: GrabMode.SCAVENGE,
      );
      controller.selectTab(CourseLensTabs.grab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 切换模式为「定时开抢…」，选择「+30 分钟」并保存
      final switchModeBtn = find.byTooltip('切换模式');
      await Scrollable.ensureVisible(
        tester.element(switchModeBtn),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(switchModeBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('切换为：定时开抢…'));
      await tester.pumpAndSettle();
      expect(find.text('设置定时开抢时刻'), findsOneWidget);
      await tester.tap(find.text('+30 分钟'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存定时开抢'));
      await tester.pumpAndSettle();
      expect(controller.grabSnapshot.tasks.single.modeName, 'SCHEDULED');
      expect(find.text('修改时间'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 实连模式下点击「单拍推进」必须先弹出二次确认框，点击取消不会误发请求
      final stepBtn = find.text('单拍推进');
      await Scrollable.ensureVisible(
        tester.element(stepBtn),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(stepBtn);
      await tester.pumpAndSettle();
      expect(find.text('确认单拍发起真实选课请求？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(controller.grabLogs.length, 1); // 仅有入队日志，未真正推进
    },
  );

  testWidgets(
    '6. 设置页有状态 Cloudflare Worker API Key 托管登录、宽窄屏零溢出、全量教务拉取、归档恢复与退出清理',
    (WidgetTester tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;

      const workerUrl = 'https://courselens-session.example.workers.dev';
      const validApiKey = 'cl_qust_worker_key_2026';

      final (controller, _, _) = await createTestHarness(
        workerClientBuilder: (router) => MockClient((req) async {
          if (req.url.path == '/health') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'ok': true,
                'service': 'courselens-session-gateway',
                'mode': 'stateful-session',
                'version': 1,
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

          if ((req.headers['authorization'] ?? '') != 'Bearer $validApiKey') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'ok': false,
                'status': 'INVALID_API_KEY',
                'error': 'API Key 校验失败',
              }),
              401,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            );
          }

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
                  'identity': <String, String>{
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

          if (req.url.path == '/v1/proxy' && req.method == 'POST') {
            final payload = jsonDecode(req.body) as Map<String, Object?>;
            final targetUrl = payload['url'] as String;
            final methodStr =
                (payload['method'] as String? ?? 'GET').toUpperCase();
            final bodyB64 = payload['bodyBase64'] as String?;
            final inner = await router.execute(
              HttpRequest(
                method: methodStr == 'POST' ? HttpMethod.post : HttpMethod.get,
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
        }),
      );
      addTearDown(controller.dispose);

      controller.openSettings();

      // 窄屏 390x844 验证三协议模式无溢出渲染
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(CourseLensApp(controller: controller));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Worker API Key 托管'), findsOneWidget);

      // 切回宽屏 1280x960 执行 Worker API Key 托管登录全流程
      tester.view.physicalSize = const Size(1280, 960);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Worker API Key 托管'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '登录密码'), findsNothing);
      expect(
        find.widgetWithText(TextField, '有状态 Worker 网关地址'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextField, 'Worker API Key'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '有状态 Worker 网关地址'),
        workerUrl,
      );
      await tester.pump();

      final probeWorkerBtn = find.text('测试 Worker 网关');
      await tester.ensureVisible(probeWorkerBtn);
      await tester.tap(probeWorkerBtn);
      await tester.pumpAndSettle();
      expect(controller.lastWorkerHealth?.ok, isTrue);

      await tester.enterText(
        find.widgetWithText(TextField, 'Worker API Key'),
        validApiKey,
      );
      await tester.pump();

      final connectBtn = find.text('通过 API Key 连接');
      await tester.ensureVisible(connectBtn);
      await tester.tap(connectBtn);
      await tester.pumpAndSettle();

      expect(controller.isDemoMode, isFalse);
      expect(controller.activeWorkerUrl, equals(workerUrl));
      expect(controller.accountKey, equals('2024000001'));
      expect(controller.hasLoadedSchedule, isFalse);
      expect(controller.hasLoadedGrades, isFalse);
      expect(controller.savedSessions, hasLength(1));
      expect(controller.savedSessions.single.protocol, equals('worker'));
      expect(controller.savedSessions.single.workerUrl, equals(workerUrl));

      // 切至课表与学业页按需加载对应模块
      controller.selectTab(1);
      await tester.pumpAndSettle();
      expect(controller.scheduleTermId, equals('2026-2027-1'));
      expect(controller.schedule.entries, isNotEmpty);

      controller.selectTab(CourseLensTabs.academic);
      await tester.pumpAndSettle();
      expect(controller.gradeReport.grades, isNotEmpty);

      // Redline #1: SharedPreferences 绝不包含明文 API Key
      final rawSharedPrefs = await SharedPreferences.getInstance();
      for (final key in rawSharedPrefs.getKeys()) {
        final val = rawSharedPrefs.get(key)?.toString() ?? '';
        expect(val, isNot(contains(validApiKey)));
      }

      // 切回设置页并退回演示模式，点击「切换」恢复已归档的 Worker 托管会话
      controller.openSettings();
      await tester.pumpAndSettle();
      await controller.startDemoMode();
      await tester.pumpAndSettle();
      expect(controller.isDemoMode, isTrue);

      await tester.drag(find.byType(ListView).first, const Offset(0, 1200));
      await tester.pumpAndSettle();

      final switchBtn = find.text('切换');
      await Scrollable.ensureVisible(
        tester.element(switchBtn),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(switchBtn);
      await tester.pumpAndSettle();
      expect(controller.isDemoMode, isFalse);
      expect(controller.activeWorkerUrl, equals(workerUrl));
      expect(controller.accountKey, equals('2024000001'));

      // 退出当前账号并回到演示模式
      final signOutBtn = find.text('退出当前账号');
      await Scrollable.ensureVisible(
        tester.element(signOutBtn),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(signOutBtn);
      await tester.pumpAndSettle();
      expect(controller.isDemoMode, isTrue);
      expect(controller.activeWorkerUrl, isEmpty);
    },
  );
}

