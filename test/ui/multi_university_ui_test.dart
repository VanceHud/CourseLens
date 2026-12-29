import 'dart:convert';
import 'dart:io';

import 'package:courselens/core/courselens_core.dart';
import 'package:courselens/data/courselens_data.dart';
import 'package:courselens/main.dart';
import 'package:courselens/ui/core/theme.dart';
import 'package:courselens/ui/shadcn/shadcn.dart';
import 'package:courselens/ui/state/app_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

Map<String, String> _decodeForm(HttpRequest req) {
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

HttpResponse _html(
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

HttpResponse _json(String url, Object payload, {int status = 200}) =>
    HttpResponse(
      status: status,
      headers: const <String, List<String>>{
        'Content-Type': <String>['application/json; charset=utf-8'],
      },
      body: Uint8List.fromList(utf8.encode(jsonEncode(payload))),
      finalUrl: url,
    );

class _GenericUniversityEngine implements HttpEngine {
  _GenericUniversityEngine(this.publicKeyJson, this.loginHtml);

  final String publicKeyJson;
  final String loginHtml;
  int filterIndexCalls = 0;
  final List<Map<String, String>> emptyClassroomForms = <Map<String, String>>[];

  @override
  Future<HttpResponse> execute(HttpRequest request) async {
    final uri = Uri.parse(request.url);
    final path = uri.path;

    if (path.endsWith('/xtgl/login_slogin.html') &&
        request.method == HttpMethod.get) {
      return _html(
        request.url,
        loginHtml,
        setCookies: const <String>['JSESSIONID=DEMO_UNIV_PRE; Path=/jwglxt'],
      );
    }
    if (path.endsWith('/xtgl/login_getPublicKey.html')) {
      return _json(request.url, jsonDecode(publicKeyJson) as Object);
    }
    if (path.endsWith('/xtgl/login_slogin.html') &&
        request.method == HttpMethod.post) {
      return _html(
        request.url,
        '<html><body><input id="sessionUserKey" value="20250088"/>'
        '<h4 class="media-heading">林清远&nbsp;&nbsp;学生</h4></body></html>',
        finalUrl: 'https://jwglxt.demo-univ.edu.cn/jwglxt/xtgl/index_initMenu.html',
        setCookies: const <String>['JSESSIONID=DEMO_UNIV_AUTH; Path=/jwglxt'],
      );
    }
    if (path.endsWith('/xtgl/index_initMenu.html')) {
      return _html(
        request.url,
        '<html><body><input id="sessionUserKey" value="20250088"/>'
        '<h4 class="media-heading">林清远&nbsp;&nbsp;学生</h4></body></html>',
      );
    }
    if (path.endsWith('/xtgl/index_cxYhxxIndex.html')) {
      return _html(
        request.url,
        '<html><body><h4 class="media-heading">林清远&nbsp;&nbsp;学生</h4>'
        '<p>计算机学院 软工251</p></body></html>',
      );
    }
    if (path.endsWith('/kbcx/xskbcx_cxXskbcxIndex.html')) {
      return _html(
        request.url,
        '<html><body><select id="xnm"><option value="2026" selected>2026-2027</option></select>'
        '<select id="xqm"><option value="3" selected>1</option></select></body></html>',
      );
    }
    if (path.endsWith('/kbcx/xskbcx_cxXsgrkb.html')) {
      return _json(request.url, <String, Object?>{
        'xsxx': <String, String>{
          'XM': '林清远',
          'XH': '20250088',
          'JGMC': '计算机学院',
          'BJMC': '软工251',
        },
        'kbList': <Map<String, Object?>>[
          <String, Object?>{
            'kch_id': 'SE101',
            'kcmc': '软件工程导论',
            'xm': '陈教授',
            'cdmc': '明理楼301',
            'xqmc': '南校区',
            'xqj': '1',
            'jcs': '1-2',
            'zcd': '1-16周',
            'xf': '3.0',
          },
        ],
        'sjkList': const <Object?>[],
      });
    }
    if (path.endsWith('/cjcx/cjcx_cxDgXscj.html') ||
        path.endsWith('/cjcx/cjcx_cxXsgrcj.html')) {
      return _json(request.url, const <String, Object?>{'items': <Object?>[]});
    }
    if (path.endsWith('/kwgl/kscx_cxXsksxxIndex.html')) {
      return _json(request.url, const <String, Object?>{'items': <Object?>[]});
    }
    if (path.endsWith('/xsxy/xsxyqk_cxXsxyqkIndex.html')) {
      return _html(request.url, '<html><body></body></html>');
    }
    if (path.endsWith('/xsxk/zzxkyzb_cxZzxkYzbIndex.html')) {
      return _html(
        request.url,
        '<html><body><input id="iskxk" value="0"/>当前不在选课时间内</body></html>',
      );
    }
    if (path.endsWith('/xsxxxggl/xsgrxxwh_cxXsgrxx.html') ||
        path.endsWith('/xkgl/common_cxXsxkmd.html') ||
        path.endsWith('/xsxk/zzxkyzb_cxZzxkYzbChoosedDisplay.html')) {
      return _json(request.url, const <String, Object?>{'items': <Object?>[]});
    }
    if (path.endsWith('/cdjy/cdjy_cxKxcdlb.html') &&
        request.method == HttpMethod.get) {
      filterIndexCalls++;
      return _html(
        request.url,
        '''
        <html><body>
          <select id="xqh_id" name="xqh_id">
            <option value="">--请选择校区--</option>
            <option value="S1">南校区</option>
            <option value="N2">北校区</option>
          </select>
          <select id="cdlb_id" name="cdlb_id">
            <option value="">全部类别</option>
            <option value="M1">多媒体阶梯教室</option>
            <option value="M2">智慧研讨室</option>
          </select>
        </body></html>
        ''',
      );
    }
    if (path.endsWith('/cdjy/cdjy_cxKxcdlb.html') &&
        request.method == HttpMethod.post) {
      emptyClassroomForms.add(_decodeForm(request));
      return _json(request.url, const <String, Object?>{
        'items': <Map<String, Object?>>[
          <String, Object?>{
            'cdbh': 'ML-302',
            'cdmc': '明理楼302',
            'xqmc': '南校区',
            'jxlmc': '明理楼',
            'cdlbmc': '多媒体阶梯教室',
            'zws': '120',
            'kszws1': '60',
          },
        ],
      });
    }
    if (path.endsWith('/kbcx/xskbcx_cxRjc.html')) {
      // Simulate a university whose server returns an empty bell schedule list
      return _json(request.url, const <Object?>[]);
    }
    return _html(request.url, '', status: 404);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final assetBundle = _InMemoryAssetBundle(<String, Uint8List>{
    'assets/fixtures/demo.fixtures.json':
        File('assets/fixtures/demo.fixtures.json').readAsBytesSync(),
  });
  final publicKeyJson =
      File('test/fixtures/academic/qust-publickey.json').readAsStringSync();
  final loginHtml =
      File('test/fixtures/academic/qust-login-jwglxt.html').readAsStringSync();

  group('Multi-University Generalization & shadcn/ui Zinc Theme', () {
    test('SchoolPresetRegistry derives generic schoolId/schoolName and isolates built-in school presets', () {
      expect(
        SchoolPresetRegistry.deriveSchoolIdFromUrl(
          'https://jwglxt.sdu.edu.cn/jwglxt',
        ),
        equals('sdu'),
      );
      expect(
        SchoolPresetRegistry.deriveSchoolNameFromUrl(
          'https://jwglxt.sdu.edu.cn/jwglxt',
        ),
        equals('jwglxt.sdu.edu.cn'),
      );
      expect(
        SchoolPresetRegistry.match(
          schoolId: 'sdu',
          url: 'https://jwglxt.sdu.edu.cn/jwglxt',
        ),
        isNull,
      );
      expect(
        SchoolPresetRegistry.match(
          url: 'https://jwglxt.qust.edu.cn/jwglxt',
        )?.id,
        equals('qust_primary'),
      );
      expect(SchoolPresetRegistry.genericTemplates.length, greaterThanOrEqualTo(4));
    });

    testWidgets(
      'Generic non-QUST university login, dynamic classroom filters, school-agnostic bell sync & Zinc tokens',
      (WidgetTester tester) async {
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 960);

        SharedPreferences.setMockInitialValues(<String, Object>{
          'cl.onboarding_completed': true,
          'cl.apple_glass_preference': 'off',
        });
        final prefs = await PreferencesStore.open();
        final engine = _GenericUniversityEngine(publicKeyJson, loginHtml);
        final controller = AppController(
          preferences: prefs,
          secureStore: InMemorySecureStore(),
          notifications: _NoopNotificationService(),
          residency: _NoopResidencyService(),
          assetBundle: assetBundle,
          liveHttpEngineBuilder: (_, _) => engine,
          nowProvider: () => DateTime.utc(2026, 9, 14, 8, 0),
        );
        addTearDown(controller.dispose);
        await controller.bootstrap();

        await tester.pumpWidget(CourseLensApp(controller: controller));
        await tester.pumpAndSettle();

        // 1. Verify unified Quiet Optical Glass light tokens & generic CTA
        final ctx = tester.element(find.byType(Scaffold).first);
        expect(ctx.shad.background, CourseLensColors.light.canvas);
        expect(ctx.shad.foreground, CourseLensColors.light.textPrimary);
        expect(ctx.shad.primary, CourseLensColors.light.brand);
        expect(ctx.clColors.canvas, CourseLensColors.light.canvas);
        expect(find.text('登录教务系统'), findsOneWidget);
        expect(find.textContaining('青科大'), findsNothing);

        // 2. Navigate to Settings — blank generic URL form, zero QUST leak before opening preset dialog
        await tester.tap(find.text('登录教务系统'));
        await tester.pumpAndSettle();
        expect(controller.selectedTabIndex, CourseLensTabs.settings);
        expect(find.textContaining('青岛科技大学'), findsNothing);
        expect(find.text('选择预设模板'), findsOneWidget);

        // 3. Log in to a generic non-QUST university without manually filling schoolId/schoolName
        await tester.enterText(
          find.widgetWithText(TextField, '教务系统根地址'),
          'https://jwglxt.demo-univ.edu.cn/jwglxt',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '学号 / 工号'),
          '20250088',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '登录密码'),
          'secret-demo-123',
        );
        await tester.pump();

        final loginBtn = find.text('直连协议登录');
        await tester.ensureVisible(loginBtn);
        await tester.tap(loginBtn);
        await tester.pumpAndSettle();

        expect(controller.isDemoMode, isFalse);
        expect(controller.schoolId, equals('demo-univ'));
        expect(controller.schoolName, equals('jwglxt.demo-univ.edu.cn'));
        expect(controller.activeSchoolPreset, isNull);
        expect(controller.identity.name, equals('林清远'));

        // 4. Open Courses -> Empty Classrooms -> dynamically loads South/North Campus & custom room types
        controller.selectTab(0);
        await tester.pumpAndSettle();
        await tester.tap(find.text('空教室查询'));
        await tester.pumpAndSettle();

        expect(engine.filterIndexCalls, greaterThanOrEqualTo(1));
        expect(
          controller.effectiveCampuses.map((c) => c.name),
          containsAll(<String>['南校区', '北校区']),
        );
        expect(
          controller.effectiveRoomTypes.map((r) => r.name),
          containsAll(<String>['全部类型', '多媒体阶梯教室', '智慧研讨室']),
        );
        expect(find.text('四方校区'), findsNothing);
        expect(find.text('崂山校区'), findsNothing);

        // Select dynamically parsed 南校区 (S1) and query
        await tester.tap(find.text('查询空闲教室'));
        await tester.pumpAndSettle();
        expect(engine.emptyClassroomForms, isNotEmpty);
        expect(engine.emptyClassroomForms.last['xqh_id'], equals('S1'));
        expect(find.text('明理楼302'), findsOneWidget);

        // 5. Open Schedule Settings -> universal bell presets only, and empty bell sync keeps generic schedule without mentioning QUST
        controller.selectTab(1);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('作息与周数设置'));
        await tester.pumpAndSettle();

        expect(find.text('通用早八 12 节 (08:00)'), findsOneWidget);
        expect(find.text('08:30 起 12 节'), findsOneWidget);
        expect(find.text('早八 11 节紧凑'), findsOneWidget);
        expect(find.textContaining('青科大'), findsNothing);

        final syncedPeriods = await controller.syncCampusBellSchedule('S1');
        expect(syncedPeriods.length, equals(12));
        expect(controller.statusMessage, isNot(contains('青科大')));
        expect(controller.periodTimes.length, equals(12));

        // Close sheet & verify Dark Zinc tokens
        Navigator.of(tester.element(find.text('通用早八 12 节 (08:00)'))).pop();
        await tester.pumpAndSettle();
        await controller.updateThemeMode(ThemeMode.dark);
        await tester.pumpAndSettle();

        final darkCtx = tester.element(find.byType(Scaffold).first);
        expect(darkCtx.shad.background, CourseLensColors.dark.canvas);
        expect(darkCtx.shad.foreground, CourseLensColors.dark.textPrimary);
        expect(darkCtx.shad.card, CourseLensColors.dark.surface);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
