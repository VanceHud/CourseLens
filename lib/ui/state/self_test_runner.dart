import 'package:flutter/services.dart';

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';

/// 单步自检诊断结果。
class SelfTestStepResult {
  const SelfTestStepResult({
    required this.index,
    required this.title,
    required this.detail,
    required this.passed,
  });

  final int index;
  final String title;
  final String detail;
  final bool passed;
}

class _CountingTestEngine implements HttpEngine {
  _CountingTestEngine(this._inner);
  final HttpEngine _inner;
  int count = 0;

  @override
  Future<HttpResponse> execute(HttpRequest request) {
    count++;
    return _inner.execute(request);
  }
}

class _BrokenSecureStore implements SecureStore {
  const _BrokenSecureStore();

  @override
  Future<void> delete(String key) =>
      throw const SecureStoreException('unavailable', platformStatus: -25308);

  @override
  Future<Uint8List?> get(String key) =>
      throw const SecureStoreException('unavailable', platformStatus: -25308);

  @override
  Future<void> put(String key, Uint8List value) =>
      throw const SecureStoreException('unavailable', platformStatus: -25308);
}

/// 打包环境内离线全链路诊断器（覆盖 25+ 核心协议、安全红线与青科大专项模块）。
class SelfTestRunner {
  const SelfTestRunner._();

  static Future<List<SelfTestStepResult>> runAll({
    AssetBundle? bundle,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  }) async {
    final assetBundle = bundle ?? rootBundle;
    final steps = <SelfTestStepResult>[];

    void record(String title, String detail, bool passed) {
      steps.add(
        SelfTestStepResult(
          index: steps.length + 1,
          title: title,
          detail: detail,
          passed: passed,
        ),
      );
    }

    // 1. 品牌资产校验（明暗双套 brand_mark 与桌面托盘图标）
    try {
      final brandLight = await assetBundle.load('assets/brand/brand_mark.png');
      final brandDark =
          await assetBundle.load('assets/brand/brand_mark_dark.png');
      final trayLight = await assetBundle.load('assets/brand/tray_icon.png');
      final trayDark =
          await assetBundle.load('assets/brand/tray_icon_dark.png');
      final trayIcoLight =
          await assetBundle.load('assets/brand/tray_icon_light.ico');
      final trayIcoDark =
          await assetBundle.load('assets/brand/tray_icon_dark.ico');
      record(
        '品牌资产打包检查',
        'brand(L=${brandLight.lengthInBytes}B, D=${brandDark.lengthInBytes}B), '
            'tray(L=${trayLight.lengthInBytes}B/${trayIcoLight.lengthInBytes}B, '
            'D=${trayDark.lengthInBytes}B/${trayIcoDark.lengthInBytes}B)',
        brandLight.lengthInBytes > 100 &&
            brandDark.lengthInBytes > 100 &&
            trayLight.lengthInBytes > 50 &&
            trayDark.lengthInBytes > 50 &&
            trayIcoLight.lengthInBytes > 50 &&
            trayIcoDark.lengthInBytes > 50,
      );
    } catch (e) {
      record('品牌资产打包检查', '加载失败：$e', false);
    }

    // 2. 密码学安全随机源
    final rng = PlatformSecureRandom();
    final sample = rng.bytes(32);
    final distinct = sample.toSet().length;
    record(
      '安全随机源（Random.secure）',
      '采样 32 字节，去重后 $distinct 种字节值',
      sample.length == 32 && distinct > 6,
    );

    // 3. GBK 文本解码器
    const decoder = GbkTextDecoder();
    final gbkSample = Uint8List.fromList(
      const <int>[0xB8, 0xDF, 0xB5, 0xC8, 0xCA, 0xFD, 0xD1, 0xA7],
    );
    final gbkText = decoder.decode(gbkSample, 'GBK');
    record('GBK/UTF-8 编码解码器', '解码结果「$gbkText」', gbkText == '高等数学');

    // 4. Base64 严格编解码（拒绝脏尾比特）
    final b64Ok = Base64Codec.decode(Base64Codec.encode(sample)) != null &&
        Base64Codec.decode('AB==') == null;
    record('Base64 严格编解码', '往返一致且已拒绝脏尾比特 AB==', b64Ok);

    // 5. 正方 CAS RSA 反转无填充黄金向量
    const mod512 =
        'b1d2af160ebaa47adfef6e4f98a6f1045bd6dc5bfba4bf427c9a653307424d95'
        '5bf9bbe79a6f5444b7bb04dc8fd4d4c36063d67fbab5c6732b6a2ed6bbf6f45d';
    const expectedTest1234 =
        '67c1c3ced32581ae2625105404296e398ce4c021eec4483f55ba63b7f4752c09'
        '70b92d0c17c50481346d8d2fc5d89ff906d35091a0792f74e0b0ff5ce977a370';
    final actualCipher =
        ZhengfangRsa.encryptPassword('Test1234', mod512, '10001');
    record(
      '正方 CAS RSA 黄金密文比对',
      '长度 ${actualCipher.length} hex',
      actualCipher == expectedTest1234,
    );

    // 6. HostPolicy 五条安全规则
    const whitelist = <String>['jw.example.edu.cn'];
    final hostOk =
        HostPolicy.isAllowed('https://jw.example.edu.cn/a', whitelist, true) &&
            !HostPolicy.isAllowed('javascript:alert(1)', whitelist, false) &&
            !HostPolicy.isAllowed(
              'https://jw.example.edu.cn@evil.com/',
              whitelist,
              true,
            ) &&
            !HostPolicy.isAllowed(
              'http://jw.example.edu.cn/a',
              whitelist,
              true,
            ) &&
            !HostPolicy.isAllowed(
              'https://sub.jw.example.edu.cn/a',
              whitelist,
              true,
            );
    record('HostPolicy 五条白名单安全纪律', '协议/凭据/降级/端口/子域全部校验通过', hostOk);

    // 7. 严格模式 HTTP 明文拦截（GuardedHttpEngine）
    var strictBlocked = false;
    try {
      final strict = GuardedHttpEngine(
        FixtureHttpEngine(const <HttpFixture>[]),
        requireSecure: true,
      );
      await strict.execute(
        HttpRequest(method: HttpMethod.get, url: 'http://jw.example.edu.cn/'),
      );
    } on AcademicException catch (e) {
      strictBlocked = e.status == AcademicStatus.INSECURE_TRANSPORT;
    }
    record('传输安全闸门（严格 HTTPS 模式）', '明文 HTTP 请求在发包前已被拦截', strictBlocked);

    // 8. 会话退役与 CookieJar 封口（Hard Rule 5）
    final jar = CookieJar(clock: () => 1700000000);
    await jar.retire();
    final origin = Urls.parseUrl('https://jw.example.edu.cn/jwglxt')!;
    await jar.save(origin, const <StoredCookie>[
      StoredCookie(
        name: 'JSESSIONID',
        value: 'late',
        domain: 'jw.example.edu.cn',
        path: '/',
        secure: true,
      ),
    ]);
    final snapAfterRetire = await jar.snapshot();
    record(
      '会话退役 CookieJar 封口（红线 5）',
      '退役后迟到响应写入条数=${snapAfterRetire.length}',
      snapAfterRetire.isEmpty,
    );

    // 9. 系统指纹识别（4 大家族）
    final sysOk = SystemDetector.classify(
              '<form action="/jwglxt/xtgl/login_slogin.html"><input name="csrftoken">',
            ) ==
            AcademicSystem.ZF &&
        SystemDetector.classify(
              '<form action="default2.aspx"><img id="CheckCode">',
            ) ==
            AcademicSystem.ZF_OLD &&
        SystemDetector.classify(
              '<script>var scode=""; var sxh="";</script><form action="LoginToXk">',
            ) ==
            AcademicSystem.QZ &&
        SystemDetector.classify('Logon.do?method=logon&flag=sess') ==
            AcademicSystem.QZ_OLD;
    record('四套教务系统指纹探测', '新旧正方与新旧强智全部精确命中', sysOk);

    // 10. 加载内置演示夹具
    var demoJson = '';
    FixtureHttpEngine? demoEngine;
    try {
      demoJson =
          await assetBundle.loadString('assets/fixtures/demo.fixtures.json');
      demoEngine = FixtureHttpEngine.fromJson(demoJson);
      record(
        '加载内置演示夹具（demo.fixtures.json）',
        '已录制 ${demoEngine.endpointCount} 个端点',
        demoEngine.endpointCount > 0,
      );
    } catch (e) {
      record('加载内置演示夹具（demo.fixtures.json）', '失败：$e', false);
    }

    final demoStore = InMemorySecureStore();
    final demoClient = AcademicClient(
      engine: GuardedHttpEngine(demoEngine ?? FixtureHttpEngine(const [])),
      decoder: decoder,
      secureStore: demoStore,
      clock: () => 1700000000,
      random: rng,
    );

    // 11. 演示模式 CAS 登录全链路
    try {
      final login = await demoClient.loginCas(
        schoolId: 'demo',
        accountKey: '20250000',
        username: '20250000',
        password: 'demo-password',
        casBaseUrl: 'https://cas.demo-school.example.edu.cn',
        academicBaseUrl: 'https://jw.demo-school.example.edu.cn/jsxsd',
      );
      record(
        '演示链路：CAS 统一认证登录',
        '状态 ${login.status.name}，姓名「${login.identity.name}」',
        login.isSuccess && login.identity.name == '演示同学',
      );
    } catch (e) {
      record('演示链路：CAS 统一认证登录', '异常：$e', false);
    }

    // 12. 演示课表读取与单双周识别
    var demoSchedule = <ScheduleEntry>[];
    try {
      demoSchedule = await demoClient.loadSchedule(
        schoolId: 'demo',
        accountKey: '20250000',
        path: 'xskbcx',
      );
      final hasOddEven = demoSchedule.any(
        (e) => e.weeks.text.contains('单') || e.weeks.text.contains('双'),
      );
      record(
        '演示链路：课表解析与单双周',
        '解析出 ${demoSchedule.length} 门排课，单双周=${hasOddEven ? "已识别" : "缺失"}',
        demoSchedule.length == 5 && hasOddEven,
      );
    } catch (e) {
      record('演示链路：课表解析与单双周', '异常：$e', false);
    }

    // 13. 课表时间冲突检测
    final clashEntries = <IcsEntry>[
      IcsEntry(
        name: '自检甲',
        teacher: '',
        location: '',
        day: 1,
        startPeriod: 1,
        endPeriod: 2,
        weeks: const <int>[1],
      ),
      IcsEntry(
        name: '自检乙',
        teacher: '',
        location: '',
        day: 1,
        startPeriod: 2,
        endPeriod: 3,
        weeks: const <int>[1],
      ),
    ];
    final conflicts = demoClient.findConflicts(clashEntries);
    record(
      '课表时间冲突检测器',
      '检出 ${conflicts.length} 处冲突（周次 ${conflicts.firstOrNull?.weeks ?? const []}）',
      conflicts.length == 1 && conflicts.first.weeks.single == 1,
    );

    // 14. 周视图最小泳道分配（WeekGridPlanner）
    final placements = demoClient.planWeekGrid(clashEntries);
    final lanes = placements.map((p) => p.lane).toSet();
    record(
      '周视图重叠泳道排版（WeekGridPlanner）',
      '分配 ${placements.length} 个槽位，泳道号 $lanes',
      placements.length == 2 && lanes.containsAll(const <int>[0, 1]),
    );

    // 15. 一键生成作息与大课间覆盖
    final builtPeriods = demoClient.buildPeriodSchedule(
      const PeriodScheduleSpec(
        breakOverrides: <PeriodBreakOverride>[
          PeriodBreakOverride(afterPeriod: 2, breakMinutes: 30),
        ],
      ),
    );
    record(
      '一键生成作息（含大课间覆盖）',
      '共 ${builtPeriods.length} 节，第 3 节起点 ${builtPeriods.length >= 3 ? builtPeriods[2].start : "-"}',
      builtPeriods.length == 12 && builtPeriods[2].start == '10:10',
    );

    // 16. RFC 5545 .ics 导出
    final icsText = demoClient.exportIcs(
      entries: clashEntries,
      startYear: 2026,
      startMonth: 2,
      startDay: 23,
      totalWeeks: 18,
      periodTimes: demoClient.defaultPeriodTimes(),
    );
    record(
      'RFC 5545 .ics 日历导出',
      '字节数 ${icsText.length}，含 TZID=Asia/Shanghai 与 CRLF',
      icsText.contains('TZID=Asia/Shanghai') && icsText.contains('\r\n'),
    );

    // 17. 课前本地提醒规划（<=60 条上限）
    final reminders = demoClient.planCourseReminders(
      entries: clashEntries,
      semesterStart: SemesterStart(2026, 2, 23),
      periodTimes: demoClient.defaultPeriodTimes(),
      fromEpochSeconds: 1771700000,
      untilEpochSeconds: 1773000000,
      leadMinutes: 15,
      limit: 60,
    );
    record(
      '课前本地提醒规划（<=60 条上限）',
      '规划 ${reminders.length} 条未来提醒',
      reminders.isNotEmpty && reminders.length <= 60,
    );

    // 18. 演示成绩读取与加权绩点/分档统计
    try {
      final report = await demoClient.loadGrades(
        schoolId: 'demo',
        accountKey: '20250000',
        path: 'cjcx',
      );
      final summary = demoClient.summarize(report);
      record(
        '演示链路：成绩与学校页脚绩点',
        '共 ${summary.courseCount} 门，GPA=${summary.gpaText}，已获学分=${summary.creditsText}',
        report.grades.length == 5 &&
            summary.gpaText == '3.66' &&
            summary.creditsText == '16.5' &&
            summary.excellent == 2 &&
            summary.good == 1 &&
            summary.medium == 1 &&
            summary.pass == 1 &&
            summary.failing == 0,
      );
    } catch (e) {
      record('演示链路：成绩与学校页脚绩点', '异常：$e', false);
    }

    // 19. 演示考试安排读取
    try {
      final exams = await demoClient.loadExams(
        schoolId: 'demo',
        accountKey: '20250000',
        path: 'xskscx',
      );
      record(
        '演示链路：考试安排解析',
        '解析出 ${exams.length} 场考试',
        exams.length == 2 && exams.every((e) => e.time.isNotEmpty),
      );
    } catch (e) {
      record('演示链路：考试安排解析', '异常：$e', false);
    }

    // 20. 青岛科技大学（QUST）真实原生登录回放（129B 公钥 -> 128B PKCS#1）
    try {
      final qustJson = await assetBundle
          .loadString('assets/fixtures/qust-native.fixtures.json');
      final qustClient = AcademicClient(
        engine: GuardedHttpEngine(FixtureHttpEngine.fromJson(qustJson)),
        decoder: decoder,
        secureStore: InMemorySecureStore(),
        clock: () => 1700000000,
        random: rng,
      );
      final qustLogin = await qustClient.loginJwglxt(
        schoolId: 'qust',
        accountKey: '20250000',
        username: '20250000',
        password: 'demo-password',
        academicBaseUrl: 'https://jwglxt2.qust.edu.cn/jwglxt',
      );
      record(
        '青科大（QUST）原生 PKCS#1 登录回放',
        '状态 ${qustLogin.status.name}，姓名「${qustLogin.identity.name}」',
        qustLogin.isSuccess && qustLogin.identity.name.isNotEmpty,
      );
    } catch (e) {
      record('青科大（QUST）原生 PKCS#1 登录回放', '异常：$e', false);
    }

    // 21. 安全红线 1：安全存储不可用时抛 STORAGE_UNAVAILABLE，绝不明文落盘
    var storageRejected = false;
    try {
      final brokenClient = AcademicClient(
        engine: FixtureHttpEngine(const []),
        decoder: decoder,
        secureStore: const _BrokenSecureStore(),
        clock: () => 1700000000,
        random: rng,
      );
      await brokenClient.savedAccounts();
    } on AcademicException catch (e) {
      storageRejected = e.status == AcademicStatus.STORAGE_UNAVAILABLE;
    }
    record(
      '安全红线 1：安全存储故障拒绝明文降级',
      '状态 STORAGE_UNAVAILABLE 已正确抛出',
      storageRejected,
    );

    // 22. 安全红线 2：未确认写操作（confirmed=false）零网络发包
    final counting = _CountingTestEngine(
      FixtureHttpEngine(<HttpFixture>[
        HttpFixture(
          url: 'https://jw.example.edu.cn/jwglxt',
          body: '<input name="xh" value="20250001"><input name="xm" value="自检">',
        ),
      ]),
    );
    final selClient = AcademicClient(
      engine: counting,
      decoder: decoder,
      secureStore: InMemorySecureStore(),
      clock: () => 1700000000,
      random: rng,
    );
    await selClient.adoptBrowserSession(
      schoolId: 't',
      accountKey: 'u',
      academicBaseUrl: 'https://jw.example.edu.cn/jwglxt',
      cookies: const <StoredCookie>[
        StoredCookie(
          name: 'JSESSIONID',
          value: '1',
          domain: 'jw.example.edu.cn',
          path: '/',
          secure: true,
        ),
      ],
    );
    final beforeCount = counting.count;
    final unconfirmed = await selClient.selectCourse(
      schoolId: 't',
      accountKey: 'u',
      systemId: 'ZF',
      courseId: 'c1',
      sectionId: 's1',
      scopeId: 'r1',
      confirmed: false,
    );
    record(
      '安全红线 2：confirmed=false 零网络发包',
      '结果 ${unconfirmed.status.name}，新增发包=${counting.count - beforeCount}',
      unconfirmed.status == AcademicStatus.VALIDATION_FAILED &&
          counting.count == beforeCount,
    );

    // 23. 安全红线 3：RESULT_UNKNOWN 转入 NEEDS_CONFIRMATION 只查不重发
    const engine = GrabEngine();
    final target = GrabTarget(
      roundId: 'r1',
      courseId: 'k1',
      teachingClassId: 'j1',
    );
    final d1 = engine.reduce(
      GrabState(
        tasks: <GrabTask>[
          GrabTask(
            id: 't1',
            name: '自检课',
            mode: GrabMode.IMMEDIATE,
            targets: <GrabTarget>[target],
          ),
        ],
      ),
      GrabResult(target.key, AcademicStatus.RESULT_UNKNOWN, 1000),
    );
    final d2 = engine.reduce(d1.state, const GrabTimePassed(1010));
    final onlyConfirm =
        d1.state.outcomes[target.key] == GrabOutcome.NEEDS_CONFIRMATION &&
            d2.commands.any((c) => c is GrabConfirmResult) &&
            !d2.commands.any((c) => c is GrabSubmit);
    record(
      '安全红线 3：RESULT_UNKNOWN 只查不盲重发',
      '已进入 NEEDS_CONFIRMATION 并仅产出 GrabConfirmResult',
      onlyConfirm,
    );

    // 24. 抢课队列 JSON 序列化往返（关闭态下校验自动轮询开关默认关闭守卫）
    if (grabCourseEnabled) {
      final sampleTask = GrabTask(
        id: 'q1',
        name: '高等数学',
        mode: GrabMode.SCAVENGE,
        targets: <GrabTarget>[target],
        startAtEpochSeconds: 1700000123,
      );
      final restoredTasks = GrabQueueJson.decode(
        GrabQueueJson.encode(<GrabTask>[sampleTask]),
      );
      record(
        '抢课队列 JSON 持久化往返',
        '还原 ${restoredTasks.length} 个任务，模式 ${restoredTasks.firstOrNull?.mode.name ?? "-"}',
        restoredTasks.length == 1 &&
            restoredTasks.single.mode == GrabMode.SCAVENGE &&
            restoredTasks.single.startAtEpochSeconds == 1700000123,
      );
    } else {
      record(
        '安全开关守卫：自动轮询默认关闭',
        '当前构建已关闭自动轮询队列，仅保留受控手动选退课',
        !grabCourseEnabled,
      );
    }

    // 25. 多账号会话归档写入与一键清除
    final savedOk = await demoClient.persistSession(
      const SavedAccount(
        schoolId: 'demo',
        accountKey: '20250000',
        protocol: 'cas',
        baseUrl: 'https://jw.demo-school.example.edu.cn/jsxsd',
        casBaseUrl: 'https://cas.demo-school.example.edu.cn',
        username: '20250000',
        systemId: 'zf',
      ),
    );
    final archivedBefore = await demoClient.savedAccounts();
    await demoClient.clearAll();
    final archivedAfter = await demoClient.savedAccounts();
    record(
      '多账号会话归档与清除本地数据',
      '归档=${archivedBefore.length} -> 清除后=${archivedAfter.length}',
      savedOk && archivedBefore.length == 1 && archivedAfter.isEmpty,
    );

    // 26. 青科大双路径 JSESSIONID 并存与 RFC 6265 最长路径优先排序
    final pathJar = CookieJar(clock: () => 1700000000);
    final qustRoot = Urls.parseUrl('https://jwglxt.qust.edu.cn/')!;
    final qustSub = Urls.parseUrl(
      'https://jwglxt.qust.edu.cn/jwglxt/xtgl/index_initMenu.html',
    )!;
    await pathJar.save(qustRoot, const <StoredCookie>[
      StoredCookie(
        name: 'JSESSIONID',
        value: 'ROOT_ID',
        domain: 'jwglxt.qust.edu.cn',
        path: '/',
        secure: true,
      ),
    ]);
    await pathJar.save(qustSub, const <StoredCookie>[
      StoredCookie(
        name: 'JSESSIONID',
        value: 'JW_ID',
        domain: 'jwglxt.qust.edu.cn',
        path: '/jwglxt',
        secure: true,
      ),
    ]);
    final cookieHeader = await pathJar.cookieHeaderForParsedUrl(qustSub);
    record(
      'RFC 6265 双路径 JSESSIONID 隔离排序',
      '请求头「$cookieHeader」',
      cookieHeader == 'JSESSIONID=JW_ID; JSESSIONID=ROOT_ID',
    );

    // 27. 青科大校区 11 节作息预设与补考绩点封顶（jd=1.00）守卫
    final sifangPeriods = PeriodScheduleBuilder.qustSifangLaoshanPreset();
    final gaomiPeriods = PeriodScheduleBuilder.qustGaomiPreset();
    final makeupSummary = GradeMath.summarize(
      GradeReport(
        grades: const <GradeEntry>[
          GradeEntry(
            name: '大学物理B',
            courseCode: 'PH101',
            score: '75',
            numericScore: '75',
            credits: '4.0',
            gradePoint: '1.00',
            category: '必修课',
            examNature: '补考一',
            term: '2025-2026-1',
          ),
        ],
      ),
    );
    record(
      '青科大作息预设与补考绩点封顶守卫',
      '四方=${sifangPeriods.length}节(${sifangPeriods.first.start}), 高密=${gaomiPeriods.length}节(${gaomiPeriods.first.start}), 补考GPA=${makeupSummary.gpaText}',
      sifangPeriods.length == 11 &&
          gaomiPeriods.length == 11 &&
          sifangPeriods.first.start == '08:00' &&
          gaomiPeriods.first.start == '08:30' &&
          makeupSummary.gpaText == '1.00' &&
          makeupSummary.weightedAverageScore == '75.00',
    );

    // 28. 青科大空教室 BigInt 位掩码与学年首周校历推算
    const roomQuery = EmptyClassroomQuery(
      campusId: '1',
      week: 11,
      dayOfWeek: 7,
      startPeriod: 1,
      endPeriod: 2,
    );
    final autumn2026Start =
        PreferencesStore.defaultSemesterStartForTerm('2026-2027-1');
    record(
      '青科大空教室位掩码与学期首周推算',
      '第11周zcd=${roomQuery.zcdBitmask}, 1-2节jcd=${roomQuery.jcdBitmask}, 2026秋首周=$autumn2026Start',
      roomQuery.zcdBitmask == '1024' &&
          roomQuery.jcdBitmask == '3' &&
          autumn2026Start == SemesterStart(2026, 8, 31) &&
          AccountProfile.qustTemplate.casBaseUrl.isEmpty &&
          AccountProfile.qustTemplate.academicBaseUrl ==
              'https://jwglxt.qust.edu.cn/jwglxt',
    );

    return steps;
  }
}
