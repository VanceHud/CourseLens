import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/courselens_core.dart';
import '../../data/courselens_data.dart';
import '../apple/liquid_glass_theme.dart';
import '../core/motion.dart';
import 'ai_controller.dart';
import 'self_test_runner.dart';

/// 主导航页索引常量：底栏 5 格为 `课程·课表·AI·学业·抢课`（抢课关闭时显示前 4 格），`设置` 折叠至独立路由态（索引 5）。
abstract final class CourseLensTabs {
  static const int courses = 0;
  static const int schedule = 1;
  static const int ai = 2;
  static const int academic = 3;
  static const int grab = 4;
  static const int settings = 5;
  static const int primaryCount = 5;
  static const int totalPages = 6;

  static int primaryCountFor({
    bool grabEnabled = CourseLensFeatures.grabCourseEnabled,
  }) =>
      grabEnabled ? 5 : 4;

  static bool isPrimaryTab(
    int index, {
    bool grabEnabled = CourseLensFeatures.grabCourseEnabled,
  }) {
    if (index < 0 || index >= primaryCount) return false;
    if (index == grab && !grabEnabled) return false;
    return true;
  }
}

/// 跳转至设置页时的可选锚点分区。
enum SettingsSectionTarget {
  account,
  login,
  ai,
  cloud,
  appearance,
  reminders,
  relay,
  data,
}

/// 当前教务或云端网关连接健康状态。
enum ServerConnectionState {
  /// 离线演示沙盒。
  demo,

  /// 实连在线正常。
  online,

  /// 服务器暂不可达或处于无活动凭据的离线只读快照态，但本地已有缓存数据可供查阅。
  offlineCached,

  /// 服务器不可达且当前尚无本地缓存快照。
  unreachable,

  /// 登录会话已过期且自动续期未通过，需重新登录。
  sessionExpired,
}

typedef LiveHttpEngineBuilder = HttpEngine Function(
  HttpPolicyProvider policyProvider,
  int Function() clock,
);

typedef RelayProbeFn = Future<RelayHealthStatus> Function(String relayBaseUrl);

typedef IcsExporterFn = Future<String?> Function({
  required String icsContent,
  required String suggestedFileName,
});

/// `.ics` 导出预检摘要（精准统计课程日程与考试事件数，供确认弹窗实时展示）。
class IcsExportPreview {
  const IcsExportPreview({
    required this.classEntryCount,
    required this.classEventCount,
    required this.examEventCount,
  });

  final int classEntryCount;
  final int classEventCount;
  final int examEventCount;

  bool get hasExams => examEventCount > 0;
  bool get hasClasses => classEntryCount > 0;

  int totalEventCount({required bool includeExams}) =>
      classEventCount + (includeExams ? examEventCount : 0);
}

/// 跨页面跳转至「课程 -> 空教室查询」时的筛选预填参数。
class EmptyClassroomPrefill {
  const EmptyClassroomPrefill({
    this.campusId = '',
    required this.week,
    required this.dayOfWeek,
    required this.startPeriod,
    required this.endPeriod,
    this.autoSearch = true,
  });

  final String campusId;
  final int week;
  final int dayOfWeek;
  final int startPeriod;
  final int endPeriod;
  final bool autoSearch;
}

/// 课表周视图展示单元（关联原始教务排课、自定义课程或选课沙盘候选，区分本周/非本周与调休标记）。
class ScheduleDisplayItem {
  const ScheduleDisplayItem({
    required this.ics,
    this.scheduleEntry,
    this.customCourse,
    this.sandboxCandidate,
    this.isCurrentWeek = true,
    this.makeupLabel = '',
  });

  final IcsEntry ics;
  final ScheduleEntry? scheduleEntry;
  final CustomCourseItem? customCourse;
  final SandboxCandidate? sandboxCandidate;
  final bool isCurrentWeek;
  final String makeupLabel;

  bool get isSandbox => sandboxCandidate != null;
  bool get isMakeup => makeupLabel.isNotEmpty;

  ScheduleDisplayItem copyWith({
    IcsEntry? ics,
    bool? isCurrentWeek,
    String? makeupLabel,
  }) =>
      ScheduleDisplayItem(
        ics: ics ?? this.ics,
        scheduleEntry: scheduleEntry,
        customCourse: customCourse,
        sandboxCandidate: sandboxCandidate,
        isCurrentWeek: isCurrentWeek ?? this.isCurrentWeek,
        makeupLabel: makeupLabel ?? this.makeupLabel,
      );
}

/// Demo 模式下驱动抢课会话的本地沙盒执行器（第 1 拍回余量不足，第 2 拍模拟退课捡漏成功）。
class _DemoSandboxGrabExecutor implements GrabCommandExecutor {
  _DemoSandboxGrabExecutor(this._onSelected);

  final void Function(GrabTarget target) _onSelected;
  final Map<String, int> _tries = <String, int>{};

  @override
  Future<List<GrabEvent>> perform(GrabCommand command) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return switch (command) {
      GrabSubmit(:final target) => _handleSubmit(target, now),
      GrabConfirmResult(:final target) => <GrabEvent>[
          GrabResult(
            target.key,
            AcademicStatus.ALREADY_SELECTED,
            now,
            '已选确认成功',
          ),
        ],
      GrabQueryRound() => const <GrabEvent>[],
      GrabNotify() => const <GrabEvent>[],
      GrabStopAll() => const <GrabEvent>[],
    };
  }

  List<GrabEvent> _handleSubmit(GrabTarget target, int now) {
    final n = (_tries[target.key] ?? 0) + 1;
    _tries[target.key] = n;
    if (n == 1) {
      return <GrabEvent>[
        GrabSubmitted(target.key, now),
        GrabResult(
          target.key,
          AcademicStatus.NO_CAPACITY,
          now,
          '当前教学班暂无余量，等待下一拍',
        ),
      ];
    }
    _onSelected(target);
    return <GrabEvent>[
      GrabSubmitted(target.key, now),
      GrabResult(target.key, AcademicStatus.SUCCESS, now, '演示沙盒：已成功抢入教学班'),
    ];
  }
}

/// 全局应用状态与协调根（唯一组装 `core` 与 `data` 端口的位置）。
class AppController extends ChangeNotifier {
  AppController({
    required PreferencesStore preferences,
    SecureStore? secureStore,
    NotificationService? notifications,
    ResidencyService? residency,
    GlanceBridge? glanceBridge,
    LiveActivityBridge? liveActivityBridge,
    AssetBundle? assetBundle,
    LiveHttpEngineBuilder? liveHttpEngineBuilder,
    RelayProbeFn? relayProber,
    http.Client? workerHttpClient,
    IcsExporterFn? icsExporter,
    DateTime Function()? nowProvider,
    AcademicCacheStore? cacheStore,
    AiTransport? aiTransport,
    bool grabCourseEnabled = CourseLensFeatures.grabCourseEnabled,
  })  : _prefs = preferences,
        _liveSecureStore = secureStore ?? createPlatformSecureStore(),
        _notifications = notifications ?? NotificationService(),
        _residency = residency ?? createPlatformResidencyService(),
        _glanceBridge = glanceBridge ?? createPlatformGlanceBridge(),
        _liveActivityBridge =
            liveActivityBridge ?? createPlatformLiveActivityBridge(),
        _bundle = assetBundle ?? rootBundle,
        _liveHttpEngineBuilder = liveHttpEngineBuilder,
        _relayProber = relayProber ?? RelayHttpEngine.probeUrl,
        _workerHttpClient = workerHttpClient,
        _icsExporter = icsExporter ?? exportIcsFile,
        _nowProvider = nowProvider ?? DateTime.now,
        _aiTransportOverride = aiTransport,
        _grabCourseEnabled = grabCourseEnabled,
        _cache = cacheStore ??
            AcademicCacheStore(
              preferences,
              nowProvider: nowProvider ?? DateTime.now,
            );

  static const String demoSchoolId = 'demo';
  static const String demoAccountKey = '20250000';
  static const String demoCasBase = 'https://cas.demo-school.example.edu.cn';
  static const String demoAcademicBase =
      'https://jw.demo-school.example.edu.cn/jsxsd';

  static const String _kUserCustomSemesterStartPrefix =
      'cl.semester_start.user.';
  static const String _kUserCustomTotalWeeks = 'cl.total_weeks.user';
  static const String _kUserCustomPeriodTimes = 'cl.period_times.user';

  final PreferencesStore _prefs;
  final SecureStore _liveSecureStore;
  final NotificationService _notifications;
  final ResidencyService _residency;
  final GlanceBridge _glanceBridge;
  final LiveActivityBridge _liveActivityBridge;
  final AssetBundle _bundle;
  final LiveHttpEngineBuilder? _liveHttpEngineBuilder;
  final RelayProbeFn _relayProber;
  final http.Client? _workerHttpClient;
  final IcsExporterFn _icsExporter;
  final DateTime Function() _nowProvider;
  final AiTransport? _aiTransportOverride;
  final bool _grabCourseEnabled;
  final AcademicCacheStore _cache;

  /// 是否已通过源码开关启用抢课功能（默认 `false`）。
  bool get isGrabFeatureEnabled => _grabCourseEnabled;

  late final AiController ai = AiController(
    app: this,
    preferences: _prefs,
    secureStore: _liveSecureStore,
    nowProvider: _nowProvider,
    transport: _aiTransportOverride,
  );

  late final CredentialVault _workerGatewayVault = CredentialVault(
    store: _liveSecureStore,
    service: 'dev.courselens.worker_gateways',
  );

  AcademicClient? _client;
  AcademicClient? _pendingLoginClient;
  String _pendingLoginContextKey = '';
  GrabSession? _grabSession;
  GrabState? _latestGrabState;
  Timer? _grabTimer;
  bool _disposed = false;
  GlanceSnapshot? _latestGlanceSnapshot;
  Future<void>? _pendingGlanceSync;
  GlanceDiagnostics? _glanceDiagnostics;
  bool _isSyncingGlanceWidgets = false;
  int? _lastGlancePushEpochSec;
  LiveActivityStatus _liveActivityStatus = LiveActivityStatus.unsupported;
  bool _liveActivityStatusLoaded = false;
  bool _suppressAutoCourseLiveActivityOnce = false;
  Future<void>? _pendingLiveActivityCleanup;

  int _sessionGeneration = 0;
  final Map<String, Future<void>> _inFlightLoads = <String, Future<void>>{};
  final Map<String, int> _loadSeq = <String, int>{};
  final Map<String, int> _cacheUpdatedAtMs = <String, int>{};

  List<String> _liveAllowedHosts = const <String>[];
  bool _liveRequireSecure = false;

  int _changeRevision = 0;
  int _contentRevision = 0;

  /// 总变更版本号（包含导航切页与业务数据变更）。
  int get changeRevision => _changeRevision;

  /// 业务内容变更版本号（纯导航切页/桌面分栏开关不递增，避免往返切页时重复重建隐藏页面）。
  int get contentRevision => _contentRevision;

  @override
  void notifyListeners() {
    _changeRevision++;
    _contentRevision++;
    super.notifyListeners();
  }

  void _notifyNavigationOnly() {
    _changeRevision++;
    super.notifyListeners();
  }

  // 顶层状态
  bool isDemoMode = true;
  bool isBusy = false;
  int _busyDepth = 0;
  String statusMessage = '';
  String? lastError;
  bool sessionExpired = false;
  bool isServerUnreachable = false;
  bool isOfflineReadOnly = false;
  String? unreachableMessage;
  late bool _showOnboarding =
      !_prefs.onboardingCompleted && !_prefs.hasExistingAccountHistory;
  bool _isReplayingOnboarding = false;
  int selectedTabIndex = CourseLensTabs.schedule; // 默认打开「课表」页
  int lastPrimaryTabIndex = CourseLensTabs.schedule;
  bool isDesktopAiPanelOpen = false;
  SettingsSectionTarget? pendingSettingsSection;
  EmptyClassroomPrefill? pendingClassroomPrefill;
  int coursesSubViewIndex = 0; // 0=自主选课, 1=已选名单, 2=空教室
  int academicHubTabIndex = 0; // 0=成绩单, 1=考试安排, 2=学业进度

  /// 当前是否应展示全屏初始引导页。
  bool get shouldShowOnboarding => _showOnboarding;

  /// 当前初始引导是否由「设置」页手动重放触发（重放时保留当前真实登录/演示状态）。
  bool get isReplayingOnboarding => _isReplayingOnboarding;

  String get activeStorageScopeKey => _scopeStorageKey;
  late ThemeMode themeMode = _prefs.themeMode;
  late MotionPreference motionPreference =
      MotionPreference.fromStorageKey(_prefs.motionPreferenceKey);
  late AppleGlassPreference appleGlassPreference =
      AppleGlassPreference.fromStorageKey(_prefs.appleGlassPreferenceKey);

  bool get isAppleLiquidGlassEnabled =>
      resolveAppleLiquidGlass(appleGlassPreference);

  bool get isAppleLiquidGlassReducedEffects =>
      resolveAppleLiquidGlassReducedEffects(appleGlassPreference);

  bool isAppleLiquidGlassFor(
    TargetPlatform platform, {
    bool isWeb = kIsWeb,
  }) =>
      resolveAppleLiquidGlass(
        appleGlassPreference,
        platform: platform,
        isWeb: isWeb,
      );

  // 按模块懒加载与缓存状态
  bool isLoadingSchedule = false;
  bool hasLoadedSchedule = false;
  bool isLoadingGrades = false;
  bool hasLoadedGrades = false;
  bool isLoadingExams = false;
  bool hasLoadedExams = false;
  bool isLoadingAcademicProgress = false;
  bool hasLoadedAcademicProgress = false;
  bool isLoadingCourseCatalog = false;
  bool hasLoadedCourseCatalog = false;
  bool isLoadingEnrolledCourses = false;
  bool hasLoadedEnrolledCourses = false;
  bool _hasLoadedCatalog = false;
  bool _hasLoadedWorkerCloudState = false;
  String _loadedScheduleTermId = '';
  String _loadedEnrolledTermId = '';
  String get loadedEnrolledTermId => _loadedEnrolledTermId;
  WorkerCacheStats? workerCacheStats;
  bool isClearingRemoteCache = false;

  // 身份与多账号
  StudentIdentity identity = const StudentIdentity();
  String schoolId = demoSchoolId;
  String schoolName = '演示高校';
  String accountKey = demoAccountKey;
  String studySystemId = '';
  String activeAcademicBaseUrl = demoAcademicBase;
  String activeCasBaseUrl = demoCasBase;
  String activeWorkerUrl = '';
  String _activeWorkerApiKey = '';
  String schedulePath = 'xskbcx';
  String gradesPath = 'cjcx';
  late List<AccountProfile> profiles = _prefs.loadAccounts();

  AccountProfile? get lastActiveProfile => profiles
      .where((profile) => profile.compositeId == _prefs.activeCompositeId)
      .firstOrNull;
  List<SavedAccount> savedSessions = const <SavedAccount>[];
  late List<SavedWorkerGateway> savedWorkerGateways =
      _prefs.loadWorkerGateways();
  CaptchaChallenge? pendingCaptcha;

  // 课表与作息偏好
  Schedule schedule = Schedule(entries: const <ScheduleEntry>[]);
  List<CustomCourseItem> customCourses = const <CustomCourseItem>[];
  List<ScheduleDateOverride> scheduleOverrides = const <ScheduleDateOverride>[];
  List<SandboxCandidate> sandboxCourses = const <SandboxCandidate>[];
  bool showSandboxOnSchedule = true;
  List<String> freeSlotPeerTokens = const <String>[];
  late GpaScaleKind gpaScale = _prefs.gpaScale;
  late SemesterStart semesterStart =
      _prefs.loadSemesterStart(now: _nowProvider());
  late int totalWeeks = _prefs.totalWeeks;
  int currentWeek = 1;
  int? actualCurrentWeek;
  bool showNonCurrentWeekCourses = false;
  late List<PeriodTime> periodTimes = _prefs.loadPeriodTimes();
  List<String> terms = const <String>[];
  String scheduleTermId = '';
  String _catalogCurrentTermId = '';
  int? _serverCurrentWeek;
  final Map<String, SemesterStart> _demoSemesterStartByTerm =
      <String, SemesterStart>{};

  List<ScheduleEntry> get scheduleEntries => schedule.entries;
  List<PracticalCourse> get practicalCourses => schedule.practicalCourses;

  // 成绩、考试与学业进度
  GradeReport gradeReport = GradeReport(grades: const <GradeEntry>[]);
  GradeSummary gradeSummary = const GradeSummary(
    gpaText: '--',
    creditsText: '--',
    courseCount: 0,
    excellent: 0,
    good: 0,
    medium: 0,
    pass: 0,
  );
  String gradesTermFilter = '';
  Set<String> fetchedSubItemKeys = const <String>{};
  Set<String> loadingSubItemKeys = const <String>{};
  Map<String, String> subItemErrorsByKey = const <String, String>{};

  List<ExamEntry> exams = const <ExamEntry>[];
  String examsTermFilter = '';

  AcademicProgressReport? academicProgress;
  Map<String, List<PlanCourseEntry>> planCoursesByCategory =
      const <String, List<PlanCourseEntry>>{};
  Set<String> loadingPlanCategories = const <String>{};
  Map<String, String> planCategoryErrors = const <String, String>{};

  // 选课、已选名单与空教室
  bool selectionRoundClosed = false;
  String selectionClosedMessage = '';
  List<CourseScope> courseScopes = const <CourseScope>[];
  String selectedScopeId = '';
  List<CourseOffer> courseOffers = const <CourseOffer>[];
  Map<String, List<CourseSection>> sectionsByCourse =
      const <String, List<CourseSection>>{};
  Set<String> loadingSectionCourseIds = const <String>{};
  Map<String, String> sectionLoadErrorsByCourse = const <String, String>{};
  List<SelectedCourse> selectedCourses = const <SelectedCourse>[];
  List<EnrolledCourseEntry> enrolledCourses = const <EnrolledCourseEntry>[];
  List<EmptyClassroom> emptyClassrooms = const <EmptyClassroom>[];
  bool hasSearchedEmptyClassrooms = false;
  List<CampusOption> availableCampuses = const <CampusOption>[];
  List<RoomTypeOption> availableRoomTypes = const <RoomTypeOption>[];
  bool isLoadingClassroomFilters = false;
  bool _hasLoadedClassroomFilters = false;

  // 抢课（本地 + 云端有状态 Worker 网关）
  GrabSnapshotView grabSnapshot = GrabStates.snapshot(GrabStates.empty());
  bool isGrabLoopRunning = false;
  final List<String> grabLogs = <String>[];

  // 有状态 Worker 云端任务列表、抢课、Webhook 与巡检快照
  CloudTaskListSnapshot? cloudTasksSnapshot;
  Map<String, CloudTaskDetail> cloudTaskDetails =
      const <String, CloudTaskDetail>{};
  CloudGrabSnapshot? cloudGrabSnapshot;
  WorkerWebhookConfig? workerWebhookConfig;
  WorkerMonitorStatus? workerMonitorStatus;
  CloudCalendarConfig? cloudCalendarConfig;

  /// 最近一次轮换/签发的只读 WebCAL 订阅链接（严格仅驻留内存，严禁写入 SharedPreferences）。
  CloudCalendarRotateResult? lastRotatedCalendarUrls;
  bool isLoadingCloudTasks = false;
  bool isMutatingCloudState = false;
  bool isLoadingCloudCalendar = false;
  bool isMutatingCloudCalendar = false;

  // Web Relay / 有状态 Worker 健康探测与自检控制台
  RelayHealthStatus? lastRelayHealth;
  bool isProbingRelay = false;
  RelayHealthStatus? lastWorkerHealth;
  bool isProbingWorker = false;
  List<SelfTestStepResult> selfTestSteps = const <SelfTestStepResult>[];
  bool isRunningSelfTest = false;

  // 偏好与时钟代理
  DateTime get now => _nowProvider();
  int _nowEpoch() => _nowProvider().millisecondsSinceEpoch ~/ 1000;

  bool get remindersEnabled => _prefs.remindersEnabled;
  int get reminderLeadMinutes => _prefs.reminderLeadMinutes;
  String get relayBaseUrl => _prefs.relayBaseUrl;
  String get workerBaseUrl => _prefs.workerBaseUrl;
  bool get webRememberWorkerApiKey => _prefs.webRememberWorkerApiKey;
  bool get isWorkerSessionActive =>
      !isDemoMode && activeWorkerUrl.trim().isNotEmpty;
  bool get closeToTray => _prefs.closeToTray;
  bool get launchAtStartupEnabled => _prefs.launchAtStartupEnabled;
  bool get showMenuBarLiveTitle => _prefs.showMenuBarLiveTitle;
  bool get supportsDesktopTray => _residency.supportsDesktopTray;
  bool get supportsLaunchAtStartup => _residency.supportsLaunchAtStartup;
  bool get supportsMacOsMenuBar => _glanceBridge.ownsMacOsMenuBar;
  bool get supportsGlanceBridge => _glanceBridge.isSupported;
  bool get supportsMobileWidgets =>
      _glanceBridge.isSupported && !_glanceBridge.ownsMacOsMenuBar;
  GlanceDiagnostics? get glanceDiagnostics => _glanceDiagnostics;
  bool get isSyncingGlanceWidgets => _isSyncingGlanceWidgets;
  bool get supportsLiveActivities =>
      _liveActivityBridge.isSupported &&
      (!_liveActivityStatusLoaded || _liveActivityStatus.supported);
  LiveActivityStatus get liveActivityStatus => _liveActivityStatus;
  bool get autoStartCourseLiveActivity => _prefs.autoStartCourseLiveActivity;
  bool get grabLiveActivityEnabled => _prefs.grabLiveActivityEnabled;
  String get residencyDescription => _residency.capabilityDescription;
  GlanceSnapshot? get latestGlanceSnapshot => _latestGlanceSnapshot;

  /// 当前已连接学校命中的可选内置高校预设（未命中或演示模式返回 null）。
  SchoolPreset? get activeSchoolPreset {
    if (isDemoMode) return null;
    return SchoolPresetRegistry.match(
      schoolId: schoolId,
      url: activeAcademicBaseUrl,
    );
  }

  /// 当前展示给空教室筛选器与作息同步的校区选项列表。
  List<CampusOption> get effectiveCampuses {
    if (availableCampuses.isNotEmpty) return availableCampuses;
    if (isDemoMode) return _demoCampuses;
    final preset = activeSchoolPreset;
    if (preset != null && preset.fallbackCampuses.isNotEmpty) {
      return preset.fallbackCampuses;
    }
    return EmptyClassroomQuery.genericCampuses;
  }

  /// 当前展示给空教室筛选器的场地类型选项列表。
  List<RoomTypeOption> get effectiveRoomTypes {
    if (availableRoomTypes.isNotEmpty) return availableRoomTypes;
    if (isDemoMode) return _demoRoomTypes;
    final preset = activeSchoolPreset;
    if (preset != null && preset.fallbackRoomTypes.isNotEmpty) {
      return preset.fallbackRoomTypes;
    }
    return EmptyClassroomQuery.genericRoomTypes;
  }

  bool get canSelectCourses =>
      isDemoMode || studySystemId.toLowerCase() == 'zf';

  bool get _isWebRelayActive => kIsWeb && !isWorkerSessionActive;

  /// 当前非演示账号是否拥有任何已回填或已持久化的本地学业快照/自定义课程。
  bool get hasAnyLocalAcademicSnapshot =>
      !isDemoMode &&
      (hasLoadedSchedule ||
          hasLoadedGrades ||
          hasLoadedExams ||
          hasLoadedAcademicProgress ||
          hasLoadedEnrolledCourses ||
          customCourses.isNotEmpty ||
          localCacheStats.entryCount > 0);

  /// 统一的连接健康状态（供侧边栏、顶栏、设置页与各业务页诚实展示在线/离线缓存/过期状态）。
  ServerConnectionState get serverConnectionState {
    if (isDemoMode) return ServerConnectionState.demo;
    if (sessionExpired) return ServerConnectionState.sessionExpired;
    if (isOfflineReadOnly) return ServerConnectionState.offlineCached;
    if (isServerUnreachable) {
      return hasAnyLocalAcademicSnapshot
          ? ServerConnectionState.offlineCached
          : ServerConnectionState.unreachable;
    }
    return ServerConnectionState.online;
  }

  /// 当前直连高校是否存在可一键切换的同校备用教务节点（如青科大 `jwglxt` <-> `jwglxt2`）。
  SchoolPreset? get availableFallbackPreset {
    if (isDemoMode ||
        isWorkerSessionActive ||
        activeCasBaseUrl.trim().isNotEmpty) {
      return null;
    }
    return SchoolPresetRegistry.findFallbackPreset(
      schoolId: schoolId,
      currentUrl: activeAcademicBaseUrl,
    );
  }

  bool get canSwitchFallbackNode => availableFallbackPreset != null;

  void _markNetworkReachable() {
    if (isServerUnreachable || unreachableMessage != null) {
      isServerUnreachable = false;
      unreachableMessage = null;
    }
  }

  NetworkDiagnostic _recordNetworkUnreachable(Object error) {
    final diag = NetworkDiagnostics.classify(
      error,
      isWorkerMode: isWorkerSessionActive,
      isWebRelay: _isWebRelayActive,
    );
    isServerUnreachable = true;
    unreachableMessage = diag.userMessage;
    return diag;
  }

  String _formatAcademicFailure(
    String actionLabel,
    AcademicException error, {
    String? cachedAgeLabel,
  }) {
    if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
      _recordNetworkUnreachable(error);
      return NetworkDiagnostics.formatActionFailure(
        actionLabel,
        error,
        cachedAgeLabel: cachedAgeLabel,
        isWorkerMode: isWorkerSessionActive,
        isWebRelay: _isWebRelayActive,
      );
    }
    if (error.status == AcademicStatus.SESSION_EXPIRED) {
      return lastError ?? '教务会话已过期，请前往「设置」重新登录';
    }
    if (error.status == AcademicStatus.RESULT_UNKNOWN) {
      return '$actionLabel状态待确认：${error.message}';
    }
    return '$actionLabel失败（${error.status.name}）：${error.message}';
  }

  static String _inferSystemIdFallback({
    required String declaredSystemId,
    required String schoolId,
    required String baseUrl,
  }) {
    final declared = AcademicSystem.fromIdOrAuto(declaredSystemId);
    if (declared != AcademicSystem.AUTO) {
      return declared.id;
    }
    final preset = SchoolPresetRegistry.match(schoolId: schoolId, url: baseUrl);
    if (preset != null) {
      final presetSys = AcademicSystem.fromIdOrAuto(preset.profile.systemId);
      if (presetSys != AcademicSystem.AUTO) {
        return presetSys.id;
      }
    }
    final lowerUrl = baseUrl.trim().toLowerCase();
    if (lowerUrl.contains('/jwglxt')) return 'zf';
    if (lowerUrl.contains('/jsxsd')) return 'qz';
    return '';
  }

  AcademicCacheStats get localCacheStats => isDemoMode
      ? const AcademicCacheStats(entryCount: 0, estimatedBytes: 0)
      : _cache.inspectStats(scopeKey: _scopeStorageKey);

  AcademicCacheStats get allLocalCacheStats => _cache.inspectStats();

  static String _cacheTimestampKey(AcademicCacheKind kind, {String? subKey}) {
    final cleanSub = subKey?.trim() ?? '';
    return cleanSub.isEmpty ? kind.name : '${kind.name}:$cleanSub';
  }

  DateTime? cacheUpdatedAt(AcademicCacheKind kind, {String? subKey}) {
    final ms = _cacheUpdatedAtMs[_cacheTimestampKey(kind, subKey: subKey)];
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  String? formatCacheAgeLabel(AcademicCacheKind kind, {String? subKey}) {
    if (isDemoMode) return null;
    final updatedAt = cacheUpdatedAt(kind, subKey: subKey);
    if (updatedAt == null) return null;
    final diff = _nowProvider().difference(updatedAt);
    if (diff.inSeconds < 60) return '刚刚更新';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前更新';
    if (diff.inHours < 24) return '${diff.inHours} 小时前更新';
    return '${diff.inDays} 天前更新';
  }

  void clearLastError() {
    if (lastError == null && !sessionExpired && unreachableMessage == null) {
      return;
    }
    lastError = null;
    unreachableMessage = null;
    sessionExpired = false;
    notifyListeners();
  }

  /// 一键重试当前视图的只读同步操作（严格遵守安全红线 #2/#3：绝不触发任何选课/退课/抢课写请求）。
  Future<void> retryCurrentView() async {
    if (isDemoMode || isBusy) return;
    if (isOfflineReadOnly || _client == null) {
      final restored = await _tryRestoreLiveSession();
      if (!restored) {
        openSettings(section: SettingsSectionTarget.login);
      }
      return;
    }

    switch (selectedTabIndex) {
      case CourseLensTabs.schedule:
        await loadSchedule(forceRefresh: true);
      case CourseLensTabs.academic:
        switch (academicHubTabIndex) {
          case 0:
            await loadGrades(forceRefresh: true);
          case 1:
            await loadExams(forceRefresh: true);
          case 2:
            await loadAcademicProgress(forceRefresh: true);
        }
      case CourseLensTabs.courses:
        switch (coursesSubViewIndex) {
          case 0:
            await loadCourseCatalog(forceRefresh: true);
          case 1:
            await loadEnrolledCourses(
              termId: _loadedEnrolledTermId.isNotEmpty
                  ? _loadedEnrolledTermId
                  : scheduleTermId,
              forceRefresh: true,
            );
          case 2:
            await loadEmptyClassroomFilters(force: true);
        }
      case CourseLensTabs.grab:
        if (!isGrabFeatureEnabled) return;
        if (isWorkerSessionActive) {
          await refreshWorkerCloudState(silent: false);
        } else {
          await loadSchedule(forceRefresh: true);
        }
      default:
        if (isWorkerSessionActive) {
          await refreshWorkerCloudState(silent: false);
        } else {
          await loadSchedule(forceRefresh: true);
        }
    }
  }

  /// 显式切换至同一高校的备用教务节点（仅在用户点击按钮时触发，遵守白名单红线 #4）。
  Future<bool> switchToFallbackAcademicNode() async {
    final fallback = availableFallbackPreset;
    if (fallback == null || isDemoMode) return false;
    final nextBaseUrl = fallback.profile.academicBaseUrl.trim();
    if (nextBaseUrl.isEmpty) return false;

    final mergedHosts = <String>{
      ..._liveAllowedHosts,
      ...fallback.profile.allowedHosts,
      ..._deriveAllowedHosts(fallback.profile),
    }.toList(growable: false);
    _liveAllowedHosts = List<String>.unmodifiable(mergedHosts);
    _liveRequireSecure = _liveRequireSecure || fallback.profile.requireSecure;

    activeAcademicBaseUrl = nextBaseUrl;
    schoolName = fallback.profile.schoolName.isNotEmpty
        ? fallback.profile.schoolName
        : schoolName;
    lastError = null;
    unreachableMessage = null;
    sessionExpired = false;

    final client = _client;
    if (client != null && !isOfflineReadOnly) {
      await client.switchSessionBaseUrl(
        schoolId: schoolId,
        accountKey: accountKey,
        newBaseUrl: nextBaseUrl,
      );
      final currentProfile = profiles
              .where((p) => p.schoolId == schoolId && p.accountKey == accountKey)
              .firstOrNull ??
          fallback.profile.copyWith(accountKey: accountKey);
      await _syncSavedProfileAndArchive(
        liveClient: client,
        baseProfile: currentProfile.copyWith(
          academicBaseUrl: nextBaseUrl,
          allowedHosts: mergedHosts,
          requireSecure: _liveRequireSecure,
        ),
        protocol: 'jwglxt',
      );
      statusMessage = '已切换至「${fallback.label}」，正在重新同步…';
      notifyListeners();
      await retryCurrentView();
      return !isServerUnreachable && lastError == null;
    }

    final existingIdx = profiles.indexWhere(
      (p) => p.schoolId == schoolId && p.accountKey == accountKey,
    );
    if (existingIdx >= 0) {
      final updated = List<AccountProfile>.of(profiles);
      updated[existingIdx] = updated[existingIdx].copyWith(
        academicBaseUrl: nextBaseUrl,
        allowedHosts: mergedHosts,
        requireSecure: _liveRequireSecure,
      );
      profiles = updated;
      await _prefs.saveAccounts(updated);
    }
    statusMessage = '已将教务节点切换为「${fallback.label}」，请登录后同步最新数据';
    openSettings(section: SettingsSectionTarget.login);
    return true;
  }

  void selectTab(int index) {
    final clamped = index.clamp(0, CourseLensTabs.totalPages - 1);
    if (!isGrabFeatureEnabled && clamped == CourseLensTabs.grab) {
      return;
    }
    if (CourseLensTabs.isPrimaryTab(
      clamped,
      grabEnabled: isGrabFeatureEnabled,
    )) {
      lastPrimaryTabIndex = clamped;
    }
    if (selectedTabIndex == clamped) return;
    selectedTabIndex = clamped;
    if (clamped == CourseLensTabs.ai) {
      isDesktopAiPanelOpen = false;
    }
    _notifyNavigationOnly();
    if (!isDemoMode && _client != null) {
      unawaited(ensureTabLoaded(clamped));
    }
  }

  /// 打开折叠的「设置」页，可选自动滚动至指定分区（例如 `SettingsSectionTarget.ai`）。
  void openSettings({SettingsSectionTarget? section}) {
    if (CourseLensTabs.isPrimaryTab(
      selectedTabIndex,
      grabEnabled: isGrabFeatureEnabled,
    )) {
      lastPrimaryTabIndex = selectedTabIndex;
    }
    pendingSettingsSection = section;
    selectedTabIndex = CourseLensTabs.settings;
    if (section != null) {
      notifyListeners();
    } else {
      _notifyNavigationOnly();
    }
  }

  /// 消费一次设置页跳转锚点。
  SettingsSectionTarget? consumePendingSettingsSection() {
    final target = pendingSettingsSection;
    pendingSettingsSection = null;
    return target;
  }

  /// 从折叠设置页返回上一个主标签页（供移动端返回键与系统返回手势使用）。
  void closeSettings() {
    if (selectedTabIndex != CourseLensTabs.settings) return;
    selectTab(lastPrimaryTabIndex);
  }

  /// 切换桌面宽屏右侧 AI 对照分栏。
  void toggleDesktopAiPanel({bool? open}) {
    final next = open ?? !isDesktopAiPanelOpen;
    if (next && selectedTabIndex == CourseLensTabs.ai) {
      // 已在全幅 AI 页时无需再开右侧分栏。
      return;
    }
    if (isDesktopAiPanelOpen == next) return;
    isDesktopAiPanelOpen = next;
    _notifyNavigationOnly();
  }

  /// 从课表/选课/学业等业务页快捷唤起 AI（桌面宽屏优先侧栏对照，窄屏切入底栏正中 AI 页）。
  void openAiAssistant({
    String? initialPrompt,
    String currentPageLabel = '',
    required bool isWideDesktop,
  }) {
    if (isWideDesktop && selectedTabIndex != CourseLensTabs.ai) {
      isDesktopAiPanelOpen = true;
      _notifyNavigationOnly();
    } else {
      selectTab(CourseLensTabs.ai);
    }
    final cleanPrompt = initialPrompt?.trim() ?? '';
    if (cleanPrompt.isNotEmpty && ai.isConfigured && !ai.isGenerating) {
      unawaited(ai.sendMessage(cleanPrompt, currentPageLabel: currentPageLabel));
    }
  }

  void setAcademicHubTabIndex(int index) {
    final clamped = index.clamp(0, 2);
    final changed = academicHubTabIndex != clamped;
    academicHubTabIndex = clamped;
    if (changed) notifyListeners();
    if (!isDemoMode && _client != null && selectedTabIndex == CourseLensTabs.academic) {
      unawaited(_ensureAcademicHubSubTabLoaded(clamped));
    }
  }

  void setCoursesSubViewIndex(int index, {String? enrolledTermId}) {
    final clamped = index.clamp(0, 2);
    final changed = coursesSubViewIndex != clamped;
    coursesSubViewIndex = clamped;
    if (changed) notifyListeners();
    if (!isDemoMode && _client != null && selectedTabIndex == CourseLensTabs.courses) {
      unawaited(
        _ensureCoursesSubViewLoaded(clamped, enrolledTermId: enrolledTermId),
      );
    }
  }

  /// 从课表「近期考期」卡片直达学业页的「考试安排」子标签并按需加载考试数据。
  void openExamsTab() {
    academicHubTabIndex = 1;
    final switchedTab = selectedTabIndex != CourseLensTabs.academic;
    selectedTabIndex = CourseLensTabs.academic;
    lastPrimaryTabIndex = CourseLensTabs.academic;
    notifyListeners();
    if (!isDemoMode && _client != null) {
      if (switchedTab) {
        unawaited(ensureTabLoaded(CourseLensTabs.academic));
      } else {
        unawaited(loadExams());
      }
    }
  }

  /// 消费一次空教室筛选预填参数。
  EmptyClassroomPrefill? consumePendingClassroomPrefill() {
    final target = pendingClassroomPrefill;
    pendingClassroomPrefill = null;
    return target;
  }

  /// 从「多人空课比对」一键带入周次、星期与空闲节次跳转至「课程 -> 空教室查询」。
  void openEmptyClassroomsWithPrefill(EmptyClassroomPrefill prefill) {
    pendingClassroomPrefill = prefill;
    coursesSubViewIndex = 2;
    selectedTabIndex = CourseLensTabs.courses;
    lastPrimaryTabIndex = CourseLensTabs.courses;
    notifyListeners();
    if (!isDemoMode && _client != null) {
      unawaited(loadEmptyClassroomFilters());
    }
  }

  Future<void> setGpaScale(GpaScaleKind next) async {
    if (gpaScale == next) return;
    gpaScale = next;
    await _prefs.setGpaScale(next);
    notifyListeners();
  }

  void _resetAcademicSessionState({
    bool preserveCourseLiveActivity = false,
    bool preserveGlanceSnapshot = false,
  }) {
    _sessionGeneration += 1;
    _inFlightLoads.clear();
    _loadSeq.clear();
    _cacheUpdatedAtMs.clear();
    isLoadingSchedule = false;
    hasLoadedSchedule = false;
    isLoadingGrades = false;
    hasLoadedGrades = false;
    isLoadingExams = false;
    hasLoadedExams = false;
    isLoadingAcademicProgress = false;
    hasLoadedAcademicProgress = false;
    isLoadingCourseCatalog = false;
    hasLoadedCourseCatalog = false;
    isLoadingEnrolledCourses = false;
    hasLoadedEnrolledCourses = false;
    _hasLoadedCatalog = false;
    _hasLoadedWorkerCloudState = false;
    _loadedScheduleTermId = '';
    _loadedEnrolledTermId = '';
    workerCacheStats = null;
    terms = const <String>[];
    scheduleTermId = '';
    _catalogCurrentTermId = '';
    _serverCurrentWeek = null;
    gradesTermFilter = '';
    examsTermFilter = '';
    courseScopes = const <CourseScope>[];
    selectedScopeId = '';
    courseOffers = const <CourseOffer>[];
    sectionsByCourse = const <String, List<CourseSection>>{};
    loadingSectionCourseIds = const <String>{};
    sectionLoadErrorsByCourse = const <String, String>{};
    selectedCourses = const <SelectedCourse>[];
    enrolledCourses = const <EnrolledCourseEntry>[];
    exams = const <ExamEntry>[];
    gradeReport = GradeReport(grades: const <GradeEntry>[]);
    gradeSummary = const GradeSummary(
      gpaText: '--',
      creditsText: '--',
      courseCount: 0,
      excellent: 0,
      good: 0,
      medium: 0,
      pass: 0,
    );
    fetchedSubItemKeys = const <String>{};
    loadingSubItemKeys = const <String>{};
    subItemErrorsByKey = const <String, String>{};
    schedule = Schedule(entries: const <ScheduleEntry>[]);
    scheduleOverrides = const <ScheduleDateOverride>[];
    sandboxCourses = const <SandboxCandidate>[];
    freeSlotPeerTokens = const <String>[];
    academicProgress = null;
    planCoursesByCategory = const <String, List<PlanCourseEntry>>{};
    loadingPlanCategories = const <String>{};
    planCategoryErrors = const <String, String>{};
    emptyClassrooms = const <EmptyClassroom>[];
    hasSearchedEmptyClassrooms = false;
    availableCampuses = const <CampusOption>[];
    availableRoomTypes = const <RoomTypeOption>[];
    isLoadingClassroomFilters = false;
    _hasLoadedClassroomFilters = false;
    selectionRoundClosed = false;
    selectionClosedMessage = '';
    actualCurrentWeek = null;
    cloudTasksSnapshot = null;
    cloudTaskDetails = const <String, CloudTaskDetail>{};
    cloudGrabSnapshot = null;
    workerWebhookConfig = null;
    workerMonitorStatus = null;
    cloudCalendarConfig = null;
    lastRotatedCalendarUrls = null;
    isLoadingCloudCalendar = false;
    isMutatingCloudCalendar = false;
    _latestGlanceSnapshot = null;
    _latestGrabState = null;
    statusMessage = '';
    lastError = null;
    sessionExpired = false;
    isServerUnreachable = false;
    isOfflineReadOnly = false;
    unreachableMessage = null;
    if (!preserveGlanceSnapshot) {
      unawaited(_clearGlanceSnapshot());
    }
    if (preserveCourseLiveActivity) {
      if (_liveActivityStatus.grabActivityActive) {
        unawaited(_endOrphanedGrabLiveActivity());
      }
    } else {
      unawaited(_endAllLiveActivities());
    }
  }

  /// 完成或跳过初始引导，落盘完成状态并可选切换至目标主标签页。
  Future<void> completeOnboarding({int? targetTabIndex}) async {
    _showOnboarding = false;
    _isReplayingOnboarding = false;
    await _prefs.setOnboardingCompleted(true);
    if (targetTabIndex != null && targetTabIndex != selectedTabIndex) {
      selectTab(targetTabIndex);
      return;
    }
    notifyListeners();
  }

  /// 从「设置」页手动重放初始引导（保留当前登录状态与本地完成标记）。
  void reopenOnboarding() {
    _isReplayingOnboarding = true;
    _showOnboarding = true;
    notifyListeners();
  }

  /// 启动初始化：初始化托盘/通知，加载归档账号列表，优先尝试恢复真实会话，否则进入演示模式。
  Future<void> bootstrap() async {
    profiles = _prefs.loadAccounts();
    savedWorkerGateways = _prefs.loadWorkerGateways();
    if (_prefs.hasExistingAccountHistory && !_prefs.onboardingCompleted) {
      await _prefs.setOnboardingCompleted(true);
    }
    await _glanceBridge.initialize(
      showLiveTitle: showMenuBarLiveTitle,
      isDark: _effectiveIsDark,
      liquidGlassEnabled: isAppleLiquidGlassEnabled,
      onOpenWindow: (String tab) {
        unawaited(_handleGlanceOpenTab(tab));
      },
      onRefreshRequested: _handleExternalRefreshRequested,
      onToggleShowLiveTitle: updateShowMenuBarLiveTitle,
      onQuitRequested: () async {
        await _residency.quitApp();
      },
    );
    await _residency.initialize(
      closeToTray: _prefs.closeToTray,
      useNativeMenuBar: _glanceBridge.ownsMacOsMenuBar,
      onShowRequested: notifyListeners,
      onOpenTabRequested: _switchTabByName,
      onQuitRequested: () async {
        stopGrabLoop();
        await _glanceBridge.dispose();
      },
    );
    if (supportsLiveActivities) {
      await refreshLiveActivityStatus();
    }

    await _refreshSavedSessionsFromLiveStore();
    if (savedSessions.isNotEmpty &&
        _showOnboarding &&
        !_isReplayingOnboarding) {
      _showOnboarding = false;
      await _prefs.setOnboardingCompleted(true);
      notifyListeners();
    }
    final wasDemoMode = _prefs.isDemoMode;
    if (!wasDemoMode) {
      final restored = await _tryRestoreLiveSession(
        preserveCourseLiveActivity: true,
        preserveGlanceSnapshot: true,
      );
      if (restored) {
        if (_showOnboarding && !_isReplayingOnboarding) {
          _showOnboarding = false;
          await _prefs.setOnboardingCompleted(true);
          notifyListeners();
        }
        if (supportsMobileWidgets) {
          await refreshGlanceDiagnostics();
        }
        return;
      }
      if (_tryRestoreOfflineCachedProfile(
        preserveCourseLiveActivity: true,
        preserveGlanceSnapshot: true,
      )) {
        if (_showOnboarding && !_isReplayingOnboarding) {
          _showOnboarding = false;
          await _prefs.setOnboardingCompleted(true);
        }
        await _rescheduleNotificationsIfNeeded();
        await _pushGlanceSnapshot();
        if (supportsMobileWidgets) {
          await refreshGlanceDiagnostics();
        }
        notifyListeners();
        return;
      }
    }
    await _startDemoMode(
      preserveCourseLiveActivity: wasDemoMode,
      preserveGlanceSnapshot: wasDemoMode,
    );
    if (supportsMobileWidgets) {
      await refreshGlanceDiagnostics();
    }
  }

  /// 当无活动凭据/Cookie（如 Web 刷新页面清空内存保险箱或 Worker 离线冷启动缺失密钥）但本地仍存有
  /// 真实账号画像与缓存快照时，进入零明文凭据降级的「离线只读缓存模式」，防止误覆盖回演示模式。
  bool _tryRestoreOfflineCachedProfile({
    bool preserveCourseLiveActivity = false,
    bool preserveGlanceSnapshot = false,
  }) {
    final profile = lastActiveProfile ?? profiles.firstOrNull;
    if (profile == null ||
        profile.schoolId.trim().isEmpty ||
        profile.accountKey.trim().isEmpty) {
      return false;
    }
    final scopeKey = profile.compositeId;
    final cachedStats = _cache.inspectStats(scopeKey: scopeKey);
    final savedCustom = _prefs.loadCustomCourses(scopeKey);
    if (cachedStats.entryCount <= 0 && savedCustom.isEmpty) {
      return false;
    }

    _resetAcademicSessionState(
      preserveCourseLiveActivity: preserveCourseLiveActivity,
      preserveGlanceSnapshot: preserveGlanceSnapshot,
    );
    _client = null;
    isDemoMode = false;
    isOfflineReadOnly = true;

    schoolId = profile.schoolId;
    schoolName = profile.schoolName;
    accountKey = profile.accountKey;
    identity = StudentIdentity(
      name: profile.studentName,
      studentId: profile.studentNumber.isEmpty
          ? profile.accountKey
          : profile.studentNumber,
      department: profile.department,
      className: profile.className,
    );
    activeAcademicBaseUrl = profile.academicBaseUrl.trim();
    activeCasBaseUrl = profile.casBaseUrl.trim();
    activeWorkerUrl = '';
    _activeWorkerApiKey = '';
    schedulePath = profile.schedulePath;
    gradesPath = profile.gradesPath;
    studySystemId = _inferSystemIdFallback(
      declaredSystemId: profile.systemId,
      schoolId: schoolId,
      baseUrl: activeAcademicBaseUrl,
    );

    final preferredTerm = _prefs.selectedTerm?.trim() ?? '';
    if (preferredTerm.isNotEmpty) {
      scheduleTermId = preferredTerm;
    }

    customCourses = savedCustom;
    scheduleOverrides = _prefs.loadScheduleOverrides(_scopeStorageKey);
    sandboxCourses = _prefs.loadSandboxCourses(_scopeStorageKey);
    freeSlotPeerTokens = _prefs.loadFreeSlotPeerTokens(_scopeStorageKey);
    _bindGrabSessionForCurrentContext();
    ai.syncScope(_scopeStorageKey);
    _hydrateAllFromLocalCache();

    final displayUser =
        identity.name.trim().isNotEmpty ? identity.name.trim() : accountKey;
    unreachableMessage =
        '当前未保持登录会话，正在离线展示本机已缓存数据；重新连接后可同步最新教务状态';
    statusMessage = '离线缓存模式（$schoolName · $displayUser）';
    return true;
  }

  AcademicClient _makeLiveClient({
    required List<String> allowedHosts,
    required bool requireSecure,
  }) {
    _liveAllowedHosts = List<String>.unmodifiable(allowedHosts);
    _liveRequireSecure = requireSecure;
    HttpPolicySnapshot policyProvider() => HttpPolicySnapshot(
          allowedHosts: _liveAllowedHosts,
          requireSecure: _liveRequireSecure,
          relayBaseUrl: _prefs.relayBaseUrl,
        );
    final rawEngine = _liveHttpEngineBuilder != null
        ? _liveHttpEngineBuilder(policyProvider, _nowEpoch)
        : createPlatformHttpEngine(
            policyProvider: policyProvider,
            clock: _nowEpoch,
          );
    final guarded = GuardedHttpEngine(
      allowedHosts.isEmpty
          ? rawEngine
          : HostGuardedHttpEngine(
              rawEngine,
              allowedHosts: allowedHosts,
              requireSecure: requireSecure,
            ),
      requireSecure: requireSecure,
    );
    return AcademicClient(
      engine: guarded,
      decoder: const GbkTextDecoder(),
      secureStore: _liveSecureStore,
      clock: _nowEpoch,
      random: PlatformSecureRandom(),
    );
  }

  AcademicClient _makeWorkerLiveClient({
    required String workerUrl,
    required String apiKey,
    required List<String> allowedHosts,
    required bool requireSecure,
  }) {
    _liveAllowedHosts = List<String>.unmodifiable(allowedHosts);
    _liveRequireSecure = requireSecure;
    final rawEngine = WorkerSessionHttpEngine(
      workerBaseUrlProvider: () => workerUrl,
      apiKeyProvider: () => apiKey,
      client: _workerHttpClient,
    );
    final guarded = GuardedHttpEngine(
      allowedHosts.isEmpty
          ? rawEngine
          : HostGuardedHttpEngine(
              rawEngine,
              allowedHosts: allowedHosts,
              requireSecure: requireSecure,
            ),
      requireSecure: requireSecure,
    );
    return AcademicClient(
      engine: guarded,
      decoder: const GbkTextDecoder(),
      secureStore: _liveSecureStore,
      clock: _nowEpoch,
      random: PlatformSecureRandom(),
    );
  }

  Future<void> _refreshSavedSessionsFromLiveStore() async {
    try {
      final storeClient = _makeLiveClient(
        allowedHosts: const <String>[],
        requireSecure: false,
      );
      savedSessions = await storeClient.savedAccounts();
    } catch (_) {
      // 安全存储不可用时保持现有列表不崩溃
    }
  }

  Future<bool> _tryRestoreLiveSession({
    bool preserveCourseLiveActivity = false,
    bool preserveGlanceSnapshot = false,
  }) async {
    try {
      final probeClient = _makeLiveClient(
        allowedHosts: const <String>[],
        requireSecure: false,
      );
      savedSessions = await probeClient.savedAccounts();
      final active =
          await probeClient.activeSavedAccount() ?? savedSessions.firstOrNull;
      if (active == null) return false;
      return await _activateSavedSession(
        active,
        preserveCourseLiveActivity: preserveCourseLiveActivity,
        preserveGlanceSnapshot: preserveGlanceSnapshot,
      );
    } catch (_) {
      return false;
    }
  }

  // ===================== 长操作状态包络 =====================

  /// 统一的长操作状态包络：置位 [setFlag]、按需清空 [lastError] 并执行 [onStart]
  /// 中的额外复位后通知监听者；[body] 结束（含抛出异常）后复位标志并再次通知。
  Future<T> _runWithFlag<T>(
    void Function(bool value) setFlag,
    Future<T> Function() body, {
    bool clearError = false,
    VoidCallback? onStart,
  }) async {
    setFlag(true);
    if (clearError) lastError = null;
    onStart?.call();
    notifyListeners();
    try {
      return await body();
    } finally {
      setFlag(false);
      notifyListeners();
    }
  }

  /// [isBusy] 全局忙碌包络：支持嵌套重入（仅最外层结束时复位 [isBusy]），
  /// 总是清空 [lastError]，[resetSession] 时同时复位 [sessionExpired]。
  Future<T> _runBusy<T>(
    Future<T> Function() body, {
    bool resetSession = false,
    VoidCallback? onStart,
  }) async {
    _busyDepth += 1;
    isBusy = true;
    lastError = null;
    if (resetSession) sessionExpired = false;
    onStart?.call();
    notifyListeners();
    try {
      return await body();
    } finally {
      _busyDepth -= 1;
      if (_busyDepth <= 0) {
        _busyDepth = 0;
        isBusy = false;
      }
      notifyListeners();
    }
  }

  /// 切换到离线演示模式（回放 `demo.fixtures.json` + 选课/抢课本地沙盒）。
  /// 严格隔离：绝不向 `_prefs.selectedTerm` 写入演示学期，且保留 `_liveSecureStore` 已归档账号可见。
  Future<void> startDemoMode() => _startDemoMode(
        preserveCourseLiveActivity: false,
        preserveGlanceSnapshot: false,
      );

  Future<void> _startDemoMode({
    required bool preserveCourseLiveActivity,
    required bool preserveGlanceSnapshot,
  }) async {
    _stopGrabLoopInternal(
      endLiveActivity: false,
      pushGlanceSnapshot: false,
    );
    isBusy = true;
    isDemoMode = true;
    _demoSemesterStartByTerm.clear();
    pendingCaptcha = null;
    _pendingLoginClient = null;
    _pendingLoginContextKey = '';
    activeWorkerUrl = '';
    _activeWorkerApiKey = '';
    _resetAcademicSessionState(
      preserveCourseLiveActivity: preserveCourseLiveActivity,
      preserveGlanceSnapshot: preserveGlanceSnapshot,
    );
    await _prefs.setDemoMode(true);
    await _refreshSavedSessionsFromLiveStore();
    notifyListeners();

    try {
      final json =
          await _bundle.loadString('assets/fixtures/demo.fixtures.json');
      final fixtureEngine = FixtureHttpEngine.fromJson(json);
      final client = AcademicClient(
        engine: GuardedHttpEngine(fixtureEngine),
        decoder: const GbkTextDecoder(),
        secureStore: InMemorySecureStore(),
        clock: _nowEpoch,
        random: PlatformSecureRandom(),
      );
      _client = client;
      schoolId = demoSchoolId;
      schoolName = '演示高校';
      accountKey = demoAccountKey;
      studySystemId = 'zf';
      activeAcademicBaseUrl = demoAcademicBase;
      activeCasBaseUrl = demoCasBase;
      activeWorkerUrl = '';
      _activeWorkerApiKey = '';
      schedulePath = 'xskbcx';
      gradesPath = 'cjcx';

      final login = await client.loginCas(
        schoolId: demoSchoolId,
        accountKey: demoAccountKey,
        username: demoAccountKey,
        password: 'demo-password',
        casBaseUrl: demoCasBase,
        academicBaseUrl: demoAcademicBase,
      );
      identity = login.identity.merge(
        const StudentIdentity(
          name: '演示同学',
          studentId: demoAccountKey,
          department: '信息科学技术学院',
          className: '计科241',
        ),
      );
      final demoEntries = await client.loadSchedule(
        schoolId: demoSchoolId,
        accountKey: demoAccountKey,
        path: 'xskbcx',
      );
      schedule = Schedule(
        entries: demoEntries,
        practicalCourses: _demoPracticalCourses,
        studentInfo: identity,
        termId: '2025-2026-2',
      );
      gradeReport = await client.loadGrades(
        schoolId: demoSchoolId,
        accountKey: demoAccountKey,
        path: 'cjcx',
      );
      gradeSummary = client.summarize(gradeReport);
      exams = await client.loadExams(
        schoolId: demoSchoolId,
        accountKey: demoAccountKey,
        path: 'xskscx',
      );
      _syncTermsFromGrades(allowPrefsFallback: false);
      _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);
      if (_prefs.getString(_kUserCustomPeriodTimes) != '1') {
        periodTimes = IcsExport.defaultPeriodTimes;
      }
      customCourses = _prefs.loadCustomCourses('demo');
      scheduleOverrides = _prefs.loadScheduleOverrides('demo');
      sandboxCourses = _prefs.loadSandboxCourses('demo');
      freeSlotPeerTokens = _prefs.loadFreeSlotPeerTokens('demo');
      _initDemoSelectionSandbox();
      enrolledCourses = _demoEnrolledCourses;
      academicProgress = _demoAcademicProgress;
      planCoursesByCategory = _demoPlanCoursesByCategory;
      _hasLoadedCatalog = true;
      hasLoadedSchedule = true;
      _loadedScheduleTermId = scheduleTermId;
      hasLoadedGrades = true;
      hasLoadedExams = true;
      hasLoadedAcademicProgress = true;
      hasLoadedCourseCatalog = true;
      hasLoadedEnrolledCourses = true;
      _loadedEnrolledTermId = scheduleTermId;
      _hasLoadedClassroomFilters = true;
      _bindGrabSessionForCurrentContext();
      ai.syncScope(_scopeStorageKey);
      await _rescheduleNotificationsIfNeeded();
      await _pushGlanceSnapshot();

      statusMessage =
          '演示模式已就绪：${schedule.entries.length} 门课程、${gradeReport.grades.length} 门成绩、${exams.length} 场考试';
    } catch (error) {
      lastError = '加载演示夹具失败：$error';
      statusMessage = lastError!;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  void _initDemoSelectionSandbox() {
    selectionRoundClosed = false;
    selectionClosedMessage = '';
    courseScopes = const <CourseScope>[
      CourseScope(id: 'demo-core', name: '主修/专业选修（演示沙盒）', term: '2025-2026-2'),
      CourseScope(id: 'demo-ge', name: '通识选修课（演示沙盒）', term: '2025-2026-2'),
    ];
    selectedScopeId = 'demo-core';
    courseOffers = _allDemoOffers;
    sectionsByCourse = _allDemoSections;
    selectedCourses = <SelectedCourse>[
      const SelectedCourse(
        id: 'sel-1',
        courseId: 'CS301',
        sectionId: 'CS301-01',
        name: '编译原理与实践',
        teacher: '周维教授',
        time: '星期二第3-4节{1-16周}',
        location: '信息楼305',
      ),
    ];
  }

  static const List<PracticalCourse> _demoPracticalCourses = <PracticalCourse>[
    PracticalCourse(
      name: '软件工程综合课程设计',
      courseCode: 'SE390',
      teacher: '林峰副教授',
      credits: '2.0',
      weeksText: '第17-18周',
      category: '集中实践环节',
      assessment: '考查',
      summary: '软件工程综合课程设计(林峰副教授) 第17-18周 集中上机验收',
    ),
  ];

  static const List<EnrolledCourseEntry> _demoEnrolledCourses =
      <EnrolledCourseEntry>[
    EnrolledCourseEntry(
      courseCode: 'CS301',
      courseName: '编译原理与实践',
      teachingClass: '编译原理01班',
      teacher: '周维教授',
      credits: '3.5',
      scheduleText: '星期二第3-4节{1-16周}',
      location: '信息楼305',
      category: '专业核心课',
      selectionStatus: '已选',
      termId: '2025-2026-2',
    ),
    EnrolledCourseEntry(
      courseCode: 'SE390',
      courseName: '软件工程综合课程设计',
      teachingClass: '软工实践01班',
      teacher: '林峰副教授',
      credits: '2.0',
      scheduleText: '集中实践（第17-18周）',
      location: '智算中心',
      category: '集中实践环节',
      selectionStatus: '置课',
      termId: '2025-2026-2',
    ),
  ];

  static final AcademicProgressReport _demoAcademicProgress =
      AcademicProgressReport(
    officialGpa: '3.66',
    totalCourses: 42,
    passedCourses: 24,
    inProgressCourses: 6,
    unstudiedCourses: 12,
    failedCourses: 0,
    outsidePlanPassedCourses: 2,
    categories: const <CreditCategoryNode>[
      CreditCategoryNode(
        id: 'demo-major',
        name: '主修培养方案总学分',
        earnedCredits: 98.5,
        requiredCredits: 165.0,
        remainingCredits: 66.5,
      ),
      CreditCategoryNode(
        id: 'demo-compulsory',
        parentId: 'demo-major',
        name: '专业必修课',
        isLeaf: true,
        earnedCredits: 64.0,
        requiredCredits: 90.0,
        remainingCredits: 26.0,
      ),
      CreditCategoryNode(
        id: 'demo-elective',
        parentId: 'demo-major',
        name: '专业选修课',
        isLeaf: true,
        earnedCredits: 18.5,
        requiredCredits: 24.0,
        remainingCredits: 5.5,
      ),
      CreditCategoryNode(
        id: 'demo-ge',
        parentId: 'demo-major',
        name: '通识选修模块',
        isLeaf: true,
        earnedCredits: 16.0,
        requiredCredits: 16.0,
        remainingCredits: 0.0,
        passed: true,
      ),
    ],
  );

  static const Map<String, List<PlanCourseEntry>> _demoPlanCoursesByCategory =
      <String, List<PlanCourseEntry>>{
    'demo-compulsory': <PlanCourseEntry>[
      PlanCourseEntry(
        courseCode: 'CS201',
        courseName: '数据结构与算法',
        credits: '4.0',
        category: '专业必修课',
        status: PlanCourseStatus.passed,
        recommendedTerm: '2025-2026-1',
        maxScore: '93',
        gpa: '4.00',
      ),
      PlanCourseEntry(
        courseCode: 'CS301',
        courseName: '编译原理与实践',
        credits: '3.5',
        category: '专业必修课',
        status: PlanCourseStatus.inProgress,
        recommendedTerm: '2025-2026-2',
      ),
      PlanCourseEntry(
        courseCode: 'CS401',
        courseName: '分布式系统原理',
        credits: '3.0',
        category: '专业必修课',
        status: PlanCourseStatus.unstudied,
        recommendedTerm: '2026-2027-1',
      ),
    ],
    'demo-elective': <PlanCourseEntry>[
      PlanCourseEntry(
        courseCode: 'AI402',
        courseName: '深度学习与大模型系统',
        credits: '3.0',
        category: '专业选修课',
        status: PlanCourseStatus.unstudied,
        recommendedTerm: '2026-2027-1',
      ),
    ],
    'demo-ge': <PlanCourseEntry>[
      PlanCourseEntry(
        courseCode: 'GE108',
        courseName: '音乐审美与数字声学',
        credits: '2.0',
        category: '通识选修课',
        status: PlanCourseStatus.passed,
        recommendedTerm: '2025-2026-1',
        maxScore: '91',
        gpa: '4.00',
      ),
    ],
  };

  static const List<CampusOption> _demoCampuses = <CampusOption>[
    CampusOption(id: '', name: '全部校区'),
    CampusOption(id: '1', name: '东校区'),
    CampusOption(id: '2', name: '西校区'),
  ];

  static const List<RoomTypeOption> _demoRoomTypes = <RoomTypeOption>[
    RoomTypeOption(id: '', name: '全部类型'),
    RoomTypeOption(id: '001', name: '多媒体教室'),
    RoomTypeOption(id: '006', name: '普通教室'),
    RoomTypeOption(id: '002', name: '机房'),
    RoomTypeOption(id: 'study', name: '自习室'),
  ];

  static const List<EmptyClassroom> _demoEmptyClassrooms = <EmptyClassroom>[
    EmptyClassroom(
      id: 'r-101',
      code: 'MD-103',
      name: '明德楼103',
      building: '明德楼',
      type: '多媒体教室',
      seats: 120,
      examSeats: 60,
      campus: '东校区',
    ),
    EmptyClassroom(
      id: 'r-202',
      code: 'BX-305',
      name: '博学楼B305',
      building: '博学楼',
      type: '多媒体教室',
      seats: 90,
      examSeats: 45,
      campus: '西校区',
    ),
    EmptyClassroom(
      id: 'r-303',
      code: 'LIB-201',
      name: '图书馆自习室201',
      building: '图书馆',
      type: '自习室',
      seats: 160,
      examSeats: 80,
      campus: '东校区',
    ),
  ];

  static const List<CourseOffer> _allDemoOffers = <CourseOffer>[
    CourseOffer(
      id: 'CS301',
      name: '编译原理与实践',
      teacher: '周维教授 / 林峰副教授',
      time: '星期二第3-4节',
      location: '信息楼305',
      credit: '3.5',
      capacity: 60,
      selected: 52,
      scopeId: 'demo-core',
    ),
    CourseOffer(
      id: 'AI402',
      name: '深度学习与大模型系统',
      teacher: '沈思远教授',
      time: '星期四第5-6节',
      location: '智算中心201',
      credit: '3.0',
      capacity: 80,
      selected: 80,
      scopeId: 'demo-core',
    ),
    CourseOffer(
      id: 'GE108',
      name: '音乐审美与数字声学',
      teacher: '苏晴老师',
      time: '星期五第7-8节',
      location: '艺术楼102',
      credit: '2.0',
      capacity: 120,
      selected: 96,
      scopeId: 'demo-ge',
    ),
  ];

  static const Map<String, List<CourseSection>> _allDemoSections =
      <String, List<CourseSection>>{
    'CS301': <CourseSection>[
      CourseSection(
        id: 'CS301-01',
        courseId: 'CS301',
        name: '编译原理01班',
        teacher: '周维教授',
        time: '星期二第3-4节{1-16周}',
        location: '信息楼305',
        capacity: 60,
        selected: 52,
      ),
      CourseSection(
        id: 'CS301-02',
        courseId: 'CS301',
        name: '编译原理02班',
        teacher: '林峰副教授',
        time: '星期三第1-2节{1-16周}',
        location: '信息楼308',
        capacity: 60,
        selected: 60,
      ),
    ],
    'AI402': <CourseSection>[
      CourseSection(
        id: 'AI402-01',
        courseId: 'AI402',
        name: '大模型系统实验班',
        teacher: '沈思远教授',
        time: '星期四第5-6节{1-16周}',
        location: '智算中心201',
        capacity: 80,
        selected: 80,
      ),
    ],
    'GE108': <CourseSection>[
      CourseSection(
        id: 'GE108-01',
        courseId: 'GE108',
        name: '通识晚间班',
        teacher: '苏晴老师',
        time: '星期五第7-8节{2-16周(双)}',
        location: '艺术楼102',
        capacity: 120,
        selected: 96,
      ),
    ],
  };

  // ===================== 真实学校登录、验证码刷新与多账号 =====================

  static List<String> _deriveAllowedHosts(AccountProfile profile) {
    final set = <String>{...profile.allowedHosts};
    for (final raw in <String>[profile.academicBaseUrl, profile.casBaseUrl]) {
      final parsed = Urls.parseUrl(raw.trim());
      if (parsed != null && parsed.host.isNotEmpty) {
        set.add(
          parsed.port != (parsed.scheme == 'https' ? 443 : 80)
              ? '${parsed.scheme}://${parsed.host}:${parsed.port}'
              : parsed.host,
        );
      }
    }
    return set.toList(growable: false);
  }

  static List<String> _sanitizeRemoteAllowedHosts(Iterable<String> rawHosts) {
    final out = <String>{};
    for (final item in rawHosts) {
      final trimmed = item.trim();
      if (trimmed.isEmpty || trimmed.contains('*') || trimmed.contains('@')) {
        continue;
      }
      final expanded =
          trimmed.contains('://') ? trimmed : 'https://$trimmed';
      final parsed = Urls.parseUrl(expanded);
      if (parsed == null || parsed.userInfo != null || parsed.host.isEmpty) {
        continue;
      }
      final scheme = parsed.scheme.toLowerCase();
      if (scheme != 'http' && scheme != 'https') continue;
      out.add(trimmed);
    }
    return out.toList(growable: false);
  }

  /// 直连登录（按 `profile.casBaseUrl` 选择 CAS 或正方 `jwglxt` 原生 RSA 登录）。
  Future<bool> loginWithCredentials({
    required AccountProfile profile,
    required String username,
    required String password,
    String? captcha,
  }) async {
    stopGrabLoop();
    final acct = username.trim();
    if (acct.isEmpty || password.isEmpty) {
      lastError = '请输入学号与登录密码';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    final allowed = _deriveAllowedHosts(profile);
    if (allowed.isEmpty) {
      lastError = '学校教务地址无效，请填写以 http:// 或 https:// 开头的完整地址';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    return _runBusy(
      resetSession: true,
      onStart: () {
        if (captcha == null) {
          pendingCaptcha = null;
        }
      },
      () async {
        try {
          final contextKey =
              '${profile.schoolId}|$acct|${profile.academicBaseUrl.trim()}|${profile.casBaseUrl.trim()}';
          final AcademicClient liveClient;
          if (_pendingLoginClient != null &&
              _pendingLoginContextKey == contextKey &&
              captcha != null &&
              captcha.trim().isNotEmpty) {
            liveClient = _pendingLoginClient!;
          } else {
            liveClient = _makeLiveClient(
              allowedHosts: allowed,
              requireSecure: profile.requireSecure,
            );
            _pendingLoginClient = liveClient;
            _pendingLoginContextKey = contextKey;
          }

          final useCas = profile.casBaseUrl.trim().isNotEmpty;
          final result = useCas
              ? await liveClient.loginCas(
                  schoolId: profile.schoolId,
                  accountKey: acct,
                  username: acct,
                  password: password,
                  casBaseUrl: profile.casBaseUrl.trim(),
                  academicBaseUrl: profile.academicBaseUrl.trim(),
                  captcha: captcha,
                )
              : await liveClient.loginJwglxt(
                  schoolId: profile.schoolId,
                  accountKey: acct,
                  username: acct,
                  password: password,
                  academicBaseUrl: profile.academicBaseUrl.trim(),
                  captcha: captcha,
                );

          if (result.status == AcademicStatus.CAPTCHA_REQUIRED) {
            pendingCaptcha = result.captcha;
            lastError = result.message.isEmpty ? '请输入图片验证码完成安全校验' : result.message;
            statusMessage = lastError!;
            return false;
          }

          if (!result.isSuccess) {
            pendingCaptcha = result.captcha;
            lastError = result.message.isEmpty
                ? '登录未通过（${result.status.name}）'
                : '登录未通过（${result.status.name}）：${result.message}';
            statusMessage = lastError!;
            return false;
          }

          pendingCaptcha = null;
          _pendingLoginClient = null;
          _pendingLoginContextKey = '';

          final upgradedBase =
              await liveClient.activeSessionBaseUrl(profile.schoolId, acct);
          final effectiveBaseUrl =
              (upgradedBase != null && upgradedBase.trim().isNotEmpty)
                  ? upgradedBase.trim()
                  : profile.academicBaseUrl.trim();

          await _activateAuthenticatedLiveClient(
            liveClient: liveClient,
            profile: profile.copyWith(
              accountKey: acct,
              academicBaseUrl: effectiveBaseUrl,
              allowedHosts: allowed,
              studentName: result.identity.name,
              studentNumber: result.identity.studentId.isEmpty
                  ? acct
                  : result.identity.studentId,
              department: result.identity.department,
              className: result.identity.className,
            ),
            identityResult: result.identity,
            protocol: useCas ? 'cas' : 'jwglxt',
          );
          return true;
        } on AcademicException catch (error) {
          lastError = _formatAcademicFailure('登录', error);
          statusMessage = lastError!;
          return false;
        } catch (error) {
          lastError = '登录异常：$error';
          statusMessage = lastError!;
          return false;
        }
      },
    );
  }

  /// 点击刷新图片验证码（保持当前登录客户端会话并在服务端换取新验证码图片）。
  Future<void> refreshCaptcha({
    required AccountProfile profile,
    required String username,
    required String password,
  }) async {
    await loginWithCredentials(
      profile: profile,
      username: username,
      password: password,
      captcha: null,
    );
  }

  /// 内嵌浏览器完成 SSO / 扫码 / 滑块后接管 Cookie 会话。
  Future<bool> adoptBrowserCapture({
    required AccountProfile profile,
    required BrowserLoginCapture capture,
  }) async {
    stopGrabLoop();
    final allowed = _deriveAllowedHosts(profile);
    if (allowed.isEmpty || capture.cookies.isEmpty) {
      lastError = '未提取到有效教务 Cookie，请确认已在内嵌浏览器中登录成功';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    return _runBusy(
      resetSession: true,
      () async {
        try {
          final liveClient = _makeLiveClient(
            allowedHosts: allowed,
            requireSecure: profile.requireSecure,
          );
          final provisionalKey = profile.accountKey.trim().isEmpty
              ? 'web'
              : profile.accountKey.trim();
          final result = await liveClient.adoptBrowserSession(
            schoolId: profile.schoolId,
            accountKey: provisionalKey,
            academicBaseUrl: profile.academicBaseUrl.trim(),
            cookies: capture.cookies,
            username: profile.accountKey.trim(),
            browserUrl: capture.finalUrl,
          );
          if (!result.isSuccess && !result.isProvisional) {
            lastError = '接管浏览器会话失败：${result.message}';
            statusMessage = lastError!;
            return false;
          }

          final sessionBase = await liveClient.activeSessionBaseUrl(
            profile.schoolId,
            provisionalKey,
          );
          final upgradedBase =
              (sessionBase != null && sessionBase.trim().isNotEmpty)
                  ? sessionBase.trim()
                  : profile.academicBaseUrl.trim();

          final extractedStudentId = result.identity.studentId.trim();
          final resolvedKey =
              (profile.accountKey.trim().isEmpty && extractedStudentId.isNotEmpty)
                  ? extractedStudentId
                  : provisionalKey;

          if (resolvedKey != provisionalKey) {
            // 将临时 'web' 会话无网络开销迁移至提取出的真实学号键名下
            await liveClient.persistSession(
              SavedAccount(
                schoolId: profile.schoolId,
                accountKey: provisionalKey,
                protocol: 'browser',
                baseUrl: upgradedBase,
                username: resolvedKey,
              ),
            );
            final archive = SessionArchive(
              store: _liveSecureStore,
              service: 'dev.courselens.sessions',
            );
            final snapshotCookies =
                await archive.cookiesFor(profile.schoolId, provisionalKey);
            await liveClient.forgetAccount(profile.schoolId, provisionalKey);
            await archive.save(
              SavedAccount(
                schoolId: profile.schoolId,
                accountKey: resolvedKey,
                protocol: 'browser',
                baseUrl: upgradedBase,
                username: resolvedKey,
              ),
              snapshotCookies.isNotEmpty ? snapshotCookies : capture.cookies,
            );
            await liveClient.restoreSavedSessions();
          }

          await _activateAuthenticatedLiveClient(
            liveClient: liveClient,
            profile: profile.copyWith(
              accountKey: resolvedKey,
              academicBaseUrl: upgradedBase,
              allowedHosts: allowed,
              studentName: result.identity.name,
              studentNumber:
                  extractedStudentId.isEmpty ? resolvedKey : extractedStudentId,
              department: result.identity.department,
              className: result.identity.className,
            ),
            identityResult: result.identity,
            protocol: 'browser',
          );
          return true;
        } on AcademicException catch (error) {
          lastError = '接管失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return false;
        } catch (error) {
          lastError = '接管异常：$error';
          statusMessage = lastError!;
          return false;
        }
      },
    );
  }

  /// 根据任意用户输入的 Worker URL 查找已保存的网关配置（自动规范化匹配）。
  SavedWorkerGateway? savedGatewayForUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    try {
      final normalized = WorkerSessionHttpEngine.normalizeWorkerBaseUrl(trimmed);
      if (normalized.isEmpty) return null;
      final id = SavedWorkerGateway.deriveId(normalized);
      return savedWorkerGateways
          .where((g) => g.id == id || g.workerUrl == normalized)
          .firstOrNull;
    } catch (_) {
      return null;
    }
  }

  /// 当前输入的 Worker URL 是否已保存过可用的 API Key（根据脱敏尾号提示同步判断，供 UI 表单启用按钮）。
  bool hasSavedKeyHintForUrl(String rawUrl) =>
      savedGatewayForUrl(rawUrl)?.keyHint.isNotEmpty == true;

  /// 从独立 `dev.courselens.worker_gateways` 安全保险箱（或 Web 端显式授权存储）读取指定网关的 API Key。
  Future<String?> loadSavedWorkerApiKey(String rawWorkerUrl) async {
    final String normalized;
    try {
      normalized = WorkerSessionHttpEngine.normalizeWorkerBaseUrl(rawWorkerUrl);
    } catch (_) {
      return null;
    }
    if (normalized.isEmpty) return null;
    final id = SavedWorkerGateway.deriveId(normalized);
    try {
      final fromVault = await _workerGatewayVault.load('gateway', id);
      if (fromVault != null && fromVault.trim().isNotEmpty) {
        return fromVault.trim();
      }
    } catch (_) {
      // 安全存储不可用时回退检查 Web 端显式授权存储
    }
    if (kIsWeb && _prefs.webRememberWorkerApiKey) {
      final fromWebOptIn = _prefs.getWebOptInWorkerApiKey(id);
      if (fromWebOptIn != null && fromWebOptIn.trim().isNotEmpty) {
        return fromWebOptIn.trim();
      }
    }
    return null;
  }

  /// 离线或在线保存 `Worker 地址 + API Key` 到多网关列表（即使教务上游临时维护也能提前落盘，无需重复输入）。
  Future<SavedWorkerGateway?> saveWorkerGatewayConfig({
    required String workerUrl,
    String? apiKey,
    String label = '',
    String schoolId = '',
    String schoolName = '',
    String accountKey = '',
    String studentName = '',
    bool silent = false,
  }) async =>
      (await _saveWorkerGatewayConfig(
        workerUrl: workerUrl,
        apiKey: apiKey,
        label: label,
        schoolId: schoolId,
        schoolName: schoolName,
        accountKey: accountKey,
        studentName: studentName,
        silent: silent,
      ))
          ?.entry;

  /// 同 [saveWorkerGatewayConfig]，并返回本次提供的 API Key 是否未能落盘（`keyLost`）以及是否仍保留旧密钥（`retainedPreviousKey`）。
  Future<({SavedWorkerGateway entry, bool keyLost, bool retainedPreviousKey})?>
      _saveWorkerGatewayConfig({
    required String workerUrl,
    String? apiKey,
    String label = '',
    String schoolId = '',
    String schoolName = '',
    String accountKey = '',
    String studentName = '',
    bool silent = false,
  }) async {
    final String normalized;
    try {
      normalized = WorkerSessionHttpEngine.normalizeWorkerBaseUrl(workerUrl);
    } on AcademicException catch (error) {
      if (!silent) {
        lastError = 'Worker 地址无效（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }
    if (normalized.isEmpty) {
      if (!silent) {
        lastError = '请填写有状态 Cloudflare Worker 网关地址';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }

    final id = SavedWorkerGateway.deriveId(normalized);
    final existing = savedWorkerGateways
        .where((g) => g.id == id || g.workerUrl == normalized)
        .firstOrNull;

    final cleanProvidedKey = apiKey?.trim() ?? '';
    var providedKeyPersisted = false;
    if (cleanProvidedKey.isNotEmpty) {
      // 平台安全存储不可用时不崩溃，但 API Key 尾号提示只反映真正落盘的内容
      providedKeyPersisted = await _tryStoreOp(
        () => _workerGatewayVault.save('gateway', id, cleanProvidedKey),
      );
      if (kIsWeb && _prefs.webRememberWorkerApiKey) {
        final webPersisted = await _tryStoreOp(
          () => _prefs.putWebOptInWorkerApiKey(id, cleanProvidedKey),
        );
        if (webPersisted) providedKeyPersisted = true;
      }
    }
    final providedKeyLost =
        cleanProvidedKey.isNotEmpty && !providedKeyPersisted;

    final retainedKey = providedKeyPersisted
        ? ''
        : (await loadSavedWorkerApiKey(normalized) ?? '');
    final effectiveKey =
        providedKeyPersisted ? cleanProvidedKey : retainedKey;
    final hint = effectiveKey.isNotEmpty
        ? SavedWorkerGateway.maskApiKeyHint(effectiveKey)
        : (providedKeyLost ? '' : (existing?.keyHint ?? ''));

    final entry = SavedWorkerGateway(
      id: id,
      workerUrl: normalized,
      label: label.trim().isNotEmpty ? label.trim() : (existing?.label ?? ''),
      schoolId: schoolId.trim().isNotEmpty
          ? schoolId.trim()
          : (existing?.schoolId ?? ''),
      schoolName: schoolName.trim().isNotEmpty
          ? schoolName.trim()
          : (existing?.schoolName ?? ''),
      accountKey: accountKey.trim().isNotEmpty
          ? accountKey.trim()
          : (existing?.accountKey ?? ''),
      studentName: studentName.trim().isNotEmpty
          ? studentName.trim()
          : (existing?.studentName ?? ''),
      keyHint: hint,
      updatedAtEpochMs: _nowProvider().millisecondsSinceEpoch,
    );

    savedWorkerGateways = <SavedWorkerGateway>[
      entry,
      ...savedWorkerGateways
          .where((g) => g.id != id && g.workerUrl != normalized),
    ];
    await _prefs.saveWorkerGateways(savedWorkerGateways);
    await _prefs.setWorkerBaseUrl(normalized);

    final retainedPreviousKey = providedKeyLost && retainedKey.isNotEmpty;
    if (!silent) {
      if (providedKeyLost) {
        _warnWorkerKeyNotPersisted(
          entry,
          retainedPreviousKey: retainedPreviousKey,
        );
      } else {
        lastError = null;
        statusMessage =
            '已保存 Worker 网关：${entry.displayTitle}${hint.isNotEmpty ? "（API Key $hint）" : ""}';
        notifyListeners();
      }
    }
    return (
      entry: entry,
      keyLost: providedKeyLost,
      retainedPreviousKey: retainedPreviousKey,
    );
  }

  void _warnWorkerKeyNotPersisted(
    SavedWorkerGateway entry, {
    bool retainedPreviousKey = false,
  }) {
    lastError = retainedPreviousKey
        ? '已保存 Worker 网关：${entry.displayTitle}，但新 API Key 未能写入本机安全存储（仍保留旧密钥 ${entry.keyHint}），下次连接请确认或重新输入'
        : '已保存 Worker 网关：${entry.displayTitle}，但 API Key 未能写入本机安全存储，下次连接需重新输入';
    statusMessage = lastError!;
    notifyListeners();
  }

  /// 一键连接已保存的 Worker 网关（自动从安全存储读取 API Key）。
  Future<bool> connectSavedWorkerGateway(SavedWorkerGateway gateway) =>
      loginWithWorkerApiKey(
        workerUrl: gateway.workerUrl,
        apiKey: '',
        label: gateway.label,
        preferredSchoolId: gateway.schoolId,
        preferredSchoolName: gateway.schoolName,
      );

  /// 删除某条已保存的 Worker 网关配置及其关联的 API Key。
  Future<void> removeWorkerGateway(String gatewayId) async {
    final target =
        savedWorkerGateways.where((g) => g.id == gatewayId).firstOrNull;
    final keyForgotten = await _tryStoreOp(
      () => _workerGatewayVault.forget('gateway', gatewayId),
    );
    await _prefs.deleteWebOptInWorkerApiKey(gatewayId);
    savedWorkerGateways = savedWorkerGateways
        .where((g) => g.id != gatewayId)
        .toList(growable: false);
    await _prefs.saveWorkerGateways(savedWorkerGateways);

    if (target != null &&
        !isDemoMode &&
        activeWorkerUrl.trim() == target.workerUrl.trim()) {
      await startDemoMode();
    } else if (keyForgotten) {
      statusMessage = '已移除已保存的 Worker 网关配置';
      notifyListeners();
    }
    if (!keyForgotten) {
      _reportSecureStoreFailures(
        '已移除 Worker 网关配置，但未能从本机安全存储删除其 API Key',
      );
    }
  }

  /// 切换 Web 端显式授权记住 Worker API Key（关闭时立即擦除所有浏览器侧持久化 API Key）。
  Future<void> updateWebRememberWorkerApiKey(bool enabled) async {
    await _prefs.setWebRememberWorkerApiKey(enabled);
    if (enabled &&
        activeWorkerUrl.trim().isNotEmpty &&
        _activeWorkerApiKey.trim().isNotEmpty) {
      await _prefs.putWebOptInWorkerApiKey(
        SavedWorkerGateway.deriveId(activeWorkerUrl.trim()),
        _activeWorkerApiKey.trim(),
      );
    }
    statusMessage = enabled
        ? '已开启在此浏览器记住可吊销的 Worker API Key（教务原始密码与 Cookie 仍严禁落盘）'
        : '已关闭并清除浏览器保存的所有 Worker API Key';
    notifyListeners();
  }

  /// 通过部署了有状态会话网关的 Cloudflare Worker + API Key 登录（支持留空 `apiKey` 自动复用已存密钥）。
  Future<bool> loginWithWorkerApiKey({
    required String workerUrl,
    String apiKey = '',
    String label = '',
    String? preferredSchoolId,
    String? preferredSchoolName,
  }) async {
    stopGrabLoop();
    final trimmedUrl = workerUrl.trim();
    if (trimmedUrl.isEmpty) {
      lastError = '请填写有状态 Cloudflare Worker 网关地址';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    final String normalizedWorkerUrl;
    try {
      normalizedWorkerUrl =
          WorkerSessionHttpEngine.normalizeWorkerBaseUrl(trimmedUrl);
    } on AcademicException catch (error) {
      lastError = 'Worker 地址无效（${error.status.name}）：${error.message}';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    final providedKey = apiKey.trim();
    final resolvedKey = providedKey.isNotEmpty
        ? providedKey
        : (await loadSavedWorkerApiKey(normalizedWorkerUrl) ?? '');
    if (resolvedKey.isEmpty) {
      lastError = '请填写 Worker API Key（首次连接保存后，后续免重复输入）';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    return _runBusy(
      resetSession: true,
      onStart: () {
        pendingCaptcha = null;
      },
      () async {
        try {
          final remote = await WorkerSessionHttpEngine.fetchRemoteSession(
            workerBaseUrl: normalizedWorkerUrl,
            apiKey: resolvedKey,
            offline: false,
            client: _workerHttpClient,
          );
          await _prefs.setWorkerBaseUrl(normalizedWorkerUrl);

          final matchedPreset = SchoolPresetRegistry.match(url: remote.baseUrl);
          final parsedHost = Urls.parseUrl(remote.baseUrl)?.host ?? '';
          final prefId = (preferredSchoolId ?? '').trim();
          final prefName = (preferredSchoolName ?? '').trim();
          final resolvedSchoolId = matchedPreset != null
              ? matchedPreset.profile.schoolId
              : (prefId.isNotEmpty
                  ? prefId
                  : (parsedHost.isNotEmpty
                      ? SchoolPresetRegistry.deriveSchoolIdFromUrl(remote.baseUrl)
                      : 'worker'));
          final resolvedSchoolName = matchedPreset != null
              ? matchedPreset.profile.schoolName
              : (prefName.isNotEmpty
                  ? prefName
                  : (parsedHost.isNotEmpty ? parsedHost : 'Worker 托管教务'));

          final resolvedAccountKey = remote.identity.studentId.trim().isNotEmpty
              ? remote.identity.studentId.trim()
              : (remote.username.trim().isNotEmpty
                  ? remote.username.trim()
                  : 'worker');

          final remoteAllowed = _sanitizeRemoteAllowedHosts(remote.allowedHosts);
          final mergedSeedHosts = <String>{
            if (matchedPreset != null) ...matchedPreset.profile.allowedHosts,
            ...remoteAllowed,
          }.toList(growable: false);

          final profile = AccountProfile(
            schoolId: resolvedSchoolId,
            schoolName: resolvedSchoolName,
            accountKey: resolvedAccountKey,
            academicBaseUrl: remote.baseUrl,
            casBaseUrl: remote.casBaseUrl,
            workerUrl: normalizedWorkerUrl,
            allowedHosts: mergedSeedHosts,
            systemId: remote.system.name,
            requireSecure: remote.requireSecure ||
                remote.baseUrl.toLowerCase().startsWith('https://'),
            studentName: remote.identity.name,
            studentNumber: remote.identity.studentId.isEmpty
                ? resolvedAccountKey
                : remote.identity.studentId,
            department: remote.identity.department,
            className: remote.identity.className,
          );

          final allowed = _deriveAllowedHosts(profile);
          if (allowed.isEmpty) {
            lastError = 'Worker 返回的教务系统根地址无效：${remote.baseUrl}';
            statusMessage = lastError!;
            return false;
          }

          _activeWorkerApiKey = resolvedKey;
          final savedGateway = await _saveWorkerGatewayConfig(
            workerUrl: normalizedWorkerUrl,
            apiKey: resolvedKey,
            label: label,
            schoolId: resolvedSchoolId,
            schoolName: resolvedSchoolName,
            accountKey: resolvedAccountKey,
            studentName: remote.identity.name,
            silent: true,
          );

          final liveClient = _makeWorkerLiveClient(
            workerUrl: normalizedWorkerUrl,
            apiKey: resolvedKey,
            allowedHosts: allowed,
            requireSecure: profile.requireSecure,
          );

          try {
            await liveClient.saveWorkerApiKey(
              resolvedSchoolId,
              resolvedAccountKey,
              resolvedKey,
            );
          } on AcademicException catch (_) {
            // 安全存储不可用时保持当前运行期可用，不阻断当次登录
          }

          await liveClient.bindRemoteManagedSession(
            schoolId: resolvedSchoolId,
            accountKey: resolvedAccountKey,
            academicBaseUrl: remote.baseUrl,
            username: remote.username.trim().isNotEmpty
                ? remote.username.trim()
                : resolvedAccountKey,
          );

          await _activateAuthenticatedLiveClient(
            liveClient: liveClient,
            profile: profile.copyWith(allowedHosts: allowed),
            identityResult: remote.identity,
            protocol: 'worker',
          );
          if (savedGateway != null && savedGateway.keyLost) {
            _warnWorkerKeyNotPersisted(
              savedGateway.entry,
              retainedPreviousKey: savedGateway.retainedPreviousKey,
            );
          }
          return true;
        } on AcademicException catch (error) {
          // 若用户填写了有效格式的 URL 与新 API Key，但仅因教务上游临时维护/需要重新扫码失败（非 API Key 错误），
          // 依然把网关地址与密钥预存下来，免去下次重复输入。
          if (providedKey.isNotEmpty &&
              error.status != AcademicStatus.INVALID_CREDENTIALS &&
              error.status != AcademicStatus.UNTRUSTED_URL) {
            await saveWorkerGatewayConfig(
              workerUrl: normalizedWorkerUrl,
              apiKey: providedKey,
              label: label,
              silent: true,
            );
          }
          lastError = 'Worker 连接失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return false;
        } catch (error) {
          lastError = 'Worker 连接异常：$error';
          statusMessage = lastError!;
          return false;
        }
      },
    );
  }

  Future<void> _activateAuthenticatedLiveClient({
    required AcademicClient liveClient,
    required AccountProfile profile,
    required StudentIdentity identityResult,
    required String protocol,
    bool allowNetworkProbe = true,
    String savedScheduleTermId = '',
    bool preserveCourseLiveActivity = false,
    bool preserveGlanceSnapshot = false,
  }) async {
    // 严格在切入实连会话前清空一切旧会话或演示模式遗留状态，杜绝污染
    _resetAcademicSessionState(
      preserveCourseLiveActivity: preserveCourseLiveActivity,
      preserveGlanceSnapshot: preserveGlanceSnapshot,
    );

    _client = liveClient;
    isDemoMode = false;
    await _prefs.setDemoMode(false);

    schoolId = profile.schoolId;
    schoolName = profile.schoolName;
    accountKey = profile.accountKey;
    identity = identityResult.merge(
      StudentIdentity(
        name: profile.studentName,
        studentId: profile.studentNumber.isEmpty
            ? profile.accountKey
            : profile.studentNumber,
        department: profile.department,
        className: profile.className,
      ),
    );
    activeAcademicBaseUrl = profile.academicBaseUrl.trim();
    activeCasBaseUrl = profile.casBaseUrl.trim();
    activeWorkerUrl = protocol == 'worker' ? profile.workerUrl.trim() : '';
    if (protocol != 'worker') {
      _activeWorkerApiKey = '';
    }
    schedulePath = profile.schedulePath;
    gradesPath = profile.gradesPath;

    final sessionBase =
        await liveClient.activeSessionBaseUrl(schoolId, accountKey);
    if (sessionBase != null && sessionBase.trim().isNotEmpty) {
      activeAcademicBaseUrl = sessionBase.trim();
    }

    final declaredSystem = AcademicSystem.fromIdOrAuto(profile.systemId);
    var detectedSys =
        declaredSystem == AcademicSystem.AUTO ? '' : declaredSystem.id;
    if (detectedSys.isEmpty && allowNetworkProbe) {
      final probed = await liveClient.probeStudySystem(
        schoolId: schoolId,
        academicBaseUrl: activeAcademicBaseUrl,
      );
      if (probed != null) {
        detectedSys = probed.systemId.toLowerCase();
        if (probed.baseUrl.isNotEmpty) {
          activeAcademicBaseUrl = probed.baseUrl;
        }
      }
    }
    studySystemId = detectedSys;

    final preferredTerm = savedScheduleTermId.trim().isNotEmpty
        ? savedScheduleTermId.trim()
        : (_prefs.selectedTerm?.trim() ?? '');
    if (preferredTerm.isNotEmpty) {
      scheduleTermId = preferredTerm;
    }

    customCourses = _prefs.loadCustomCourses(_scopeStorageKey);
    scheduleOverrides = _prefs.loadScheduleOverrides(_scopeStorageKey);
    sandboxCourses = _prefs.loadSandboxCourses(_scopeStorageKey);
    freeSlotPeerTokens = _prefs.loadFreeSlotPeerTokens(_scopeStorageKey);
    _bindGrabSessionForCurrentContext();
    ai.syncScope(_scopeStorageKey);

    // 优先秒级回填该账号已有本地缓存（0 网络开销）
    _hydrateAllFromLocalCache();

    await _syncSavedProfileAndArchive(
      liveClient: liveClient,
      baseProfile: profile,
      protocol: protocol,
    );

    if (hasLoadedSchedule) {
      await _rescheduleNotificationsIfNeeded();
    }
    if (hasLoadedSchedule || customCourses.isNotEmpty || exams.isNotEmpty) {
      unawaited(_pushGlanceSnapshot());
    }

    // 仅按需加载当前停留标签页所需数据（设置页登录时零多余业务请求）
    await ensureTabLoaded(selectedTabIndex);
    await _pushGlanceSnapshot();

    if (lastError == null && statusMessage.trim().isEmpty) {
      final displayUser =
          identity.name.trim().isNotEmpty ? identity.name.trim() : accountKey;
      statusMessage = hasLoadedSchedule
          ? '已就绪（$schoolName · $displayUser，课表 ${schedule.entries.length} 门）'
          : '已连接 $schoolName（$displayUser），切换至对应页面时按需加载数据';
    }
  }

  /// 从本地缓存一次性秒级回填该账号所有已缓存模块（仅读本地存储，0 网络请求）。
  void _hydrateAllFromLocalCache() {
    if (isDemoMode) return;
    final scope = _scopeStorageKey;

    final cachedCatalog = _cache.readCatalog(scope);
    if (cachedCatalog != null) {
      _applyStudyCatalog(cachedCatalog.value, persistPrefs: false);
      _hasLoadedCatalog = true;
      _cacheUpdatedAtMs[_cacheTimestampKey(AcademicCacheKind.catalog)] =
          cachedCatalog.cachedAtMs;
    }

    _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);

    final cachedSchedule = _cache.readSchedule(scope, scheduleTermId);
    if (cachedSchedule != null) {
      schedule = cachedSchedule.value;
      if (scheduleTermId.isEmpty && schedule.termId.trim().isNotEmpty) {
        scheduleTermId = schedule.termId.trim();
      }
      if (schedule.studentInfo != null && !schedule.studentInfo!.isEmpty) {
        identity = schedule.studentInfo!.merge(identity);
      }
      _applyMatchedBellPresetIfNeeded(persistPrefs: false);
      hasLoadedSchedule = true;
      _loadedScheduleTermId = scheduleTermId;
      _cacheUpdatedAtMs[_cacheTimestampKey(
        AcademicCacheKind.schedule,
        subKey: scheduleTermId,
      )] = cachedSchedule.cachedAtMs;
    }

    final cachedGrades = _cache.readGrades(scope);
    if (cachedGrades != null) {
      gradeReport = cachedGrades.value;
      gradeSummary = GradeMath.summarize(gradeReport);
      _syncTermsFromGrades(allowPrefsFallback: true);
      hasLoadedGrades = true;
      _cacheUpdatedAtMs[_cacheTimestampKey(AcademicCacheKind.grades)] =
          cachedGrades.cachedAtMs;
    }

    final cachedExams = _cache.readExams(scope);
    if (cachedExams != null) {
      exams = cachedExams.value;
      _syncTermsFromGrades(allowPrefsFallback: true);
      hasLoadedExams = true;
      _cacheUpdatedAtMs[_cacheTimestampKey(AcademicCacheKind.exams)] =
          cachedExams.cachedAtMs;
    }

    final cachedProgress = _cache.readAcademicProgress(scope);
    if (cachedProgress != null) {
      academicProgress = cachedProgress.value;
      hasLoadedAcademicProgress = true;
      _cacheUpdatedAtMs[_cacheTimestampKey(AcademicCacheKind.academicProgress)] =
          cachedProgress.cachedAtMs;
      final hydratedPlans = <String, List<PlanCourseEntry>>{};
      for (final node in cachedProgress.value.categories) {
        if (!node.isLeaf) continue;
        final cachedPlan = _cache.readPlanCourses(scope, node.id);
        if (cachedPlan != null) {
          hydratedPlans[node.id] = cachedPlan.value;
          _cacheUpdatedAtMs[_cacheTimestampKey(
            AcademicCacheKind.planCourses,
            subKey: node.id,
          )] = cachedPlan.cachedAtMs;
        }
      }
      if (hydratedPlans.isNotEmpty) {
        planCoursesByCategory = hydratedPlans;
      }
    }

    final cachedEnrolled = _cache.readEnrolledCourses(scope, scheduleTermId);
    if (cachedEnrolled != null) {
      enrolledCourses = cachedEnrolled.value;
      hasLoadedEnrolledCourses = true;
      _loadedEnrolledTermId = scheduleTermId;
      _cacheUpdatedAtMs[_cacheTimestampKey(
        AcademicCacheKind.enrolledCourses,
        subKey: scheduleTermId,
      )] = cachedEnrolled.cachedAtMs;
    }

    final cachedFilters = _cache.readClassroomFilters(scope);
    if (cachedFilters != null && !cachedFilters.value.isEmpty) {
      if (cachedFilters.value.campuses.isNotEmpty) {
        availableCampuses = cachedFilters.value.campuses;
      }
      if (cachedFilters.value.roomTypes.isNotEmpty) {
        availableRoomTypes = cachedFilters.value.roomTypes;
      }
      _hasLoadedClassroomFilters = true;
      _cacheUpdatedAtMs[_cacheTimestampKey(AcademicCacheKind.classroomFilters)] =
          cachedFilters.cachedAtMs;
    }

    _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);
  }

  Future<void> _syncSavedProfileAndArchive({
    required AcademicClient liveClient,
    required AccountProfile baseProfile,
    required String protocol,
  }) async {
    final sessionBase =
        await liveClient.activeSessionBaseUrl(schoolId, accountKey);
    if (sessionBase != null && sessionBase.trim().isNotEmpty) {
      activeAcademicBaseUrl = sessionBase.trim();
    }

    final enrichedProfile = baseProfile.copyWith(
      accountKey: accountKey,
      academicBaseUrl: activeAcademicBaseUrl,
      casBaseUrl: activeCasBaseUrl,
      workerUrl: protocol == 'worker' ? activeWorkerUrl : '',
      systemId: AcademicSystem.fromIdOrAuto(studySystemId).name,
      studentName: identity.name,
      studentNumber:
          identity.studentId.isEmpty ? accountKey : identity.studentId,
      department: identity.department,
      className: identity.className,
    );
    final updatedProfiles = <AccountProfile>[
      enrichedProfile,
      ...profiles.where((p) => p.compositeId != enrichedProfile.compositeId),
    ];
    profiles = updatedProfiles;
    await _prefs.saveAccounts(updatedProfiles);
    await _prefs.setActiveCompositeId(enrichedProfile.compositeId);

    if (protocol == 'worker' && activeWorkerUrl.isNotEmpty) {
      await saveWorkerGatewayConfig(
        workerUrl: activeWorkerUrl,
        apiKey: _activeWorkerApiKey.isEmpty ? null : _activeWorkerApiKey,
        schoolId: schoolId,
        schoolName: schoolName,
        accountKey: accountKey,
        studentName: identity.name,
        silent: true,
      );
    }

    try {
      await liveClient.persistSession(
        SavedAccount(
          schoolId: schoolId,
          accountKey: accountKey,
          protocol: protocol,
          baseUrl: activeAcademicBaseUrl,
          casBaseUrl: activeCasBaseUrl,
          workerUrl: protocol == 'worker' ? activeWorkerUrl : '',
          username:
              identity.studentId.isEmpty ? accountKey : identity.studentId,
          systemId: studySystemId,
          schedulePath: schedulePath,
          gradesPath: gradesPath,
          scheduleTermId: scheduleTermId,
        ),
      );
      savedSessions = await liveClient.savedAccounts();
    } catch (_) {}
  }

  /// 课表或校历首次按需拉取补全学籍信息 / 学期后，静默回写归档以便下次冷启动零网络秒开。
  Future<void> _persistEnrichedAccountMetadata() async {
    final client = _client;
    if (isDemoMode || client == null) return;
    final currentProfile = profiles
        .where((p) => p.schoolId == schoolId && p.accountKey == accountKey)
        .firstOrNull;
    if (currentProfile == null) return;
    final protocol = activeWorkerUrl.trim().isNotEmpty
        ? 'worker'
        : (activeCasBaseUrl.trim().isNotEmpty ? 'cas' : 'jwglxt');
    final existingSaved = savedSessions
        .where((s) => s.schoolId == schoolId && s.accountKey == accountKey)
        .firstOrNull;
    await _syncSavedProfileAndArchive(
      liveClient: client,
      baseProfile: currentProfile,
      protocol: existingSaved?.protocol ?? protocol,
    );
  }

  Future<bool> activateSavedSession(
    SavedAccount saved, {
    bool optimistic = true,
  }) =>
      _activateSavedSession(
        saved,
        optimistic: optimistic,
        preserveCourseLiveActivity: false,
        preserveGlanceSnapshot: false,
      );

  Future<bool> _activateSavedSession(
    SavedAccount saved, {
    bool optimistic = true,
    bool preserveCourseLiveActivity = false,
    bool preserveGlanceSnapshot = false,
  }) async {
    stopGrabLoop();
    final matchedPreset = SchoolPresetRegistry.match(
      schoolId: saved.schoolId,
      url: saved.baseUrl,
    );
    final matchingProfile = profiles
            .where(
              (p) =>
                  p.schoolId == saved.schoolId &&
                  p.accountKey == saved.accountKey,
            )
            .firstOrNull ??
        AccountProfile(
          schoolId: saved.schoolId,
          schoolName: matchedPreset?.profile.schoolName ??
              (saved.baseUrl.trim().isNotEmpty
                  ? SchoolPresetRegistry.deriveSchoolNameFromUrl(saved.baseUrl)
                  : saved.schoolId.toUpperCase()),
          accountKey: saved.accountKey,
          academicBaseUrl: saved.baseUrl,
          casBaseUrl: saved.casBaseUrl,
          workerUrl: saved.workerUrl,
          allowedHosts:
              matchedPreset?.profile.allowedHosts ?? const <String>[],
          systemId: AcademicSystem.fromIdOrAuto(saved.systemId).name,
          requireSecure: saved.baseUrl.toLowerCase().startsWith('https://'),
          schedulePath: saved.schedulePath,
          gradesPath: saved.gradesPath,
        );

    if (saved.protocol == 'worker') {
      final resolvedWorkerUrl = saved.workerUrl.trim().isNotEmpty
          ? saved.workerUrl.trim()
          : (matchingProfile.workerUrl.trim().isNotEmpty
              ? matchingProfile.workerUrl.trim()
              : _prefs.workerBaseUrl.trim());
      if (resolvedWorkerUrl.isEmpty) {
        sessionExpired = true;
        lastError = '已归档账号缺少 Worker 网关地址，请在「设置」重新填写连接';
        statusMessage = lastError!;
        notifyListeners();
        return false;
      }

      return _runBusy(
        resetSession: true,
        () async {
          try {
            final normalizedWorkerUrl =
                WorkerSessionHttpEngine.normalizeWorkerBaseUrl(resolvedWorkerUrl);
            final keyReader = _makeLiveClient(
              allowedHosts: const <String>[],
              requireSecure: false,
            );
            final savedApiKey =
                await loadSavedWorkerApiKey(normalizedWorkerUrl) ??
                    await keyReader.loadWorkerApiKey(
                      saved.schoolId,
                      saved.accountKey,
                    );
            if (savedApiKey == null || savedApiKey.trim().isEmpty) {
              sessionExpired = true;
              lastError = '未找到已保存的 Worker API Key，请在「设置」重新填写 API Key 连接';
              statusMessage = lastError!;
              return false;
            }

            _activeWorkerApiKey = savedApiKey.trim();

            final localBaseUrl = saved.baseUrl.trim().isNotEmpty
                ? saved.baseUrl.trim()
                : matchingProfile.academicBaseUrl.trim();
            final localSystem = AcademicSystem.fromIdOrAuto(
              saved.systemId.trim().isNotEmpty
                  ? saved.systemId
                  : matchingProfile.systemId,
            );
            final localProfile = matchingProfile.copyWith(
              academicBaseUrl: localBaseUrl,
              workerUrl: normalizedWorkerUrl,
              systemId: localSystem.name,
              requireSecure: matchingProfile.requireSecure ||
                  localBaseUrl.toLowerCase().startsWith('https://'),
            );
            final localAllowed = _deriveAllowedHosts(localProfile);
            final canRestoreOptimistically = optimistic &&
                localBaseUrl.isNotEmpty &&
                localAllowed.isNotEmpty &&
                localSystem != AcademicSystem.AUTO;

            if (canRestoreOptimistically) {
              final liveClient = _makeWorkerLiveClient(
                workerUrl: normalizedWorkerUrl,
                apiKey: savedApiKey.trim(),
                allowedHosts: localAllowed,
                requireSecure: localProfile.requireSecure,
              );
              await liveClient.bindRemoteManagedSession(
                schoolId: saved.schoolId,
                accountKey: saved.accountKey,
                academicBaseUrl: localBaseUrl,
                username: saved.username.trim().isNotEmpty
                    ? saved.username.trim()
                    : saved.accountKey,
              );
              await liveClient.setActiveAccount(saved.schoolId, saved.accountKey);
              final cachedIdentity = StudentIdentity(
                name: matchingProfile.studentName.isEmpty
                    ? saved.username
                    : matchingProfile.studentName,
                studentId: matchingProfile.studentNumber.isEmpty
                    ? saved.accountKey
                    : matchingProfile.studentNumber,
                department: matchingProfile.department,
                className: matchingProfile.className,
              );
              await _activateAuthenticatedLiveClient(
                liveClient: liveClient,
                profile: localProfile.copyWith(allowedHosts: localAllowed),
                identityResult: cachedIdentity,
                protocol: 'worker',
                allowNetworkProbe: false,
                savedScheduleTermId: saved.scheduleTermId,
                preserveCourseLiveActivity: preserveCourseLiveActivity,
                preserveGlanceSnapshot: preserveGlanceSnapshot,
              );
              return true;
            }

            // 归档缺少完整元信息或显式要求在线核验时，请求一次 /v1/session 补齐元数据；
            // 若离线/不可达且本地已有教务根地址，则降级绑定本地缓存态，绝不误退回演示模式。
            final WorkerRemoteSessionInfo remote;
            try {
              remote = await WorkerSessionHttpEngine.fetchRemoteSession(
                workerBaseUrl: normalizedWorkerUrl,
                apiKey: savedApiKey.trim(),
                offline: false,
                client: _workerHttpClient,
              );
            } on AcademicException catch (netErr) {
              if (netErr.status == AcademicStatus.NETWORK_RETRYABLE &&
                  localBaseUrl.isNotEmpty &&
                  localAllowed.isNotEmpty) {
                final fallbackSys = _inferSystemIdFallback(
                  declaredSystemId: localProfile.systemId,
                  schoolId: saved.schoolId,
                  baseUrl: localBaseUrl,
                );
                final fallbackProfile = localProfile.copyWith(
                  allowedHosts: localAllowed,
                  systemId: fallbackSys.isEmpty
                      ? localProfile.systemId
                      : AcademicSystem.fromIdOrAuto(fallbackSys).name,
                );
                final liveClient = _makeWorkerLiveClient(
                  workerUrl: normalizedWorkerUrl,
                  apiKey: savedApiKey.trim(),
                  allowedHosts: localAllowed,
                  requireSecure: fallbackProfile.requireSecure,
                );
                await liveClient.bindRemoteManagedSession(
                  schoolId: saved.schoolId,
                  accountKey: saved.accountKey,
                  academicBaseUrl: localBaseUrl,
                  username: saved.username.trim().isNotEmpty
                      ? saved.username.trim()
                      : saved.accountKey,
                );
                await liveClient.setActiveAccount(
                  saved.schoolId,
                  saved.accountKey,
                );
                final cachedIdentity = StudentIdentity(
                  name: matchingProfile.studentName.isEmpty
                      ? saved.username
                      : matchingProfile.studentName,
                  studentId: matchingProfile.studentNumber.isEmpty
                      ? saved.accountKey
                      : matchingProfile.studentNumber,
                  department: matchingProfile.department,
                  className: matchingProfile.className,
                );
                await _activateAuthenticatedLiveClient(
                  liveClient: liveClient,
                  profile: fallbackProfile,
                  identityResult: cachedIdentity,
                  protocol: 'worker',
                  allowNetworkProbe: false,
                  savedScheduleTermId: saved.scheduleTermId,
                  preserveCourseLiveActivity: preserveCourseLiveActivity,
                  preserveGlanceSnapshot: preserveGlanceSnapshot,
                );
                _recordNetworkUnreachable(netErr);
                if (!optimistic) {
                  lastError = _formatAcademicFailure(
                    '连接云端 Worker',
                    netErr,
                    cachedAgeLabel: formatCacheAgeLabel(
                      AcademicCacheKind.schedule,
                      subKey: scheduleTermId,
                    ),
                  );
                  statusMessage = lastError!;
                }
                return true;
              }
              rethrow;
            }
            final effectiveBaseUrl = remote.baseUrl.trim().isNotEmpty
                ? remote.baseUrl.trim()
                : localBaseUrl;
            final remoteAllowed = _sanitizeRemoteAllowedHosts(remote.allowedHosts);
            final updatedProfile = matchingProfile.copyWith(
              academicBaseUrl: effectiveBaseUrl,
              casBaseUrl: remote.casBaseUrl.trim().isNotEmpty
                  ? remote.casBaseUrl.trim()
                  : matchingProfile.casBaseUrl,
              workerUrl: normalizedWorkerUrl,
              allowedHosts: <String>{
                ...matchingProfile.allowedHosts,
                ...remoteAllowed,
              }.toList(growable: false),
              systemId: remote.system != AcademicSystem.AUTO
                  ? remote.system.name
                  : matchingProfile.systemId,
              requireSecure: remote.requireSecure ||
                  effectiveBaseUrl.toLowerCase().startsWith('https://'),
            );
            final workerAllowed = _deriveAllowedHosts(updatedProfile);
            if (workerAllowed.isEmpty) {
              lastError = 'Worker 返回的教务系统地址无效';
              statusMessage = lastError!;
              return false;
            }

            final liveClient = _makeWorkerLiveClient(
              workerUrl: normalizedWorkerUrl,
              apiKey: savedApiKey.trim(),
              allowedHosts: workerAllowed,
              requireSecure: updatedProfile.requireSecure,
            );
            await liveClient.bindRemoteManagedSession(
              schoolId: saved.schoolId,
              accountKey: saved.accountKey,
              academicBaseUrl: effectiveBaseUrl,
              username: remote.username.trim().isNotEmpty
                  ? remote.username.trim()
                  : saved.username,
            );
            await liveClient.setActiveAccount(saved.schoolId, saved.accountKey);
            final mergedIdentity = remote.identity.merge(
              StudentIdentity(
                name: matchingProfile.studentName.isEmpty
                    ? saved.username
                    : matchingProfile.studentName,
                studentId: matchingProfile.studentNumber.isEmpty
                    ? saved.accountKey
                    : matchingProfile.studentNumber,
                department: matchingProfile.department,
                className: matchingProfile.className,
              ),
            );
            await _activateAuthenticatedLiveClient(
              liveClient: liveClient,
              profile: updatedProfile.copyWith(allowedHosts: workerAllowed),
              identityResult: mergedIdentity,
              protocol: 'worker',
              savedScheduleTermId: saved.scheduleTermId,
              preserveCourseLiveActivity: preserveCourseLiveActivity,
              preserveGlanceSnapshot: preserveGlanceSnapshot,
            );
            return true;
          } on AcademicException catch (e) {
            if (e.status == AcademicStatus.SESSION_EXPIRED ||
                e.status == AcademicStatus.INVALID_CREDENTIALS) {
              sessionExpired = true;
            }
            lastError = _formatAcademicFailure('恢复 Worker 托管会话', e);
            statusMessage = lastError!;
            return false;
          } catch (e) {
            lastError = '恢复 Worker 托管会话异常：$e';
            statusMessage = lastError!;
            return false;
          }
        },
      );
    }

    final allowed = _deriveAllowedHosts(matchingProfile);
    if (allowed.isEmpty) return false;

    return _runBusy(
      resetSession: true,
      () async {
        try {
          final liveClient = _makeLiveClient(
            allowedHosts: allowed,
            requireSecure: matchingProfile.requireSecure,
          );
          await liveClient.restoreSavedSessions();
          var refreshedIdentity = StudentIdentity(
            name: matchingProfile.studentName.isEmpty
                ? saved.username
                : matchingProfile.studentName,
            studentId: matchingProfile.studentNumber.isEmpty
                ? saved.accountKey
                : matchingProfile.studentNumber,
            department: matchingProfile.department,
            className: matchingProfile.className,
          );

          final restoredSessionBase = await liveClient.activeSessionBaseUrl(
            saved.schoolId,
            saved.accountKey,
          );
          final hasRestoredSession =
              restoredSessionBase != null && restoredSessionBase.trim().isNotEmpty;

          if (!optimistic || !hasRestoredSession) {
            var alive = false;
            var hitNetworkFailure = false;
            AcademicException? deferredNetError;
            if (hasRestoredSession && saved.systemId.isNotEmpty) {
              alive = await liveClient.validateSession(
                schoolId: saved.schoolId,
                accountKey: saved.accountKey,
                systemId: saved.systemId,
                username: saved.username,
              );
            }
            if (!alive) {
              try {
                final relog =
                    await liveClient.relogin(saved.schoolId, saved.accountKey);
                if (!relog.isSuccess) {
                  if (relog.status == AcademicStatus.NETWORK_RETRYABLE &&
                      hasRestoredSession) {
                    hitNetworkFailure = true;
                    deferredNetError = AcademicException(
                      AcademicStatus.NETWORK_RETRYABLE,
                      relog.message,
                    );
                  } else {
                    if (relog.status == AcademicStatus.CAPTCHA_REQUIRED) {
                      pendingCaptcha = relog.captcha;
                    }
                    sessionExpired = true;
                    lastError = '已保存会话已过期：${relog.message}';
                    statusMessage = lastError!;
                    return false;
                  }
                } else {
                  refreshedIdentity = relog.identity.merge(refreshedIdentity);
                }
              } on AcademicException catch (netErr) {
                if (netErr.status == AcademicStatus.NETWORK_RETRYABLE &&
                    hasRestoredSession) {
                  hitNetworkFailure = true;
                  deferredNetError = netErr;
                } else {
                  rethrow;
                }
              }
            }
            if (hitNetworkFailure && deferredNetError != null) {
              await liveClient.setActiveAccount(saved.schoolId, saved.accountKey);
              await _activateAuthenticatedLiveClient(
                liveClient: liveClient,
                profile: matchingProfile.copyWith(
                  academicBaseUrl: saved.baseUrl.isNotEmpty
                      ? saved.baseUrl
                      : matchingProfile.academicBaseUrl,
                  systemId: saved.systemId.trim().isNotEmpty
                      ? AcademicSystem.fromIdOrAuto(saved.systemId).name
                      : matchingProfile.systemId,
                ),
                identityResult: refreshedIdentity,
                protocol: saved.protocol,
                allowNetworkProbe: false,
                savedScheduleTermId: saved.scheduleTermId,
                preserveCourseLiveActivity: preserveCourseLiveActivity,
                preserveGlanceSnapshot: preserveGlanceSnapshot,
              );
              _recordNetworkUnreachable(deferredNetError);
              if (!optimistic) {
                lastError = _formatAcademicFailure(
                  '连接教务验证会话',
                  deferredNetError,
                  cachedAgeLabel: formatCacheAgeLabel(
                    AcademicCacheKind.schedule,
                    subKey: scheduleTermId,
                  ),
                );
                statusMessage = lastError!;
              }
              return true;
            }
          }
          await liveClient.setActiveAccount(saved.schoolId, saved.accountKey);
          await _activateAuthenticatedLiveClient(
            liveClient: liveClient,
            profile: matchingProfile.copyWith(
              academicBaseUrl: saved.baseUrl.isNotEmpty
                  ? saved.baseUrl
                  : matchingProfile.academicBaseUrl,
              systemId: saved.systemId.trim().isNotEmpty
                  ? AcademicSystem.fromIdOrAuto(saved.systemId).name
                  : matchingProfile.systemId,
            ),
            identityResult: refreshedIdentity,
            protocol: saved.protocol,
            allowNetworkProbe: !optimistic,
            savedScheduleTermId: saved.scheduleTermId,
            preserveCourseLiveActivity: preserveCourseLiveActivity,
            preserveGlanceSnapshot: preserveGlanceSnapshot,
          );
          return true;
        } catch (e) {
          lastError = '恢复账号失败：$e';
          statusMessage = lastError!;
          return false;
        }
      },
    );
  }

  Future<void> removeSavedSession(SavedAccount saved) async {
    final failedSteps = <String>[];
    final client = _client;
    if (client != null &&
        isDemoMode &&
        !await _tryStoreOp(
          () => client.forgetAccount(saved.schoolId, saved.accountKey),
        )) {
      failedSteps.add('当前会话凭据');
    }
    AcademicClient? liveStoreClient;
    final liveForgotten = await _tryStoreOp(() async {
      liveStoreClient = (!isDemoMode && client != null)
          ? client
          : _makeLiveClient(
              allowedHosts: const <String>[],
              requireSecure: false,
            );
      await liveStoreClient!.forgetAccount(saved.schoolId, saved.accountKey);
    });
    if (!liveForgotten) failedSteps.add('本机保存的账号凭据');
    List<SavedAccount>? refreshedSessions;
    if (liveForgotten) {
      try {
        refreshedSessions = await liveStoreClient!.savedAccounts();
      } catch (_) {}
    }
    savedSessions = refreshedSessions ??
        savedSessions
            .where(
              (s) =>
                  !(s.schoolId == saved.schoolId &&
                      s.accountKey == saved.accountKey),
            )
            .toList(growable: false);
    profiles = profiles
        .where(
          (p) =>
              !(p.schoolId == saved.schoolId &&
                  p.accountKey == saved.accountKey),
        )
        .toList(growable: false);
    await _prefs.saveAccounts(profiles);
    await _cache.clearAccount('${saved.schoolId}::${saved.accountKey}');
    if (!isDemoMode &&
        schoolId == saved.schoolId &&
        accountKey == saved.accountKey) {
      await startDemoMode();
    } else {
      notifyListeners();
    }
    if (failedSteps.isNotEmpty) {
      _reportSecureStoreFailures('已移除账号，但部分凭据未能删除', failedSteps);
    }
  }

  /// 登出当前活动账号并切回演示模式。
  /// 注意：若当前为有状态 Worker 网关会话，仅退出运行期连接，保留 `savedWorkerGateways` 及其已保存的 API Key，方便下次一键重连。
  Future<void> signOutCurrentAccount() async {
    _stopGrabLoopInternal(
      endLiveActivity: false,
      pushGlanceSnapshot: false,
    );
    var signedOut = true;
    final client = _client;
    final outgoingScope = isDemoMode ? '' : _scopeStorageKey;
    cloudCalendarConfig = null;
    lastRotatedCalendarUrls = null;
    await _clearGlanceSnapshot();
    await _endAllLiveActivities();
    if (!isDemoMode && client != null && activeWorkerUrl.trim().isEmpty) {
      signedOut = await _tryStoreOp(() => client.signOut(schoolId, accountKey));
    }
    if (outgoingScope.isNotEmpty) {
      await _cache.clearAccount(outgoingScope);
    }
    _suppressAutoCourseLiveActivityOnce = true;
    try {
      await startDemoMode();
    } finally {
      _suppressAutoCourseLiveActivityOnce = false;
    }
    if (!signedOut) {
      _reportSecureStoreFailures('已切回演示模式，但未能清除本机保存的登录会话');
    }
  }

  /// 执行一次尽力而为的安全存储操作：失败不中断后续步骤，仅返回是否成功，供调用方如实汇报。
  Future<bool> _tryStoreOp(Future<void> Function() op) async {
    try {
      await op();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _reportSecureStoreFailures(
    String summary, [
    List<String> failedSteps = const <String>[],
  ]) {
    final detail = failedSteps.isEmpty ? '' : '（${failedSteps.join('、')}）';
    lastError = '$summary$detail，请稍后重试或在系统设置中手动清除';
    statusMessage = lastError!;
    notifyListeners();
  }

  // ===================== 会话过期自动重登包装器 =====================

  @visibleForTesting
  Future<T> runWithAutoReloginForTesting<T>(
    Future<T> Function(AcademicClient c) action,
  ) =>
      _runWithAutoRelogin(_client!, action);

  Future<T> _runWithAutoRelogin<T>(
    AcademicClient client,
    Future<T> Function(AcademicClient c) action,
  ) async {
    try {
      return await action(client);
    } on AcademicException catch (error) {
      if (error.status != AcademicStatus.SESSION_EXPIRED || isDemoMode) {
        rethrow;
      }
      if (activeWorkerUrl.isNotEmpty) {
        var refreshed = false;
        try {
          final apiKey = _activeWorkerApiKey.isNotEmpty
              ? _activeWorkerApiKey
              : (await loadSavedWorkerApiKey(activeWorkerUrl) ??
                  await client.loadWorkerApiKey(schoolId, accountKey));
          if (apiKey != null && apiKey.trim().isNotEmpty) {
            final remote = await WorkerSessionHttpEngine.refreshRemoteSession(
              workerBaseUrl: activeWorkerUrl,
              apiKey: apiKey.trim(),
              client: _workerHttpClient,
            );
            identity = remote.identity.merge(identity);
            sessionExpired = false;
            lastError = null;
            refreshed = true;
          }
        } on AcademicException catch (workerRefreshErr) {
          if (workerRefreshErr.status == AcademicStatus.NETWORK_RETRYABLE) {
            _recordNetworkUnreachable(workerRefreshErr);
            rethrow;
          }
        } catch (_) {}
        if (refreshed) {
          // 红线 #3：重试动作的结果（含 RESULT_UNKNOWN）必须原样上抛，不得吞掉后再经本地重登重发；
          // 仅当重试仍被判定为会话过期（请求未被受理）时，才继续走本地重登兜底。
          try {
            return await action(client);
          } on AcademicException catch (retryError) {
            if (retryError.status != AcademicStatus.SESSION_EXPIRED) rethrow;
          }
        }
      }
      var hasCred = false;
      try {
        hasCred = await client.hasSavedCredential(schoolId, accountKey);
      } catch (_) {}
      if (hasCred) {
        final relog = await client.relogin(schoolId, accountKey);
        if (relog.isSuccess) {
          identity = relog.identity.merge(identity);
          try {
            await client.persistSession(
              SavedAccount(
                schoolId: schoolId,
                accountKey: accountKey,
                protocol: activeCasBaseUrl.isNotEmpty ? 'cas' : 'jwglxt',
                baseUrl: activeAcademicBaseUrl,
                casBaseUrl: activeCasBaseUrl,
                username: identity.studentId.isEmpty
                    ? accountKey
                    : identity.studentId,
                systemId: studySystemId,
                schedulePath: schedulePath,
                gradesPath: gradesPath,
                scheduleTermId: scheduleTermId,
              ),
            );
          } catch (_) {}
          sessionExpired = false;
          lastError = null;
          return await action(client);
        }
        if (relog.status == AcademicStatus.NETWORK_RETRYABLE) {
          _recordNetworkUnreachable(relog.message);
          throw AcademicException(
            AcademicStatus.NETWORK_RETRYABLE,
            relog.message,
          );
        }
        if (relog.status == AcademicStatus.CAPTCHA_REQUIRED) {
          pendingCaptcha = relog.captcha;
        }
      }
      sessionExpired = true;
      lastError = '教务会话已过期（${error.message}），请前往「设置」重新登录';
      statusMessage = lastError!;
      rethrow;
    }
  }

  // ===================== 校历、当前周次与全模块同步 =====================

  void _syncTermsFromGrades({bool allowPrefsFallback = true}) {
    final ordered = <String>[
      ...terms,
      for (final g in gradeReport.grades)
        if (g.term.trim().isNotEmpty && !terms.contains(g.term.trim()))
          g.term.trim(),
      for (final e in exams)
        if (e.termId.trim().isNotEmpty && !terms.contains(e.termId.trim()))
          e.termId.trim(),
    ];
    final deduped = <String>{...ordered}.toList()
      ..sort((a, b) => b.compareTo(a));
    terms = deduped;
    if (scheduleTermId.isEmpty && terms.isNotEmpty) {
      if (allowPrefsFallback && !isDemoMode) {
        final saved = _prefs.selectedTerm;
        scheduleTermId =
            (saved != null && terms.contains(saved)) ? saved : terms.first;
      } else {
        scheduleTermId = terms.first;
      }
    }
  }

  void _syncSemesterStartAndWeekForActiveTerm({
    required bool resetBrowsingWeek,
  }) {
    final refNow = _nowProvider();
    if (isDemoMode) {
      semesterStart = _demoSemesterStartByTerm[scheduleTermId.trim()] ??
          PreferencesStore.defaultSemesterStartForTerm(scheduleTermId, now: refNow);
    } else {
      semesterStart =
          _prefs.loadSemesterStartForTerm(scheduleTermId, now: refNow);
    }

    final startDays = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final todayDays =
        CivilDate.daysFromCivil(refNow.year, refNow.month, refNow.day);
    final diffDays = todayDays - startDays;

    if (!isDemoMode &&
        scheduleTermId.isNotEmpty &&
        scheduleTermId == _catalogCurrentTermId &&
        _serverCurrentWeek != null) {
      actualCurrentWeek = _serverCurrentWeek!.clamp(1, totalWeeks);
    } else if (diffDays >= 0 && diffDays < totalWeeks * 7) {
      actualCurrentWeek = ((diffDays ~/ 7) + 1).clamp(1, totalWeeks);
    } else if (!isDemoMode &&
        scheduleTermId.isNotEmpty &&
        scheduleTermId == _catalogCurrentTermId) {
      actualCurrentWeek = ((diffDays ~/ 7) + 1).clamp(1, totalWeeks);
    } else {
      actualCurrentWeek = null;
    }

    if (resetBrowsingWeek) {
      currentWeek = (actualCurrentWeek ?? 1).clamp(1, totalWeeks);
    } else if (currentWeek > totalWeeks) {
      currentWeek = totalWeeks;
    }
  }

  // ===================== 懒加载编排、缓存辅助与单飞防重 =====================

  int _nextLoadSeq(String key) {
    final next = (_loadSeq[key] ?? 0) + 1;
    _loadSeq[key] = next;
    return next;
  }

  bool _isCurrentLoad(String key, int gen, int seq) =>
      gen == _sessionGeneration && _loadSeq[key] == seq;

  Future<void> _dedupeLoad(
    String key,
    Future<void> Function() loader, {
    bool joinExisting = true,
  }) {
    if (joinExisting) {
      final existing = _inFlightLoads[key];
      if (existing != null) return existing;
    }
    late final Future<void> future;
    future = loader().whenComplete(() {
      if (identical(_inFlightLoads[key], future)) {
        _inFlightLoads.remove(key);
      }
    });
    _inFlightLoads[key] = future;
    return future;
  }

  Future<T> _runNetworkAction<T>(
    AcademicClient client,
    Future<T> Function(AcademicClient c) action, {
    bool bypassRemoteCache = false,
  }) async {
    Future<T> execute() => _runWithAutoRelogin(client, action);
    final result = bypassRemoteCache
        ? await HttpCacheScope.runBypassingCache(execute)
        : await execute();
    _markNetworkReachable();
    return result;
  }

  void _setCacheTimestamp(
    AcademicCacheKind kind,
    int? cachedAtMs, {
    String? subKey,
  }) {
    if (cachedAtMs == null || cachedAtMs <= 0) return;
    _cacheUpdatedAtMs[_cacheTimestampKey(kind, subKey: subKey)] = cachedAtMs;
  }

  Future<void> _ensureStudySystemDetected(AcademicClient client) async {
    if (studySystemId.isNotEmpty || activeAcademicBaseUrl.trim().isEmpty) {
      return;
    }
    final gen = _sessionGeneration;
    try {
      final probed = await client.probeStudySystem(
        schoolId: schoolId,
        academicBaseUrl: activeAcademicBaseUrl,
      );
      if (gen != _sessionGeneration) return;
      if (probed != null) {
        studySystemId = probed.systemId.toLowerCase();
        if (probed.baseUrl.isNotEmpty) {
          activeAcademicBaseUrl = probed.baseUrl;
        }
        await _persistEnrichedAccountMetadata();
        return;
      }
    } catch (_) {}
    if (gen != _sessionGeneration || studySystemId.isNotEmpty) return;
    final inferred = _inferSystemIdFallback(
      declaredSystemId: 'AUTO',
      schoolId: schoolId,
      baseUrl: activeAcademicBaseUrl,
    );
    if (inferred.isNotEmpty) {
      studySystemId = inferred;
    }
  }

  void _applyStudyCatalog(
    StudyCatalog catalog, {
    required bool persistPrefs,
  }) {
    if (catalog.terms.isNotEmpty) {
      terms = catalog.terms.map((t) => t.id).toList(growable: false);
    }
    if (catalog.currentTerm.id.isNotEmpty) {
      _catalogCurrentTermId = catalog.currentTerm.id;
    }
    if (catalog.currentWeek != null) {
      _serverCurrentWeek = catalog.currentWeek;
    }
    if (catalog.totalWeeks != null &&
        _prefs.getString(_kUserCustomTotalWeeks) != '1') {
      totalWeeks = catalog.totalWeeks!.clamp(1, 30);
    }
    if ((scheduleTermId.isEmpty ||
            (terms.isNotEmpty && !terms.contains(scheduleTermId))) &&
        catalog.currentTerm.id.isNotEmpty) {
      scheduleTermId = catalog.currentTerm.id;
    }
    if (persistPrefs && !isDemoMode) {
      unawaited(_persistStudyCatalogPrefs(catalog));
    }
  }

  Future<void> _persistStudyCatalogPrefs(StudyCatalog catalog) async {
    if (isDemoMode) return;
    if (catalog.semesterStart != null &&
        catalog.currentTerm.id.isNotEmpty &&
        _prefs.getString(
              '$_kUserCustomSemesterStartPrefix${catalog.currentTerm.id}',
            ) !=
            '1') {
      await _prefs.saveSemesterStartForTerm(
        catalog.currentTerm.id,
        catalog.semesterStart!,
      );
    }
    if (scheduleTermId.isNotEmpty) {
      await _prefs.setSelectedTerm(scheduleTermId);
    }
  }

  bool _applyMatchedBellPresetIfNeeded({required bool persistPrefs}) {
    final matchedPreset = activeSchoolPreset;
    if (matchedPreset == null ||
        matchedPreset.bellPresets.isEmpty ||
        _prefs.getString(_kUserCustomPeriodTimes) == '1') {
      return false;
    }
    final presetPeriods =
        matchedPreset.resolveBellScheduleForEntries(schedule.entries);
    if (presetPeriods == null || presetPeriods.isEmpty) return false;
    periodTimes = presetPeriods;
    if (persistPrefs && !isDemoMode) {
      unawaited(_prefs.savePeriodTimes(periodTimes));
    }
    return true;
  }

  /// 按当前所在一级标签页按需触发懒加载（AI 与折叠设置页不主动产生教务业务请求）。
  Future<void> ensureTabLoaded(int tabIndex) async {
    if (isDemoMode || _client == null) return;
    switch (tabIndex) {
      case CourseLensTabs.courses:
        await _ensureCoursesSubViewLoaded(coursesSubViewIndex);
      case CourseLensTabs.schedule:
        await loadSchedule();
      case CourseLensTabs.academic:
        await _ensureAcademicHubSubTabLoaded(academicHubTabIndex);
      case CourseLensTabs.grab:
        if (isGrabFeatureEnabled && isWorkerSessionActive) {
          await ensureWorkerCloudStateLoaded();
        }
      default:
        break;
    }
  }

  Future<void> _ensureAcademicHubSubTabLoaded(int subIndex) async {
    if (isDemoMode || _client == null) return;
    switch (subIndex) {
      case 0:
        await loadGrades();
      case 1:
        await loadExams();
      case 2:
        await loadAcademicProgress();
      default:
        break;
    }
  }

  Future<void> _ensureCoursesSubViewLoaded(
    int subIndex, {
    String? enrolledTermId,
  }) async {
    if (isDemoMode || _client == null) return;
    switch (subIndex) {
      case 0:
        await ensureCourseCatalogLoaded();
      case 1:
        await loadEnrolledCourses(termId: enrolledTermId);
      case 2:
        await loadEmptyClassroomFilters();
      default:
        break;
    }
  }

  /// 按需加载校历、学期列表与当前教学周（6 小时本地缓存 + SWR）。
  Future<void> ensureCatalogLoaded({bool forceRefresh = false}) async {
    if (isDemoMode) return;
    final client = _client;
    if (client == null) return;
    await _ensureStudySystemDetected(client);
    if (studySystemId.isEmpty) return;

    final scope = _scopeStorageKey;
    final cached = _cache.readCatalog(scope);
    if (!forceRefresh && cached != null) {
      if (!_hasLoadedCatalog) {
        _applyStudyCatalog(cached.value, persistPrefs: false);
        _hasLoadedCatalog = true;
        _setCacheTimestamp(AcademicCacheKind.catalog, cached.cachedAtMs);
        _syncSemesterStartAndWeekForActiveTerm(
          resetBrowsingWeek: !hasLoadedSchedule,
        );
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchCatalogRemote(
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    await _fetchCatalogRemote(
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  Future<void> _fetchCatalogRemote({
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    const loadKey = 'catalog';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null || studySystemId.isEmpty) return;
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;
        final uname =
            identity.studentId.isEmpty ? accountKey : identity.studentId;
        try {
          final catalog = await _runNetworkAction(
            client,
            (c) => c.loadStudyCatalog(
              schoolId: schoolId,
              accountKey: accountKey,
              systemId: studySystemId,
              username: uname,
              schedulePath: schedulePath,
            ),
            bypassRemoteCache: bypassRemoteCache,
          );
          if (!_isCurrentLoad(loadKey, gen, seq)) return;
          final prevTerm = scheduleTermId;
          _applyStudyCatalog(catalog, persistPrefs: false);
          await _persistStudyCatalogPrefs(catalog);
          _hasLoadedCatalog = true;
          final savedAt = await _cache.writeCatalog(scope, catalog);
          _setCacheTimestamp(AcademicCacheKind.catalog, savedAt);
          _syncSemesterStartAndWeekForActiveTerm(
            resetBrowsingWeek: !hasLoadedSchedule || bypassRemoteCache,
          );
          if (scheduleTermId != prevTerm && scheduleTermId.isNotEmpty) {
            await _persistEnrichedAccountMetadata();
          }
          notifyListeners();
        } on AcademicException catch (e) {
          if (e.status == AcademicStatus.NETWORK_RETRYABLE) {
            _recordNetworkUnreachable(e);
            notifyListeners();
            if (!silent) rethrow;
            return;
          }
          if (e.status == AcademicStatus.SESSION_EXPIRED) {
            notifyListeners();
            if (!silent) rethrow;
          }
        } catch (_) {
          // 校历接口非致命，失败时交由后续课表/成绩继续工作。
        }
      },
    );
  }

  /// 按需加载课表（12 小时本地缓存 + SWR；`forceRefresh` 无视本地、会话内存与远端 Worker/HTTP 缓存直连上游）。
  Future<void> loadSchedule({
    String? termId,
    bool forceRefresh = false,
  }) async {
    final requestedTerm = termId?.trim() ?? '';
    if (isDemoMode) {
      if (requestedTerm.isNotEmpty) {
        scheduleTermId = requestedTerm;
        _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);
      }
      if (forceRefresh) {
        await startDemoMode();
      } else {
        if (requestedTerm.isNotEmpty) {
          await _pushGlanceSnapshot();
        }
        notifyListeners();
      }
      return;
    }

    var client = _client;
    if (client == null) {
      if (!forceRefresh) return;
      if (isOfflineReadOnly) {
        await _tryRestoreLiveSession(
          preserveCourseLiveActivity: true,
          preserveGlanceSnapshot: true,
        );
        client = _client;
      }
      if (client == null) {
        if ((lastError ?? '').trim().isEmpty) {
          lastError = isOfflineReadOnly
              ? '当前处于离线只读缓存模式，请先前往「设置」重新登录以同步最新课表'
              : '尚未连接教务会话，请先前往「设置」登录后再刷新课表';
          statusMessage = lastError!;
        }
        notifyListeners();
        return;
      }
    }
    final activeClient = client;

    if (requestedTerm.isNotEmpty) {
      scheduleTermId = requestedTerm;
      await _prefs.setSelectedTerm(requestedTerm);
      _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);
    }

    final scope = _scopeStorageKey;
    // 优先零网络开销回填本地校历与课表快照，杜绝未缓存校历在断网时阻塞已缓存课表展示。
    if (!forceRefresh) {
      if (!_hasLoadedCatalog) {
        final localCatalog = _cache.readCatalog(scope);
        if (localCatalog != null) {
          _applyStudyCatalog(localCatalog.value, persistPrefs: false);
          _hasLoadedCatalog = true;
          _setCacheTimestamp(
            AcademicCacheKind.catalog,
            localCatalog.cachedAtMs,
          );
          _syncSemesterStartAndWeekForActiveTerm(
            resetBrowsingWeek: !hasLoadedSchedule,
          );
        }
      }

      final quickTerm =
          requestedTerm.isNotEmpty ? requestedTerm : scheduleTermId.trim();
      final quickCached = _cache.readSchedule(scope, quickTerm) ??
          (quickTerm.isEmpty ? null : null);
      if (quickCached != null) {
        final needsApply =
            !hasLoadedSchedule || _loadedScheduleTermId != quickTerm;
        if (needsApply) {
          schedule = quickCached.value;
          if (scheduleTermId.isEmpty && schedule.termId.trim().isNotEmpty) {
            scheduleTermId = schedule.termId.trim();
          }
          if (schedule.studentInfo != null && !schedule.studentInfo!.isEmpty) {
            identity = schedule.studentInfo!.merge(identity);
          }
          _applyMatchedBellPresetIfNeeded(persistPrefs: false);
          hasLoadedSchedule = true;
          _loadedScheduleTermId = quickTerm;
          _setCacheTimestamp(
            AcademicCacheKind.schedule,
            quickCached.cachedAtMs,
            subKey: quickTerm,
          );
          _syncSemesterStartAndWeekForActiveTerm(
            resetBrowsingWeek: requestedTerm.isNotEmpty,
          );
          if (requestedTerm.isNotEmpty) {
            await _rescheduleNotificationsIfNeeded();
            statusMessage =
                '已切换至 $quickTerm 学期（${schedule.entries.length} 门排课、${practicalCourses.length} 门实践课）';
          }
          unawaited(_pushGlanceSnapshot());
          notifyListeners();
        }
        final localCatalog = _cache.readCatalog(scope);
        if (localCatalog == null || !localCatalog.isFresh) {
          unawaited(
            () async {
              await _ensureStudySystemDetected(activeClient);
              if (studySystemId.isNotEmpty) {
                await _fetchCatalogRemote(
                  silent: true,
                  bypassRemoteCache: false,
                );
              }
            }(),
          );
        }
        if (quickCached.isFresh) return;
        unawaited(
          _fetchScheduleRemote(
            targetTerm: quickTerm,
            silent: true,
            bypassRemoteCache: false,
            resetBrowsingWeek: false,
          ),
        );
        return;
      }
    }

    Future<void> runRemoteRefresh({required bool manageInnerBusy}) async {
      if (forceRefresh) {
        await HttpCacheScope.runBypassingCache(
          () => _ensureStudySystemDetected(activeClient),
        );
      } else {
        await _ensureStudySystemDetected(activeClient);
      }
      if (studySystemId.isNotEmpty) {
        if (requestedTerm.isEmpty) {
          try {
            await ensureCatalogLoaded(forceRefresh: forceRefresh);
          } on AcademicException catch (error) {
            final ageLabel = hasLoadedSchedule
                ? formatCacheAgeLabel(
                    AcademicCacheKind.schedule,
                    subKey: _loadedScheduleTermId,
                  )
                : null;
            lastError = _formatAcademicFailure(
              '同步课表与校历',
              error,
              cachedAgeLabel: ageLabel,
            );
            statusMessage = lastError!;
            notifyListeners();
            return;
          }
        } else if (!_hasLoadedCatalog && terms.isEmpty) {
          unawaited(ensureCatalogLoaded());
        }
      }

      final targetTerm =
          requestedTerm.isNotEmpty ? requestedTerm : scheduleTermId.trim();
      final cached = _cache.readSchedule(scope, targetTerm);
      if (!forceRefresh && cached != null) {
        final needsApply =
            !hasLoadedSchedule || _loadedScheduleTermId != targetTerm;
        if (needsApply) {
          schedule = cached.value;
          if (scheduleTermId.isEmpty && schedule.termId.trim().isNotEmpty) {
            scheduleTermId = schedule.termId.trim();
          }
          if (schedule.studentInfo != null && !schedule.studentInfo!.isEmpty) {
            identity = schedule.studentInfo!.merge(identity);
          }
          _applyMatchedBellPresetIfNeeded(persistPrefs: false);
          hasLoadedSchedule = true;
          _loadedScheduleTermId = targetTerm;
          _setCacheTimestamp(
            AcademicCacheKind.schedule,
            cached.cachedAtMs,
            subKey: targetTerm,
          );
          _syncSemesterStartAndWeekForActiveTerm(
            resetBrowsingWeek: requestedTerm.isNotEmpty,
          );
          if (requestedTerm.isNotEmpty) {
            await _rescheduleNotificationsIfNeeded();
            statusMessage =
                '已切换至 $targetTerm 学期（${schedule.entries.length} 门排课、${practicalCourses.length} 门实践课）';
          }
          unawaited(_pushGlanceSnapshot());
          notifyListeners();
        }
        if (cached.isFresh) return;
        unawaited(
          _fetchScheduleRemote(
            targetTerm: targetTerm,
            silent: true,
            bypassRemoteCache: false,
            resetBrowsingWeek: false,
          ),
        );
        return;
      }

      await _fetchScheduleRemote(
        targetTerm: targetTerm,
        silent: false,
        bypassRemoteCache: forceRefresh,
        resetBrowsingWeek:
            requestedTerm.isNotEmpty || forceRefresh || !hasLoadedSchedule,
        manageBusy: manageInnerBusy,
      );
    }

    if (forceRefresh) {
      await _runBusy(
        onStart: () => isLoadingSchedule = true,
        () async {
          try {
            await runRemoteRefresh(manageInnerBusy: false);
          } finally {
            isLoadingSchedule = false;
          }
        },
      );
      return;
    }

    await runRemoteRefresh(manageInnerBusy: true);
  }

  Future<void> _fetchScheduleRemote({
    required String targetTerm,
    required bool silent,
    required bool bypassRemoteCache,
    required bool resetBrowsingWeek,
    bool manageBusy = true,
  }) {
    final loadKey = 'schedule:$targetTerm';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null) return;
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;

        Future<void> execute() async {
          try {
            final uname =
                identity.studentId.isEmpty ? accountKey : identity.studentId;
            final Schedule fetched;
            if (studySystemId.isNotEmpty) {
              fetched = await _runNetworkAction(
                client,
                (c) => c.loadStudyScheduleBundle(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  systemId: studySystemId,
                  username: uname,
                  termId: targetTerm,
                  schedulePath: schedulePath,
                ),
                bypassRemoteCache: bypassRemoteCache,
              );
            } else {
              final entries = await _runNetworkAction(
                client,
                (c) => c.loadSchedule(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  path: schedulePath.isEmpty ? 'xskbcx' : schedulePath,
                ),
                bypassRemoteCache: bypassRemoteCache,
              );
              fetched = Schedule(entries: entries, termId: targetTerm);
            }
            if (!_isCurrentLoad(loadKey, gen, seq)) return;

            final prevIdentity = identity;
            final prevTerm = scheduleTermId;
            schedule = fetched;
            if (scheduleTermId.isEmpty && fetched.termId.trim().isNotEmpty) {
              scheduleTermId = fetched.termId.trim();
              await _prefs.setSelectedTerm(scheduleTermId);
            }
            if (fetched.studentInfo != null && !fetched.studentInfo!.isEmpty) {
              identity = fetched.studentInfo!.merge(identity);
            }
            if (_applyMatchedBellPresetIfNeeded(persistPrefs: false)) {
              await _prefs.savePeriodTimes(periodTimes);
            }

            final effectiveTerm =
                targetTerm.isNotEmpty ? targetTerm : scheduleTermId.trim();
            hasLoadedSchedule = true;
            _loadedScheduleTermId = effectiveTerm;
            final savedAt =
                await _cache.writeSchedule(scope, effectiveTerm, fetched);
            _setCacheTimestamp(
              AcademicCacheKind.schedule,
              savedAt,
              subKey: effectiveTerm,
            );
            if (targetTerm.isEmpty && effectiveTerm.isNotEmpty) {
              await _cache.writeSchedule(scope, '', fetched);
            }

            _syncSemesterStartAndWeekForActiveTerm(
              resetBrowsingWeek: resetBrowsingWeek,
            );
            await _rescheduleNotificationsIfNeeded();
            await _pushGlanceSnapshot();
            _scheduleAutoCloudCalendarSync();

            final metadataEnriched = identity.name != prevIdentity.name ||
                identity.studentId != prevIdentity.studentId ||
                identity.department != prevIdentity.department ||
                identity.className != prevIdentity.className ||
                scheduleTermId != prevTerm;
            if (metadataEnriched) {
              await _persistEnrichedAccountMetadata();
            }

            if (!silent) {
              final pracSuffix = practicalCourses.isEmpty
                  ? ''
                  : '（含 ${practicalCourses.length} 门实践课）';
              statusMessage = effectiveTerm.isEmpty
                  ? '课表已同步：${schedule.entries.length} 门排课$pracSuffix'
                  : '已同步 $effectiveTerm 学期课表：${schedule.entries.length} 门排课$pracSuffix';
            }
            notifyListeners();
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure(
                '同步课表',
                error,
                cachedAgeLabel: hasLoadedSchedule
                    ? formatCacheAgeLabel(
                        AcademicCacheKind.schedule,
                        subKey: _loadedScheduleTermId,
                      )
                    : null,
              );
              statusMessage = lastError!;
            }
            notifyListeners();
          } catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (!silent) {
              lastError = '拉取课表异常：$error';
              statusMessage = lastError!;
              notifyListeners();
            }
          }
        }

        if (silent || !manageBusy) {
          await execute();
          return;
        }
        await _runBusy(
          onStart: () => isLoadingSchedule = true,
          () async {
            try {
              await execute();
            } finally {
              isLoadingSchedule = false;
            }
          },
        );
      },
    );
  }

  /// 按需加载成绩单（30 分钟本地缓存 + SWR；`forceRefresh` 穿透本地与 Worker 缓存）。
  Future<void> loadGrades({bool forceRefresh = false}) async {
    if (isDemoMode) {
      if (forceRefresh) {
        await startDemoMode();
      } else {
        notifyListeners();
      }
      return;
    }
    final client = _client;
    if (client == null) return;

    final scope = _scopeStorageKey;
    final cached = _cache.readGrades(scope);
    if (!forceRefresh && cached != null) {
      if (!hasLoadedGrades) {
        gradeReport = cached.value;
        gradeSummary = GradeMath.summarize(gradeReport);
        _syncTermsFromGrades(allowPrefsFallback: true);
        hasLoadedGrades = true;
        _setCacheTimestamp(AcademicCacheKind.grades, cached.cachedAtMs);
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchGradesRemote(
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    await _fetchGradesRemote(
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  Future<void> _fetchGradesRemote({
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    const loadKey = 'grades';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null) return;
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;

        Future<void> execute() async {
          try {
            await _ensureStudySystemDetected(client);
            final uname =
                identity.studentId.isEmpty ? accountKey : identity.studentId;
            final GradeReport fetched;
            if (studySystemId.isNotEmpty) {
              fetched = await _runNetworkAction(
                client,
                (c) => c.loadStudyGrades(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  systemId: studySystemId,
                  username: uname,
                  gradesPath: gradesPath,
                ),
                bypassRemoteCache: bypassRemoteCache,
              );
            } else {
              fetched = await _runNetworkAction(
                client,
                (c) => c.loadGrades(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  path: gradesPath.isEmpty ? 'cjcx' : gradesPath,
                ),
                bypassRemoteCache: bypassRemoteCache,
              );
            }
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            gradeReport = fetched;
            gradeSummary = client.summarize(gradeReport);
            fetchedSubItemKeys = const <String>{};
            _syncTermsFromGrades(allowPrefsFallback: true);
            hasLoadedGrades = true;
            final savedAt = await _cache.writeGrades(scope, fetched);
            _setCacheTimestamp(AcademicCacheKind.grades, savedAt);
            if (!silent) {
              statusMessage = '成绩已同步：共 ${gradeReport.grades.length} 门课程成绩';
            }
            notifyListeners();
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure(
                '同步成绩',
                error,
                cachedAgeLabel: hasLoadedGrades
                    ? formatCacheAgeLabel(AcademicCacheKind.grades)
                    : null,
              );
              statusMessage = lastError!;
            }
            notifyListeners();
          } catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (!silent) {
              lastError = '拉取成绩异常：$error';
              statusMessage = lastError!;
              notifyListeners();
            }
          }
        }

        if (silent) {
          await execute();
          return;
        }
        await _runBusy(
          onStart: () => isLoadingGrades = true,
          () async {
            try {
              await execute();
            } finally {
              isLoadingGrades = false;
            }
          },
        );
      },
    );
  }

  /// 按需加载考试安排与考场座位（2 小时本地缓存 + SWR；`forceRefresh` 穿透本地与 Worker 缓存）。
  Future<void> loadExams({bool forceRefresh = false}) async {
    if (isDemoMode) {
      if (forceRefresh) {
        await startDemoMode();
      } else {
        notifyListeners();
      }
      return;
    }
    final client = _client;
    if (client == null) return;

    final scope = _scopeStorageKey;
    final cached = _cache.readExams(scope);
    if (!forceRefresh && cached != null) {
      if (!hasLoadedExams) {
        exams = cached.value;
        _syncTermsFromGrades(allowPrefsFallback: true);
        hasLoadedExams = true;
        _setCacheTimestamp(AcademicCacheKind.exams, cached.cachedAtMs);
        unawaited(_pushGlanceSnapshot());
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchExamsRemote(
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    await _fetchExamsRemote(
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  Future<void> _fetchExamsRemote({
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    const loadKey = 'exams';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null) return;
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;

        Future<void> execute() async {
          try {
            await _ensureStudySystemDetected(client);
            if (studySystemId.isNotEmpty &&
                studySystemId.toLowerCase() != 'zf' &&
                scheduleTermId.isEmpty) {
              await ensureCatalogLoaded();
            }
            final uname =
                identity.studentId.isEmpty ? accountKey : identity.studentId;
            final fetched = await _runNetworkAction(
              client,
              (c) => _fetchExamsFromClient(c, uname: uname),
              bypassRemoteCache: bypassRemoteCache,
            );
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            exams = fetched;
            _syncTermsFromGrades(allowPrefsFallback: true);
            hasLoadedExams = true;
            final savedAt = await _cache.writeExams(scope, fetched);
            _setCacheTimestamp(AcademicCacheKind.exams, savedAt);
            await _pushGlanceSnapshot();
            _scheduleAutoCloudCalendarSync();
            if (!silent) {
              statusMessage = '考试安排已同步：共 ${exams.length} 场考试';
            }
            notifyListeners();
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure(
                '同步考试安排',
                error,
                cachedAgeLabel: hasLoadedExams
                    ? formatCacheAgeLabel(AcademicCacheKind.exams)
                    : null,
              );
              statusMessage = lastError!;
            }
            notifyListeners();
          } catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (!silent) {
              lastError = '拉取考试安排异常：$error';
              statusMessage = lastError!;
              notifyListeners();
            }
          }
        }

        if (silent) {
          await execute();
          return;
        }
        await _runBusy(
          onStart: () => isLoadingExams = true,
          () async {
            try {
              await execute();
            } finally {
              isLoadingExams = false;
            }
          },
        );
      },
    );
  }

  /// 显式全量强制刷新所有核心教务模块（跳过本地与 Worker 代理缓存）。
  /// 各独立页面按钮请优先调用对应的按需刷新方法（`loadSchedule` / `loadGrades` / `loadExams` 等）。
  Future<void> refreshAcademicData() async {
    if (isDemoMode) {
      await startDemoMode();
      return;
    }
    final client = _client;
    if (client == null) return;

    await _runBusy(() async {
      String? firstError;
      await loadSchedule(forceRefresh: true);
      firstError ??= lastError;
      if (sessionExpired) return;
      await loadGrades(forceRefresh: true);
      firstError ??= lastError;
      if (sessionExpired) return;
      await loadExams(forceRefresh: true);
      firstError ??= lastError;
      if (sessionExpired) return;
      if (studySystemId.toLowerCase() == 'zf') {
        await loadAcademicProgress(forceRefresh: true);
        firstError ??= lastError;
        if (sessionExpired) return;
        await loadEnrolledCourses(termId: scheduleTermId, forceRefresh: true);
        firstError ??= lastError;
        if (sessionExpired) return;
      }
      if (canSelectCourses) {
        await loadCourseCatalog(silent: true, forceRefresh: true);
        firstError ??= lastError;
      }
      if (firstError != null) {
        lastError = firstError;
        statusMessage = firstError;
      } else {
        final pracSuffix = practicalCourses.isEmpty
            ? ''
            : '（含 ${practicalCourses.length} 门实践课）';
        statusMessage =
            '同步完成：${schedule.entries.length} 门排课$pracSuffix、${gradeReport.grades.length} 门成绩、${exams.length} 场考试';
      }
    });
  }

  Future<List<ExamEntry>> _fetchExamsFromClient(
    AcademicClient client, {
    required String uname,
  }) async {
    if (studySystemId.isEmpty) {
      try {
        return await client.loadExams(
          schoolId: schoolId,
          accountKey: accountKey,
          path: 'xskscx',
        );
      } on AcademicException catch (e) {
        if (e.status == AcademicStatus.SESSION_EXPIRED ||
            e.status == AcademicStatus.NETWORK_RETRYABLE ||
            e.status == AcademicStatus.RESULT_UNKNOWN) {
          rethrow;
        }
        return const <ExamEntry>[];
      }
    }
    final isZf = studySystemId.toLowerCase() == 'zf';
    try {
      return await client.fetchExams(
        schoolId: schoolId,
        accountKey: accountKey,
        systemId: studySystemId,
        username: uname,
        termId: scheduleTermId,
        allTerms: isZf,
      );
    } on AcademicException catch (error) {
      if (error.status == AcademicStatus.SESSION_EXPIRED ||
          error.status == AcademicStatus.NETWORK_RETRYABLE ||
          error.status == AcademicStatus.RESULT_UNKNOWN) {
        rethrow;
      }
      if (isZf && scheduleTermId.isNotEmpty) {
        try {
          return await client.fetchExams(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            username: uname,
            termId: scheduleTermId,
            allTerms: false,
          );
        } on AcademicException catch (inner) {
          if (inner.status == AcademicStatus.SESSION_EXPIRED ||
              inner.status == AcademicStatus.NETWORK_RETRYABLE ||
              inner.status == AcademicStatus.RESULT_UNKNOWN) {
            rethrow;
          }
        }
      }
      return const <ExamEntry>[];
    }
  }

  /// 切换课表浏览学期：优先命中该学期本地课表缓存（12 小时 TTL），仅按需拉取该学期课表。
  Future<void> switchScheduleTerm(String termId) async {
    final cleanTerm = termId.trim();
    if (cleanTerm.isEmpty) return;
    if (isDemoMode || _client == null) {
      scheduleTermId = cleanTerm;
      _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: true);
      await _pushGlanceSnapshot();
      notifyListeners();
      return;
    }
    await loadSchedule(termId: cleanTerm);
  }

  // ===================== 成绩筛选、分项明细、考试筛选与学业进度 =====================

  static String gradeEntryKey(GradeEntry entry) =>
      '${entry.term}|${entry.courseCode}|${entry.jxbId}|${entry.name}|${entry.examNature}|${entry.score}';

  void setGradesTermFilter(String termId) {
    if (gradesTermFilter == termId) return;
    gradesTermFilter = termId;
    notifyListeners();
  }

  void setExamsTermFilter(String termId) {
    if (examsTermFilter == termId) return;
    examsTermFilter = termId;
    notifyListeners();
  }

  GradeReport? _cachedGradesSource;
  int _cachedGradesSourceLen = -1;
  String _cachedGradesFilter = '';
  List<GradeEntry>? _cachedFilteredGrades;
  GradeSummary? _cachedFilteredGradeSummary;

  List<ExamEntry>? _cachedExamsSource;
  int _cachedExamsSourceLen = -1;
  String _cachedExamsFilter = '';
  List<ExamEntry>? _cachedFilteredExams;

  void _ensureGradesCacheCurrent() {
    if (identical(_cachedGradesSource, gradeReport) &&
        _cachedGradesSourceLen == gradeReport.grades.length &&
        _cachedGradesFilter == gradesTermFilter &&
        _cachedFilteredGrades != null) {
      return;
    }
    _cachedGradesSource = gradeReport;
    _cachedGradesSourceLen = gradeReport.grades.length;
    _cachedGradesFilter = gradesTermFilter;
    _cachedFilteredGrades = gradesTermFilter.isEmpty
        ? gradeReport.grades
        : gradeReport.grades
            .where((g) => g.term.trim() == gradesTermFilter)
            .toList(growable: false);
    _cachedFilteredGradeSummary = null;
  }

  List<GradeEntry> get filteredGrades {
    _ensureGradesCacheCurrent();
    return _cachedFilteredGrades!;
  }

  GradeSummary get filteredGradeSummary {
    _ensureGradesCacheCurrent();
    return _cachedFilteredGradeSummary ??= GradeMath.summarize(
      GradeReport(
        grades: _cachedFilteredGrades!,
        gradePointAverageRaw:
            gradesTermFilter.isEmpty ? gradeReport.gradePointAverageRaw : '',
        totalCreditsRaw:
            gradesTermFilter.isEmpty ? gradeReport.totalCreditsRaw : '',
      ),
    );
  }

  List<ExamEntry> get filteredExams {
    if (identical(_cachedExamsSource, exams) &&
        _cachedExamsSourceLen == exams.length &&
        _cachedExamsFilter == examsTermFilter &&
        _cachedFilteredExams != null) {
      return _cachedFilteredExams!;
    }
    _cachedExamsSource = exams;
    _cachedExamsSourceLen = exams.length;
    _cachedExamsFilter = examsTermFilter;
    return _cachedFilteredExams = examsTermFilter.isEmpty
        ? exams
        : exams
            .where((e) => e.termId.trim() == examsTermFilter)
            .toList(growable: false);
  }

  /// 按需拉取单门课程平时/实验/期末成绩分项明细（自动回写 `gradeReport` 并更新本地成绩缓存）。
  Future<List<GradeSubItem>> loadGradeSubItems(GradeEntry entry) async {
    if (entry.subItems.isNotEmpty) return entry.subItems;
    final key = gradeEntryKey(entry);
    if (isDemoMode) {
      fetchedSubItemKeys = <String>{...fetchedSubItemKeys, key};
      notifyListeners();
      return const <GradeSubItem>[];
    }
    if (isOfflineReadOnly || _client == null) {
      subItemErrorsByKey = <String, String>{
        ...subItemErrorsByKey,
        key: '当前处于离线缓存模式，连接教务后可查询平时/期末分项明细',
      };
      notifyListeners();
      return const <GradeSubItem>[];
    }
    if (studySystemId.toLowerCase() != 'zf') {
      fetchedSubItemKeys = <String>{...fetchedSubItemKeys, key};
      notifyListeners();
      return const <GradeSubItem>[];
    }

    final gen = _sessionGeneration;
    final scope = _scopeStorageKey;
    loadingSubItemKeys = <String>{...loadingSubItemKeys, key};
    if (subItemErrorsByKey.containsKey(key)) {
      final nextErr = Map<String, String>.of(subItemErrorsByKey)..remove(key);
      subItemErrorsByKey = nextErr;
    }
    notifyListeners();
    try {
      final uname =
          identity.studentId.isEmpty ? accountKey : identity.studentId;
      final items = await _runNetworkAction(
        _client!,
        (c) => c.fetchGradeSubItems(
          entry,
          schoolId: schoolId,
          accountKey: accountKey,
          systemId: studySystemId,
          username: uname,
        ),
      );
      if (gen != _sessionGeneration) return const <GradeSubItem>[];
      fetchedSubItemKeys = <String>{...fetchedSubItemKeys, key};
      if (items.isNotEmpty) {
        final updatedGrades = gradeReport.grades.map((g) {
          if (gradeEntryKey(g) == key) {
            return g.copyWith(subItems: items);
          }
          return g;
        }).toList(growable: false);
        gradeReport = GradeMath.enrichReport(
          GradeReport(
            grades: updatedGrades,
            gradePointAverageRaw: gradeReport.gradePointAverageRaw,
            totalCreditsRaw: gradeReport.totalCreditsRaw,
          ),
        );
        final savedAt = await _cache.writeGrades(scope, gradeReport);
        _setCacheTimestamp(AcademicCacheKind.grades, savedAt);
      }
      return items;
    } on AcademicException catch (error) {
      if (gen == _sessionGeneration) {
        final msg = _formatAcademicFailure('查询成绩分项明细', error);
        subItemErrorsByKey = <String, String>{
          ...subItemErrorsByKey,
          key: msg,
        };
        lastError = msg;
        statusMessage = lastError!;
      }
      return const <GradeSubItem>[];
    } finally {
      if (gen == _sessionGeneration) {
        loadingSubItemKeys = loadingSubItemKeys.difference(<String>{key});
        notifyListeners();
      }
    }
  }

  /// 按需加载学业修读进度（`N105515`，24 小时本地缓存 + SWR）。
  Future<void> loadAcademicProgress({bool forceRefresh = false}) async {
    if (isDemoMode) {
      academicProgress = _demoAcademicProgress;
      planCoursesByCategory = _demoPlanCoursesByCategory;
      hasLoadedAcademicProgress = true;
      notifyListeners();
      return;
    }
    final client = _client;
    if (client == null) return;
    await _ensureStudySystemDetected(client);
    if (studySystemId.toLowerCase() != 'zf') {
      hasLoadedAcademicProgress = true;
      notifyListeners();
      return;
    }

    final scope = _scopeStorageKey;
    final cached = _cache.readAcademicProgress(scope);
    if (!forceRefresh && cached != null) {
      if (!hasLoadedAcademicProgress || academicProgress == null) {
        academicProgress = cached.value;
        hasLoadedAcademicProgress = true;
        _setCacheTimestamp(
          AcademicCacheKind.academicProgress,
          cached.cachedAtMs,
        );
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchAcademicProgressRemote(
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    await _fetchAcademicProgressRemote(
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  Future<void> _fetchAcademicProgressRemote({
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    const loadKey = 'progress';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null || studySystemId.toLowerCase() != 'zf') {
          return;
        }
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;

        Future<void> execute() async {
          try {
            final uname =
                identity.studentId.isEmpty ? accountKey : identity.studentId;
            final fetched = await _runNetworkAction(
              client,
              (c) => c.fetchAcademicProgress(
                schoolId: schoolId,
                accountKey: accountKey,
                systemId: studySystemId,
                username: uname,
              ),
              bypassRemoteCache: bypassRemoteCache,
            );
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            academicProgress = fetched;
            if (bypassRemoteCache) {
              planCoursesByCategory = const <String, List<PlanCourseEntry>>{};
              await _cache.invalidate(scope, AcademicCacheKind.planCourses);
            }
            hasLoadedAcademicProgress = true;
            final savedAt =
                await _cache.writeAcademicProgress(scope, fetched);
            _setCacheTimestamp(AcademicCacheKind.academicProgress, savedAt);
            if (!silent) {
              statusMessage = '学业修读进度已更新';
            }
            notifyListeners();
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure(
                '同步学业进度',
                error,
                cachedAgeLabel: hasLoadedAcademicProgress
                    ? formatCacheAgeLabel(AcademicCacheKind.academicProgress)
                    : null,
              );
              statusMessage = lastError!;
            }
            notifyListeners();
          } catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (!silent) {
              lastError = '加载学业进度异常：$error';
              statusMessage = lastError!;
              notifyListeners();
            }
          }
        }

        if (silent) {
          await execute();
          return;
        }
        await _runBusy(
          onStart: () => isLoadingAcademicProgress = true,
          () async {
            try {
              await execute();
            } finally {
              isLoadingAcademicProgress = false;
            }
          },
        );
      },
    );
  }

  /// 按需加载学业进度末级类别下的培养方案课程列表（`N105515`，24 小时本地缓存 + SWR）。
  Future<List<PlanCourseEntry>> loadAcademicProgressCourses(
    String categoryId, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && planCoursesByCategory.containsKey(categoryId)) {
      return planCoursesByCategory[categoryId]!;
    }
    if (isDemoMode) {
      final demoList =
          _demoPlanCoursesByCategory[categoryId] ?? const <PlanCourseEntry>[];
      planCoursesByCategory = <String, List<PlanCourseEntry>>{
        ...planCoursesByCategory,
        categoryId: demoList,
      };
      notifyListeners();
      return demoList;
    }

    final client = _client;
    if (isOfflineReadOnly || client == null) {
      planCategoryErrors = <String, String>{
        ...planCategoryErrors,
        categoryId: '当前处于离线缓存模式，连接教务后可查询该模块课程清单',
      };
      notifyListeners();
      return planCoursesByCategory[categoryId] ?? const <PlanCourseEntry>[];
    }
    if (studySystemId.toLowerCase() != 'zf') {
      return const <PlanCourseEntry>[];
    }

    final scope = _scopeStorageKey;
    final cached = _cache.readPlanCourses(scope, categoryId);
    if (!forceRefresh && cached != null) {
      planCoursesByCategory = <String, List<PlanCourseEntry>>{
        ...planCoursesByCategory,
        categoryId: cached.value,
      };
      _setCacheTimestamp(
        AcademicCacheKind.planCourses,
        cached.cachedAtMs,
        subKey: categoryId,
      );
      notifyListeners();
      if (cached.isFresh) return cached.value;
      unawaited(
        _fetchAcademicProgressCoursesRemote(
          categoryId,
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return cached.value;
    }

    return _fetchAcademicProgressCoursesRemote(
      categoryId,
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  Future<List<PlanCourseEntry>> _fetchAcademicProgressCoursesRemote(
    String categoryId, {
    required bool silent,
    required bool bypassRemoteCache,
  }) async {
    final client = _client;
    if (isDemoMode || client == null || studySystemId.toLowerCase() != 'zf') {
      return const <PlanCourseEntry>[];
    }
    final gen = _sessionGeneration;
    final scope = _scopeStorageKey;
    if (!silent) {
      loadingPlanCategories = <String>{...loadingPlanCategories, categoryId};
      if (planCategoryErrors.containsKey(categoryId)) {
        final nextErr = Map<String, String>.of(planCategoryErrors)
          ..remove(categoryId);
        planCategoryErrors = nextErr;
      }
      notifyListeners();
    }
    try {
      final uname =
          identity.studentId.isEmpty ? accountKey : identity.studentId;
      final progress = academicProgress;
      final list = await _runNetworkAction(
        client,
        (c) => c.fetchAcademicProgressCourses(
          categoryId,
          schoolId: schoolId,
          accountKey: accountKey,
          systemId: studySystemId,
          username: uname,
          studentId: progress?.studentId.isNotEmpty == true
              ? progress!.studentId
              : null,
          xnm: progress?.cjlrxn.isNotEmpty == true ? progress!.cjlrxn : null,
          xqm: progress?.cjlrxq.isNotEmpty == true ? progress!.cjlrxq : null,
        ),
        bypassRemoteCache: bypassRemoteCache,
      );
      if (gen != _sessionGeneration) return const <PlanCourseEntry>[];
      planCoursesByCategory = <String, List<PlanCourseEntry>>{
        ...planCoursesByCategory,
        categoryId: list,
      };
      if (planCategoryErrors.containsKey(categoryId)) {
        final nextErr = Map<String, String>.of(planCategoryErrors)
          ..remove(categoryId);
        planCategoryErrors = nextErr;
      }
      final savedAt = await _cache.writePlanCourses(scope, categoryId, list);
      _setCacheTimestamp(
        AcademicCacheKind.planCourses,
        savedAt,
        subKey: categoryId,
      );
      return list;
    } on AcademicException catch (error) {
      if (gen == _sessionGeneration) {
        if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
          _recordNetworkUnreachable(error);
        }
        if (!silent) {
          final msg = _formatAcademicFailure('查询培养方案课程', error);
          planCategoryErrors = <String, String>{
            ...planCategoryErrors,
            categoryId: msg,
          };
          lastError = msg;
          statusMessage = lastError!;
        }
      }
      return planCoursesByCategory[categoryId] ?? const <PlanCourseEntry>[];
    } finally {
      if (gen == _sessionGeneration) {
        if (!silent) {
          loadingPlanCategories =
              loadingPlanCategories.difference(<String>{categoryId});
        }
        notifyListeners();
      }
    }
  }

  /// 按需加载全天候已选课程名单（`N255010`，按学期 2 小时本地缓存 + SWR）。
  Future<void> loadEnrolledCourses({
    String? termId,
    bool forceRefresh = false,
  }) async {
    if (isDemoMode) {
      enrolledCourses = _demoEnrolledCourses;
      hasLoadedEnrolledCourses = true;
      notifyListeners();
      return;
    }
    final client = _client;
    if (client == null) return;
    await _ensureStudySystemDetected(client);
    if (studySystemId.toLowerCase() != 'zf') {
      hasLoadedEnrolledCourses = true;
      notifyListeners();
      return;
    }

    if ((termId == null || termId.trim().isEmpty) && scheduleTermId.isEmpty) {
      try {
        await ensureCatalogLoaded();
      } catch (_) {}
    }

    final targetTerm = (termId != null && termId.trim().isNotEmpty)
        ? termId.trim()
        : scheduleTermId.trim();
    final scope = _scopeStorageKey;
    final cached = _cache.readEnrolledCourses(scope, targetTerm);
    if (!forceRefresh && cached != null) {
      final needsApply =
          !hasLoadedEnrolledCourses || _loadedEnrolledTermId != targetTerm;
      if (needsApply) {
        enrolledCourses = cached.value;
        hasLoadedEnrolledCourses = true;
        _loadedEnrolledTermId = targetTerm;
        _setCacheTimestamp(
          AcademicCacheKind.enrolledCourses,
          cached.cachedAtMs,
          subKey: targetTerm,
        );
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchEnrolledCoursesRemote(
          targetTerm: targetTerm,
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    await _fetchEnrolledCoursesRemote(
      targetTerm: targetTerm,
      silent: false,
      bypassRemoteCache: forceRefresh,
    );
  }

  /// 仅供 AI 工具使用的无副作用已选课程查询：
  /// 按指定学期（缺省为当前课表学期 `scheduleTermId`）返回真实对应学期的已选名单，
  /// 绝不将用户在课程页查看其他学期时加载的 `enrolledCourses` 错标为当前课表学期，也不篡改页面状态。
  Future<({String termId, List<EnrolledCourseEntry> courses})>
      queryEnrolledCoursesForAi({String? termId}) async {
    if (isDemoMode) {
      final resolvedTerm = (termId != null && termId.trim().isNotEmpty)
          ? termId.trim()
          : scheduleTermId;
      return (termId: resolvedTerm, courses: _demoEnrolledCourses);
    }

    final client = _client;
    if (client == null) {
      return (termId: _loadedEnrolledTermId, courses: enrolledCourses);
    }
    // 账号切换会递增会话代次：过期请求既不回填新账号状态，也不返回旧账号数据。
    final gen = _sessionGeneration;
    const stale = <EnrolledCourseEntry>[];
    await _ensureStudySystemDetected(client);
    if (gen != _sessionGeneration) return (termId: '', courses: stale);
    if (studySystemId.toLowerCase() != 'zf') {
      return (termId: scheduleTermId, courses: const <EnrolledCourseEntry>[]);
    }

    if ((termId == null || termId.trim().isEmpty) && scheduleTermId.isEmpty) {
      try {
        await ensureCatalogLoaded();
      } catch (_) {}
      if (gen != _sessionGeneration) return (termId: '', courses: stale);
    }

    final targetTerm = (termId != null && termId.trim().isNotEmpty)
        ? termId.trim()
        : scheduleTermId.trim();

    if (hasLoadedEnrolledCourses && _loadedEnrolledTermId == targetTerm) {
      return (termId: targetTerm, courses: enrolledCourses);
    }

    final scope = _scopeStorageKey;
    final cached = _cache.readEnrolledCourses(scope, targetTerm);
    if (cached != null && cached.isFresh) {
      return (termId: targetTerm, courses: cached.value);
    }

    try {
      final uname =
          identity.studentId.isEmpty ? accountKey : identity.studentId;
      final fetched = await _runNetworkAction(
        client,
        (c) => c.fetchEnrolledCourses(
          schoolId: schoolId,
          accountKey: accountKey,
          systemId: studySystemId,
          username: uname,
          termId: targetTerm,
        ),
        bypassRemoteCache: false,
      );
      await _cache.writeEnrolledCourses(scope, targetTerm, fetched);
      if (gen != _sessionGeneration) {
        return (termId: targetTerm, courses: stale);
      }
      if (!hasLoadedEnrolledCourses) {
        enrolledCourses = fetched;
        hasLoadedEnrolledCourses = true;
        _loadedEnrolledTermId = targetTerm;
        notifyListeners();
      }
      return (termId: targetTerm, courses: fetched);
    } catch (_) {
      if (gen != _sessionGeneration) {
        return (termId: targetTerm, courses: stale);
      }
      if (cached != null) {
        return (termId: targetTerm, courses: cached.value);
      }
      return (termId: targetTerm, courses: const <EnrolledCourseEntry>[]);
    }
  }

  Future<void> _fetchEnrolledCoursesRemote({
    required String targetTerm,
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    final loadKey = 'enrolled:$targetTerm';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null || studySystemId.toLowerCase() != 'zf') {
          return;
        }
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;

        Future<void> execute() async {
          try {
            final uname =
                identity.studentId.isEmpty ? accountKey : identity.studentId;
            final fetched = await _runNetworkAction(
              client,
              (c) => c.fetchEnrolledCourses(
                schoolId: schoolId,
                accountKey: accountKey,
                systemId: studySystemId,
                username: uname,
                termId: targetTerm,
              ),
              bypassRemoteCache: bypassRemoteCache,
            );
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            enrolledCourses = fetched;
            hasLoadedEnrolledCourses = true;
            _loadedEnrolledTermId = targetTerm;
            final savedAt = await _cache.writeEnrolledCourses(
              scope,
              targetTerm,
              fetched,
            );
            _setCacheTimestamp(
              AcademicCacheKind.enrolledCourses,
              savedAt,
              subKey: targetTerm,
            );
            if (!silent) {
              statusMessage =
                  '已同步 ${targetTerm.isEmpty ? "当前" : targetTerm} 学期已选名单（${enrolledCourses.length} 门）';
            }
            notifyListeners();
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure(
                '同步已选名单',
                error,
                cachedAgeLabel: hasLoadedEnrolledCourses
                    ? formatCacheAgeLabel(
                        AcademicCacheKind.enrolledCourses,
                        subKey: _loadedEnrolledTermId,
                      )
                    : null,
              );
              statusMessage = lastError!;
            }
            notifyListeners();
          } catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (!silent) {
              lastError = '加载已选名单异常：$error';
              statusMessage = lastError!;
              notifyListeners();
            }
          }
        }

        if (silent) {
          await execute();
          return;
        }
        await _runBusy(
          onStart: () => isLoadingEnrolledCourses = true,
          () async {
            try {
              await execute();
            } finally {
              isLoadingEnrolledCourses = false;
            }
          },
        );
      },
    );
  }

  /// 动态加载当前高校的空教室校区与场地类型元数据（新正方 `N2155`，7 天本地缓存 + SWR）。
  Future<void> loadEmptyClassroomFilters({bool force = false}) async {
    if (isDemoMode) {
      availableCampuses = _demoCampuses;
      availableRoomTypes = _demoRoomTypes;
      _hasLoadedClassroomFilters = true;
      notifyListeners();
      return;
    }
    final client = _client;
    if (client == null) return;
    await _ensureStudySystemDetected(client);
    if (studySystemId.toLowerCase() != 'zf') {
      return;
    }

    final scope = _scopeStorageKey;
    final cached = _cache.readClassroomFilters(scope);
    if (!force && cached != null && !cached.value.isEmpty) {
      if (!_hasLoadedClassroomFilters) {
        if (cached.value.campuses.isNotEmpty) {
          availableCampuses = cached.value.campuses;
        }
        if (cached.value.roomTypes.isNotEmpty) {
          availableRoomTypes = cached.value.roomTypes;
        }
        _hasLoadedClassroomFilters = true;
        _setCacheTimestamp(
          AcademicCacheKind.classroomFilters,
          cached.cachedAtMs,
        );
        notifyListeners();
      }
      if (cached.isFresh) return;
      unawaited(
        _fetchClassroomFiltersRemote(
          silent: true,
          bypassRemoteCache: false,
        ),
      );
      return;
    }

    if (_hasLoadedClassroomFilters && !force) return;
    await _fetchClassroomFiltersRemote(
      silent: false,
      bypassRemoteCache: force,
    );
  }

  Future<void> _fetchClassroomFiltersRemote({
    required bool silent,
    required bool bypassRemoteCache,
  }) {
    const loadKey = 'classroomFilters';
    return _dedupeLoad(
      loadKey,
      joinExisting: !bypassRemoteCache,
      () async {
        final client = _client;
        if (isDemoMode || client == null || studySystemId.toLowerCase() != 'zf') {
          return;
        }
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);
        final scope = _scopeStorageKey;
        if (!silent) {
          isLoadingClassroomFilters = true;
          notifyListeners();
        }
        try {
          final uname =
              identity.studentId.isEmpty ? accountKey : identity.studentId;
          final fetched = await _runNetworkAction(
            client,
            (c) => c.fetchEmptyClassroomFilters(
              schoolId: schoolId,
              accountKey: accountKey,
              systemId: studySystemId,
              username: uname,
            ),
            bypassRemoteCache: bypassRemoteCache,
          );
          if (!_isCurrentLoad(loadKey, gen, seq)) return;
          if (fetched.campuses.isNotEmpty) {
            availableCampuses = fetched.campuses;
          }
          if (fetched.roomTypes.isNotEmpty) {
            availableRoomTypes = fetched.roomTypes;
          }
          if (!fetched.isEmpty) {
            final savedAt =
                await _cache.writeClassroomFilters(scope, fetched);
            _setCacheTimestamp(AcademicCacheKind.classroomFilters, savedAt);
          }
          _hasLoadedClassroomFilters = true;
        } on AcademicException {
          // 非致命：保持预设或通用降级选项，不阻断空教室查询。
        } catch (_) {
          // 离线最小夹具或非标准入口页安全回退。
        } finally {
          if (gen == _sessionGeneration) {
            if (!silent) {
              isLoadingClassroomFilters = false;
            }
            notifyListeners();
          }
        }
      },
    );
  }

  /// 空闲教室查询（`N2155`，不落盘本地缓存；`forceRefresh` 时穿透 Worker 2 分钟缓存）。
  Future<List<EmptyClassroom>> searchEmptyClassrooms(
    EmptyClassroomQuery query, {
    bool forceRefresh = false,
  }) async {
    if (isDemoMode) {
      hasSearchedEmptyClassrooms = true;
      final campusOpt = effectiveCampuses
          .where((c) => c.id == query.campusId)
          .firstOrNull;
      final roomTypeOpt = effectiveRoomTypes
          .where((r) => r.id == query.roomTypeId)
          .firstOrNull;
      emptyClassrooms = _demoEmptyClassrooms.where((room) {
        if (campusOpt != null &&
            campusOpt.id.isNotEmpty &&
            room.campus.isNotEmpty &&
            room.campus != campusOpt.name) {
          return false;
        }
        if (roomTypeOpt != null &&
            roomTypeOpt.id.isNotEmpty &&
            room.type != roomTypeOpt.name) {
          return false;
        }
        final kw = query.roomNameKeyword.trim().isNotEmpty
            ? query.roomNameKeyword.trim()
            : query.building.trim();
        if (kw.isNotEmpty &&
            !room.building.contains(kw) &&
            !room.name.contains(kw)) {
          return false;
        }
        return true;
      }).toList(growable: false);
      statusMessage = '演示查询完成：找到 ${emptyClassrooms.length} 间空闲教室';
      notifyListeners();
      return emptyClassrooms;
    }

    final client = _client;
    if (client == null || studySystemId.toLowerCase() != 'zf') {
      return const <EmptyClassroom>[];
    }

    return _runBusy(() async {
      try {
        final uname =
            identity.studentId.isEmpty ? accountKey : identity.studentId;
        final effectiveQuery = EmptyClassroomQuery(
          campusId: query.campusId,
          termId: query.termId ?? (scheduleTermId.isEmpty ? null : scheduleTermId),
          week: query.week,
          weeks: query.weeks,
          dayOfWeek: query.dayOfWeek,
          daysOfWeek: query.daysOfWeek,
          startPeriod: query.startPeriod,
          endPeriod: query.endPeriod,
          building: query.building,
          roomTypeId: query.roomTypeId,
          roomNameKeyword: query.roomNameKeyword,
          minSeats: query.minSeats,
          maxSeats: query.maxSeats,
          pageSize: query.pageSize,
          page: query.page,
        );
        emptyClassrooms = await _runNetworkAction(
          client,
          (c) => c.queryEmptyClassrooms(
            effectiveQuery,
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            username: uname,
          ),
          bypassRemoteCache: forceRefresh,
        );
        hasSearchedEmptyClassrooms = true;
        statusMessage = '查询完成：共找到 ${emptyClassrooms.length} 间空闲教室';
        return emptyClassrooms;
      } on AcademicException catch (error) {
        lastError = _formatAcademicFailure('查询空教室', error);
        statusMessage = lastError!;
        return const <EmptyClassroom>[];
      }
    });
  }

  // ===================== 课表周视图、校区作息同步与导出 =====================

  String get _scopeStorageKey => isDemoMode ? 'demo' : '$schoolId::$accountKey';

  Schedule? _cachedDisplaySchedule;
  int _cachedDisplayScheduleLen = -1;
  List<CustomCourseItem>? _cachedDisplayCustomCourses;
  int _cachedDisplayCustomLen = -1;
  List<ScheduleDisplayItem>? _cachedAllDisplayItems;
  List<IcsEntry>? _cachedDisplayIcsEntries;
  List<ScheduleConflict>? _cachedAllConflicts;

  ScheduleOverrideResolver? _cachedOverrideResolver;
  SemesterStart? _cachedOverrideStart;
  int _cachedOverrideTotalWeeks = -1;
  List<ScheduleDateOverride>? _cachedOverrideList;
  int _cachedOverrideListLen = -1;

  List<ScheduleDisplayItem>? _weekCacheItems;
  ScheduleOverrideResolver? _weekCacheResolver;
  List<SandboxCandidate>? _weekCacheSandbox;
  int _weekCacheSandboxLen = -1;
  bool _weekCacheShowSandbox = false;
  bool _weekCacheShowNonCurrent = false;
  final Map<int, List<ScheduleDisplayItem>> _cachedActiveItemsByWeek =
      <int, List<ScheduleDisplayItem>>{};
  final Map<(int, bool), List<ScheduleDisplayItem>> _cachedGridItemsByWeek =
      <(int, bool), List<ScheduleDisplayItem>>{};
  final Map<(int, bool), List<IcsEntry>> _cachedEntriesByWeek =
      <(int, bool), List<IcsEntry>>{};
  final Map<int, List<ScheduleConflict>> _cachedConflictsByWeek =
      <int, List<ScheduleConflict>>{};
  final Map<int, Set<int>> _cachedConflictingIndicesByWeek = <int, Set<int>>{};
  final Map<int, List<WeekGridPlacement>> _cachedWeekPlacements =
      <int, List<WeekGridPlacement>>{};

  void _ensureDisplayItemsCacheCurrent() {
    if (identical(_cachedDisplaySchedule, schedule) &&
        _cachedDisplayScheduleLen == schedule.entries.length &&
        identical(_cachedDisplayCustomCourses, customCourses) &&
        _cachedDisplayCustomLen == customCourses.length &&
        _cachedAllDisplayItems != null) {
      return;
    }
    _cachedDisplaySchedule = schedule;
    _cachedDisplayScheduleLen = schedule.entries.length;
    _cachedDisplayCustomCourses = customCourses;
    _cachedDisplayCustomLen = customCourses.length;
    _cachedAllDisplayItems = List<ScheduleDisplayItem>.unmodifiable(
      <ScheduleDisplayItem>[
        for (final s in schedule.entries)
          ScheduleDisplayItem(
            ics: s.toIcsEntry(),
            scheduleEntry: s,
          ),
        for (final c in customCourses)
          ScheduleDisplayItem(
            ics: IcsEntry(
              name: c.name,
              teacher: c.teacher,
              location: c.location,
              day: c.day.clamp(1, 7),
              startPeriod: c.startPeriod,
              endPeriod:
                  c.endPeriod < c.startPeriod ? c.startPeriod : c.endPeriod,
              weeks: c.toIcsEntry().weeks,
              weeksText: c.weeksText,
            ),
            customCourse: c,
          ),
      ],
    );
    _cachedDisplayIcsEntries = null;
    _cachedAllConflicts = null;
  }

  ScheduleOverrideResolver get _overrideResolver {
    final prevStart = _cachedOverrideStart;
    final sameStart = prevStart != null &&
        prevStart.year == semesterStart.year &&
        prevStart.month == semesterStart.month &&
        prevStart.day == semesterStart.day;
    if (_cachedOverrideResolver != null &&
        sameStart &&
        _cachedOverrideTotalWeeks == totalWeeks &&
        identical(_cachedOverrideList, scheduleOverrides) &&
        _cachedOverrideListLen == scheduleOverrides.length) {
      return _cachedOverrideResolver!;
    }
    _cachedOverrideStart = semesterStart;
    _cachedOverrideTotalWeeks = totalWeeks;
    _cachedOverrideList = scheduleOverrides;
    _cachedOverrideListLen = scheduleOverrides.length;
    return _cachedOverrideResolver = ScheduleOverrideResolver(
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      overrides: scheduleOverrides,
    );
  }

  void _ensureWeekCacheCurrent() {
    final items = allDisplayItems;
    final resolver = _overrideResolver;
    if (identical(_weekCacheItems, items) &&
        identical(_weekCacheResolver, resolver) &&
        identical(_weekCacheSandbox, sandboxCourses) &&
        _weekCacheSandboxLen == sandboxCourses.length &&
        _weekCacheShowSandbox == showSandboxOnSchedule &&
        _weekCacheShowNonCurrent == showNonCurrentWeekCourses) {
      return;
    }
    _weekCacheItems = items;
    _weekCacheResolver = resolver;
    _weekCacheSandbox = sandboxCourses;
    _weekCacheSandboxLen = sandboxCourses.length;
    _weekCacheShowSandbox = showSandboxOnSchedule;
    _weekCacheShowNonCurrent = showNonCurrentWeekCourses;
    _cachedActiveItemsByWeek.clear();
    _cachedGridItemsByWeek.clear();
    _cachedEntriesByWeek.clear();
    _cachedConflictsByWeek.clear();
    _cachedConflictingIndicesByWeek.clear();
    _cachedWeekPlacements.clear();
  }

  List<ScheduleDisplayItem> get allDisplayItems {
    _ensureDisplayItemsCacheCurrent();
    return _cachedAllDisplayItems!;
  }

  List<IcsEntry> get displayIcsEntries {
    _ensureDisplayItemsCacheCurrent();
    return _cachedDisplayIcsEntries ??= List<IcsEntry>.unmodifiable(
      _cachedAllDisplayItems!.map((e) => e.ics),
    );
  }

  /// 查询指定教学周内某一星期对应的调休/放假状态（用于周/日视图表头角标提示）。
  ResolvedTeachingDay resolveTeachingDayForWeek(int week, int weekday) {
    final resolver = _overrideResolver;
    final startSerial = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final daySerial = startSerial + (week - 1) * 7 + (weekday.clamp(1, 7) - 1);
    return resolver.resolveSerial(daySerial);
  }

  List<ScheduleDisplayItem> activeDisplayItemsForWeek(int week) {
    _ensureWeekCacheCurrent();
    final cached = _cachedActiveItemsByWeek[week];
    if (cached != null) return cached;

    final resolver = _overrideResolver;
    final items = allDisplayItems;
    if (!resolver.hasActiveOverrides) {
      return _cachedActiveItemsByWeek[week] =
          List<ScheduleDisplayItem>.unmodifiable(
        items
            .where((e) => e.ics.weeks.isEmpty || e.ics.weeks.contains(week))
            .map((e) => e.copyWith(isCurrentWeek: true)),
      );
    }

    final startSerial = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final result = <ScheduleDisplayItem>[];
    for (var day = 1; day <= 7; day++) {
      final resolved = resolver.resolveSerial(
        startSerial + (week - 1) * 7 + (day - 1),
      );
      if (!resolved.hasActiveClasses ||
          resolved.effectiveTeachingWeek == null ||
          resolved.effectiveWeekday == null) {
        continue;
      }
      final srcWeek = resolved.effectiveTeachingWeek!;
      final srcDay = resolved.effectiveWeekday!;
      for (final item in items) {
        if (item.ics.day != srcDay) continue;
        if (item.ics.weeks.isNotEmpty && !item.ics.weeks.contains(srcWeek)) {
          continue;
        }
        final remappedIcs = item.ics.day == day
            ? item.ics
            : IcsEntry(
                name: item.ics.name,
                teacher: item.ics.teacher,
                location: item.ics.location,
                day: day,
                startPeriod: item.ics.startPeriod,
                endPeriod: item.ics.endPeriod,
                weeks: item.ics.weeks,
                weeksText: item.ics.weeksText,
              );
        result.add(
          item.copyWith(
            ics: remappedIcs,
            isCurrentWeek: true,
            makeupLabel: resolved.isMakeup ? resolved.overrideLabel : '',
          ),
        );
      }
    }
    return _cachedActiveItemsByWeek[week] =
        List<ScheduleDisplayItem>.unmodifiable(result);
  }

  /// 生成周视图网格展示项：当开启 [showNonCurrentWeekCourses] 时，在无本周课的空闲节次格展示半透明 `[非本周]` 课程；
  /// 当开启 [showSandboxOnSchedule] 且存在启用中的选课沙盘候选时，叠加 `[沙盘]` 预选图层（绝不污染提醒与导出）。
  List<ScheduleDisplayItem> gridDisplayItemsForWeek(
    int week, {
    bool includeSandbox = true,
  }) {
    _ensureWeekCacheCurrent();
    final cacheKey = (week, includeSandbox);
    final cached = _cachedGridItemsByWeek[cacheKey];
    if (cached != null) return cached;

    final active = activeDisplayItemsForWeek(week);
    final combined = <ScheduleDisplayItem>[...active];

    if (includeSandbox && showSandboxOnSchedule && sandboxCourses.isNotEmpty) {
      final resolver = _overrideResolver;
      final startSerial = CivilDate.daysFromCivil(
        semesterStart.year,
        semesterStart.month,
        semesterStart.day,
      );
      for (final cand in sandboxCourses) {
        if (!cand.enabled) continue;
        final slots = cand.toIcsEntries(defaultTotalWeeks: totalWeeks);
        for (final slot in slots) {
          if (slot.weeks.isNotEmpty && !slot.weeks.contains(week)) continue;
          final resolved = resolver.resolveSerial(
            startSerial + (week - 1) * 7 + (slot.day.clamp(1, 7) - 1),
          );
          if (resolved.isHolidayCancelled) continue;
          combined.add(
            ScheduleDisplayItem(
              ics: slot,
              sandboxCandidate: cand,
              isCurrentWeek: true,
            ),
          );
        }
      }
    }

    if (!showNonCurrentWeekCourses) {
      return _cachedGridItemsByWeek[cacheKey] =
          List<ScheduleDisplayItem>.unmodifiable(combined);
    }

    for (final candidate in allDisplayItems) {
      final inWeek =
          candidate.ics.weeks.isEmpty || candidate.ics.weeks.contains(week);
      if (inWeek) continue;
      final resolved = resolveTeachingDayForWeek(week, candidate.ics.day);
      if (resolved.isHolidayCancelled || resolved.isMakeup) continue;
      final overlapsOccupied = combined.any(
        (existing) =>
            existing.ics.day == candidate.ics.day &&
            existing.ics.startPeriod <= candidate.ics.endPeriod &&
            candidate.ics.startPeriod <= existing.ics.endPeriod,
      );
      if (!overlapsOccupied) {
        combined.add(candidate.copyWith(isCurrentWeek: false));
      }
    }
    return _cachedGridItemsByWeek[cacheKey] =
        List<ScheduleDisplayItem>.unmodifiable(combined);
  }

  List<IcsEntry> entriesForWeek(int week, {bool includeSandbox = false}) {
    _ensureWeekCacheCurrent();
    final cacheKey = (week, includeSandbox);
    final cached = _cachedEntriesByWeek[cacheKey];
    if (cached != null) return cached;

    if (!includeSandbox) {
      return _cachedEntriesByWeek[cacheKey] = List<IcsEntry>.unmodifiable(
        activeDisplayItemsForWeek(week).map((e) => e.ics),
      );
    }
    return _cachedEntriesByWeek[cacheKey] = List<IcsEntry>.unmodifiable(
      gridDisplayItemsForWeek(week, includeSandbox: true)
          .where((e) => e.isCurrentWeek)
          .map((e) => e.ics),
    );
  }

  List<ScheduleConflict> get allConflicts {
    _ensureDisplayItemsCacheCurrent();
    return _cachedAllConflicts ??= ScheduleConflicts.find(displayIcsEntries);
  }

  List<ScheduleConflict> conflictsForWeek(int week) {
    _ensureWeekCacheCurrent();
    return _cachedConflictsByWeek[week] ??= ScheduleConflicts.find(
      entriesForWeek(
        week,
        includeSandbox: showSandboxOnSchedule && sandboxCourses.isNotEmpty,
      ),
    );
  }

  Set<int> conflictingIndicesForWeek(int week) {
    _ensureWeekCacheCurrent();
    return _cachedConflictingIndicesByWeek[week] ??=
        ScheduleConflicts.conflictingIndices(
      entriesForWeek(
        week,
        includeSandbox: showSandboxOnSchedule && sandboxCourses.isNotEmpty,
      ),
    );
  }

  List<WeekGridPlacement> weekPlacements(int week) {
    _ensureWeekCacheCurrent();
    return _cachedWeekPlacements[week] ??= WeekGridPlanner.place(
      gridDisplayItemsForWeek(week).map((e) => e.ics).toList(growable: false),
    );
  }

  void setCurrentWeek(int week) {
    final next = week.clamp(1, totalWeeks);
    if (currentWeek == next) return;
    currentWeek = next;
    notifyListeners();
  }

  void jumpToActualCurrentWeek() {
    final target = actualCurrentWeek;
    if (target != null) {
      setCurrentWeek(target);
    }
  }

  void setShowNonCurrentWeekCourses(bool value) {
    if (showNonCurrentWeekCourses == value) return;
    showNonCurrentWeekCourses = value;
    notifyListeners();
  }

  Future<void> saveScheduleSettings({
    required SemesterStart start,
    required int weeks,
    required List<PeriodTime> periods,
  }) async {
    semesterStart = start;
    totalWeeks = weeks.clamp(1, 30);
    periodTimes = periods.isEmpty ? IcsExport.defaultPeriodTimes : periods;
    if (!isDemoMode) {
      await _prefs.saveSemesterStartForTerm(scheduleTermId, semesterStart);
      if (scheduleTermId.trim().isNotEmpty) {
        await _prefs.putString(
          '$_kUserCustomSemesterStartPrefix${scheduleTermId.trim()}',
          '1',
        );
      }
      await _prefs.putString(_kUserCustomTotalWeeks, '1');
      await _prefs.putString(_kUserCustomPeriodTimes, '1');
    } else {
      _demoSemesterStartByTerm[scheduleTermId.trim()] = semesterStart;
    }
    await _prefs.setTotalWeeks(totalWeeks);
    await _prefs.savePeriodTimes(periodTimes);
    _syncSemesterStartAndWeekForActiveTerm(resetBrowsingWeek: false);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '作息时间表与学期周数已保存';
    notifyListeners();
  }

  /// 从教务同步校区官方作息时间表（若无实连或教务返回为空，按当前高校预设或通用标准 12 节回退）。
  Future<List<PeriodTime>> syncCampusBellSchedule(String campusId) async {
    final preset = activeSchoolPreset;
    List<PeriodTime> fallbackPeriods() =>
        preset?.resolveFallbackBellSchedule(campusId) ??
        IcsExport.defaultPeriodTimes;

    if (isDemoMode || _client == null || studySystemId.toLowerCase() != 'zf') {
      final fallback = fallbackPeriods();
      periodTimes = fallback;
      await _prefs.savePeriodTimes(periodTimes);
      await _rescheduleNotificationsIfNeeded();
      await _pushGlanceSnapshot();
      if (!isDemoMode) {
        _scheduleAutoCloudCalendarSync();
      }
      statusMessage = preset != null
          ? '已应用 ${preset.profile.schoolName} 标准 ${fallback.length} 节作息表'
          : '当前为演示/非新正方模式，已应用通用标准 ${fallback.length} 节作息表';
      notifyListeners();
      return fallback;
    }

    return _runBusy(() async {
      try {
        final uname =
            identity.studentId.isEmpty ? accountKey : identity.studentId;
        final fetched = await _runNetworkAction(
          _client!,
          (c) => c.fetchCampusBellSchedule(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            username: uname,
            termId: scheduleTermId.isEmpty ? null : scheduleTermId,
            campusId: campusId.trim().isEmpty ? '1' : campusId.trim(),
          ),
          bypassRemoteCache: true,
        );
        final resolved = fetched.isNotEmpty ? fetched : fallbackPeriods();
        periodTimes = resolved;
        await _prefs.savePeriodTimes(periodTimes);
        await _rescheduleNotificationsIfNeeded();
        await _pushGlanceSnapshot();
        _scheduleAutoCloudCalendarSync();
        statusMessage = fetched.isNotEmpty
            ? '已从教务同步校区官方作息（共 ${resolved.length} 节）'
            : (preset != null
                ? '教务未返回自定义节次，已应用 ${preset.profile.schoolName} 标准 ${resolved.length} 节作息'
                : '教务未返回自定义节次，已保持通用标准 ${resolved.length} 节作息（可在下方一键推算）');
        return resolved;
      } on AcademicException catch (error) {
        lastError = '同步校区作息失败（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
        return periodTimes;
      }
    });
  }

  List<PeriodTime> buildQuickPeriods(PeriodScheduleSpec spec) =>
      PeriodScheduleBuilder.build(spec);

  Future<void> resetDefaultPeriods() async {
    periodTimes = IcsExport.defaultPeriodTimes;
    await _prefs.savePeriodTimes(periodTimes);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    notifyListeners();
  }

  List<ScheduleConflict> previewCustomCourseConflicts(CustomCourseItem draft) {
    final nextCustom = <CustomCourseItem>[
      ...customCourses.where((c) => c.id != draft.id),
      draft,
    ];
    final previewEntries = <IcsEntry>[
      for (final s in schedule.entries) s.toIcsEntry(),
      for (final c in nextCustom) c.toIcsEntry(),
    ];
    return ScheduleConflicts.find(previewEntries);
  }

  Future<void> upsertCustomCourse(CustomCourseItem item) async {
    final updated = <CustomCourseItem>[
      ...customCourses.where((c) => c.id != item.id),
      item,
    ];
    customCourses = updated;
    await _prefs.saveCustomCourses(_scopeStorageKey, updated);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已保存自定义课程「${item.name}」';
    notifyListeners();
  }

  Future<void> removeCustomCourse(String id) async {
    customCourses =
        customCourses.where((c) => c.id != id).toList(growable: false);
    await _prefs.saveCustomCourses(_scopeStorageKey, customCourses);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已移除自定义课程';
    notifyListeners();
  }

  List<ScheduleConflict> previewBatchCustomCourseConflicts(
    List<CustomCourseItem> drafts,
  ) {
    final draftIds = drafts.map((d) => d.id).toSet();
    final nextCustom = <CustomCourseItem>[
      ...customCourses.where((c) => !draftIds.contains(c.id)),
      ...drafts,
    ];
    final previewEntries = <IcsEntry>[
      for (final s in schedule.entries) s.toIcsEntry(),
      for (final c in nextCustom) c.toIcsEntry(),
    ];
    return ScheduleConflicts.find(previewEntries);
  }

  Future<int> upsertBatchCustomCourses(List<CustomCourseItem> items) async {
    final valid = items.where((e) => e.name.trim().isNotEmpty).toList();
    if (valid.isEmpty) return 0;
    final incomingIds = valid.map((e) => e.id).toSet();
    final updated = <CustomCourseItem>[
      ...customCourses.where((c) => !incomingIds.contains(c.id)),
      ...valid,
    ];
    customCourses = updated;
    await _prefs.saveCustomCourses(_scopeStorageKey, updated);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已批量导入 ${valid.length} 条自定义课程/实验排课';
    notifyListeners();
    return valid.length;
  }

  // ── 节假日停课与调休补课规则管理 ──

  Future<void> upsertScheduleOverride(ScheduleDateOverride item) async {
    final cleanDate = ScheduleOverrideResolver.normalizeIsoDate(item.date);
    if (cleanDate.isEmpty) return;
    final normalized = item.copyWith(date: cleanDate);
    final updated = <ScheduleDateOverride>[
      ...scheduleOverrides.where(
        (o) => o.id != normalized.id && o.date != normalized.date,
      ),
      normalized,
    ]..sort((a, b) => a.date.compareTo(b.date));
    scheduleOverrides = List<ScheduleDateOverride>.unmodifiable(updated);
    await _prefs.saveScheduleOverrides(_scopeStorageKey, scheduleOverrides);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已保存调休/放假规则（${normalized.date}）';
    notifyListeners();
  }

  Future<int> applyScheduleOverridePreset(
    List<ScheduleDateOverride> presetRules,
  ) async {
    if (presetRules.isEmpty) return 0;
    final byDate = <String, ScheduleDateOverride>{
      for (final existing in scheduleOverrides) existing.date: existing,
    };
    for (final rule in presetRules) {
      final cleanDate = ScheduleOverrideResolver.normalizeIsoDate(rule.date);
      if (cleanDate.isEmpty) continue;
      byDate[cleanDate] = rule.copyWith(date: cleanDate);
    }
    final updated = byDate.values.toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    scheduleOverrides = List<ScheduleDateOverride>.unmodifiable(updated);
    await _prefs.saveScheduleOverrides(_scopeStorageKey, scheduleOverrides);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已应用节假日放假模板（当前共 ${scheduleOverrides.length} 条规则）';
    notifyListeners();
    return presetRules.length;
  }

  Future<void> removeScheduleOverride(String id) async {
    scheduleOverrides = scheduleOverrides
        .where((o) => o.id != id)
        .toList(growable: false);
    await _prefs.saveScheduleOverrides(_scopeStorageKey, scheduleOverrides);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已移除调休/放假规则';
    notifyListeners();
  }

  Future<void> clearScheduleOverrides() async {
    if (scheduleOverrides.isEmpty) return;
    scheduleOverrides = const <ScheduleDateOverride>[];
    await _prefs.saveScheduleOverrides(_scopeStorageKey, scheduleOverrides);
    await _rescheduleNotificationsIfNeeded();
    await _pushGlanceSnapshot();
    if (!isDemoMode) {
      _scheduleAutoCloudCalendarSync();
    }
    statusMessage = '已清空全部调休与放假规则';
    notifyListeners();
  }

  // ── 选课沙盘图层（Schedule Sandbox）与一键转抢课队列 ──

  SandboxReport get sandboxReport => ScheduleSandboxPlanner.analyze(
        baseSchedule: displayIcsEntries,
        candidates: sandboxCourses,
        defaultTotalWeeks: totalWeeks,
      );

  bool isInSandbox(String courseId, String sectionId) {
    final targetId = '${courseId.trim()}::${sectionId.trim()}';
    return sandboxCourses.any((c) => c.id == targetId);
  }

  void setShowSandboxOnSchedule(bool value) {
    if (showSandboxOnSchedule == value) return;
    showSandboxOnSchedule = value;
    notifyListeners();
  }

  Future<bool> toggleSandboxCandidate({
    required CourseOffer offer,
    CourseSection? section,
  }) async {
    final candidate = SandboxCandidate.fromOfferAndSection(
      offer: offer,
      section: section,
      scopeId: offer.scopeId.isNotEmpty ? offer.scopeId : selectedScopeId,
    );
    final exists = sandboxCourses.any((c) => c.id == candidate.id);
    if (exists) {
      sandboxCourses = sandboxCourses
          .where((c) => c.id != candidate.id)
          .toList(growable: false);
      await _prefs.saveSandboxCourses(_scopeStorageKey, sandboxCourses);
      statusMessage = '已从选课沙盘移除「${candidate.courseName}」';
      notifyListeners();
      return false;
    }
    sandboxCourses = <SandboxCandidate>[...sandboxCourses, candidate];
    showSandboxOnSchedule = true;
    await _prefs.saveSandboxCourses(_scopeStorageKey, sandboxCourses);
    statusMessage = '已加入选课沙盘：「${candidate.courseName}」（可在课表预览排课效果）';
    notifyListeners();
    return true;
  }

  Future<void> setSandboxCandidateEnabled(String id, bool enabled) async {
    sandboxCourses = <SandboxCandidate>[
      for (final c in sandboxCourses)
        if (c.id == id) c.copyWith(enabled: enabled) else c,
    ];
    await _prefs.saveSandboxCourses(_scopeStorageKey, sandboxCourses);
    notifyListeners();
  }

  Future<void> removeSandboxCandidate(String id) async {
    sandboxCourses =
        sandboxCourses.where((c) => c.id != id).toList(growable: false);
    await _prefs.saveSandboxCourses(_scopeStorageKey, sandboxCourses);
    notifyListeners();
  }

  Future<void> clearSandboxCandidates() async {
    if (sandboxCourses.isEmpty) return;
    sandboxCourses = const <SandboxCandidate>[];
    await _prefs.saveSandboxCourses(_scopeStorageKey, sandboxCourses);
    statusMessage = '已清空选课沙盘';
    notifyListeners();
  }

  /// 将沙盘中启用且具真实教务课程 ID 的候选一键转入本地抢课队列（零网络写发包，严守红线 #2）。
  Future<int> exportSandboxToGrabQueue({
    GrabMode mode = GrabMode.SCAVENGE,
  }) async {
    if (!isGrabFeatureEnabled) return 0;
    final exportable = sandboxCourses
        .where((c) => c.enabled && c.canExportToGrab)
        .toList(growable: false);
    if (exportable.isEmpty) return 0;
    if (_grabSession == null) _bindGrabSessionForCurrentContext();
    final session = _grabSession!;
    final alreadySelectedIds =
        selectedCourses.map((s) => s.courseId.trim()).toSet();
    var added = 0;
    for (final cand in exportable) {
      if (alreadySelectedIds.contains(cand.courseId)) continue;
      final scope = cand.scopeId.isNotEmpty
          ? cand.scopeId
          : (selectedScopeId.isEmpty ? 'default' : selectedScopeId);
      final task = GrabTask(
        id: 'task-${cand.courseId}-${cand.sectionId}',
        name:
            '${cand.courseName}（${cand.sectionName.isEmpty ? cand.sectionId : cand.sectionName}）',
        mode: mode,
        targets: <GrabTarget>[
          GrabTarget(
            roundId: scope,
            courseId: cand.courseId,
            teachingClassId: cand.sectionId,
            teacher: cand.teacher,
            timeSlot: cand.rawTime,
          ),
        ],
      );
      session.addTask(task);
      added += 1;
    }
    if (added > 0) {
      await _persistGrabQueue();
      _appendGrabLog('从选课沙盘批量转入 $added 门候选课程 [${mode.name}]');
      statusMessage = '已将沙盘中的 $added 门课程转入抢课队列（未启动发包，可在抢课页确认启动）';
      notifyListeners();
    }
    return added;
  }

  // ── 零 PII 多人空闲时段比对口令管理 ──

  List<FreeSlotParticipant> get freeSlotPeers {
    final out = <FreeSlotParticipant>[];
    for (final token in freeSlotPeerTokens) {
      final parsed = FreeSlotParticipant.tryDecodeShareToken(token);
      if (parsed != null) out.add(parsed);
    }
    return List<FreeSlotParticipant>.unmodifiable(out);
  }

  String buildSelfFreeSlotShareToken({String alias = '我'}) {
    final maxP = periodTimes.isEmpty
        ? 12
        : periodTimes.map((p) => p.period).reduce((a, b) => a > b ? a : b);
    return FreeSlotParticipant.fromSchedule(
      entries: displayIcsEntries,
      alias: alias,
      totalWeeks: totalWeeks,
      maxPeriod: maxP,
    ).encodeShareToken();
  }

  Future<FreeSlotParticipant?> addFreeSlotPeerToken(String rawInput) async {
    final parsed = FreeSlotParticipant.tryDecodeShareToken(rawInput);
    if (parsed == null) return null;
    final canonical = parsed.encodeShareToken();
    final updated = <String>[
      ...freeSlotPeerTokens.where((t) => t != canonical),
      canonical,
    ];
    freeSlotPeerTokens = List<String>.unmodifiable(updated);
    await _prefs.saveFreeSlotPeerTokens(_scopeStorageKey, freeSlotPeerTokens);
    notifyListeners();
    return parsed;
  }

  Future<void> removeFreeSlotPeerAt(int index) async {
    if (index < 0 || index >= freeSlotPeerTokens.length) return;
    final next = List<String>.of(freeSlotPeerTokens)..removeAt(index);
    freeSlotPeerTokens = List<String>.unmodifiable(next);
    await _prefs.saveFreeSlotPeerTokens(_scopeStorageKey, freeSlotPeerTokens);
    notifyListeners();
  }

  Future<void> clearFreeSlotPeers() async {
    if (freeSlotPeerTokens.isEmpty) return;
    freeSlotPeerTokens = const <String>[];
    await _prefs.saveFreeSlotPeerTokens(_scopeStorageKey, freeSlotPeerTokens);
    notifyListeners();
  }

  /// 提取当前学期（优先匹配 [scheduleTermId]，否则回退全部带有效日期的考试）可导出至日历的考试列表。
  List<ExamEntry> exportableExams({bool currentTermOnly = true}) {
    final validExams = exams
        .where((e) => ExamDates.of(e) != null)
        .toList(growable: false);
    if (!currentTermOnly || scheduleTermId.trim().isEmpty) {
      return validExams;
    }
    final activeTerm = scheduleTermId.trim();
    final matched = validExams
        .where((e) => e.termId.trim().isEmpty || e.termId.trim() == activeTerm)
        .toList(growable: false);
    return matched.isNotEmpty ? matched : validExams;
  }

  /// 预计算 `.ics` 导出的排课门次、展开课节事件数与考试事件数，确保确认框计数与实际写入的 VEVENT 一致。
  IcsExportPreview previewScheduleIcsExport() {
    final entries = displayIcsEntries;
    final periodMap = <int, PeriodTime>{
      for (final p in periodTimes) p.period: p,
    };
    final firstMondayDays = CivilDate.daysFromCivil(
      semesterStart.year,
      semesterStart.month,
      semesterStart.day,
    );
    final resolver = ScheduleOverrideResolver(
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      overrides: scheduleOverrides,
    );
    final activeMakeups = resolver.activeMakeupDays();
    var classEvents = 0;
    for (final entry in entries) {
      if (entry.day < 1 || entry.day > 7) continue;
      final opening = periodMap[entry.startPeriod];
      final closing = periodMap[entry.endPeriod];
      if (opening == null || closing == null) continue;
      if (!IcsExport.isClockText(opening.start) ||
          !IcsExport.isClockText(closing.end)) {
        continue;
      }
      final validWeeks =
          entry.weeks.where((w) => w >= 1 && w <= totalWeeks).toSet();
      for (final w in validWeeks) {
        final serial = firstMondayDays + (w - 1) * 7 + (entry.day - 1);
        if (!resolver.isNominalDateOverridden(serial)) {
          classEvents += 1;
        }
      }
      for (final makeup in activeMakeups) {
        if (makeup.effectiveWeekday == entry.day &&
            makeup.effectiveTeachingWeek != null &&
            validWeeks.contains(makeup.effectiveTeachingWeek)) {
          classEvents += 1;
        }
      }
    }
    final examCount = exportableExams().length;
    return IcsExportPreview(
      classEntryCount: entries.length,
      classEventCount: classEvents,
      examEventCount: examCount,
    );
  }

  /// 构建同步至 Worker `PUT /v1/calendar/snapshot` 的脱敏载荷（严格零 PII）。
  CalendarSyncPayload buildCurrentCalendarSyncPayload({
    int? defaultAlarmMinutes,
  }) {
    final cleanSchool = schoolName.trim();
    final calName =
        cleanSchool.isNotEmpty ? '$cleanSchool 课表' : 'CourseLens 课表';
    return CalendarSyncPayload(
      calendarName: calName,
      termId: scheduleTermId.trim(),
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      defaultAlarmMinutes:
          (defaultAlarmMinutes ?? reminderLeadMinutes).clamp(0, 120),
      periodTimes: periodTimes,
      entries: displayIcsEntries,
      exams: exportableExams(),
      dateOverrides: scheduleOverrides,
    );
  }

  Future<String?> exportScheduleIcs({
    bool includeExams = true,
    bool includeAlarms = true,
    int? classAlarmLeadMinutes,
  }) async {
    final entries = displayIcsEntries;
    final targetExams = includeExams ? exportableExams() : const <ExamEntry>[];
    if (entries.isEmpty && targetExams.isEmpty) {
      statusMessage = '当前课表为空，暂无可导出的课程或考试';
      notifyListeners();
      return null;
    }
    final leadMinutes =
        (classAlarmLeadMinutes ?? reminderLeadMinutes).clamp(0, 120);
    final ics = IcsExport.generate(
      entries: entries,
      exams: targetExams,
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      periodTimes: periodTimes,
      calendarName: '${schoolName}_课表',
      nowEpochSeconds: _nowEpoch(),
      includeClasses: entries.isNotEmpty,
      includeExams: includeExams && targetExams.isNotEmpty,
      includeAlarms: includeAlarms,
      classAlarmLeadMinutes: leadMinutes,
      dateOverrides: scheduleOverrides,
    );
    final saved = await _icsExporter(
      icsContent: ics,
      suggestedFileName:
          'courselens_${scheduleTermId.isEmpty ? 'schedule' : scheduleTermId}.ics',
    );
    if (saved != null) {
      statusMessage = '已导出标准 iCalendar (.ics)：$saved';
      notifyListeners();
    }
    return saved;
  }

  Future<String?> exportCurrentScheduleIcs({
    bool includeExams = true,
    bool includeAlarms = true,
    int? classAlarmLeadMinutes,
  }) =>
      exportScheduleIcs(
        includeExams: includeExams,
        includeAlarms: includeAlarms,
        classAlarmLeadMinutes: classAlarmLeadMinutes,
      );

  // ===================== 选课目录、选课关闭感知与显式确认选/退课 =====================

  /// 自主选课目录按需加载（红线 #3：绝不落盘持久化，但同会话内访问一次后缓存于内存，点击刷新可强制重载）。
  Future<void> ensureCourseCatalogLoaded() {
    if (isDemoMode) {
      if (hasLoadedCourseCatalog) return Future<void>.value();
      return loadCourseCatalog(silent: true);
    }
    if (hasLoadedCourseCatalog || isLoadingCourseCatalog) {
      return Future<void>.value();
    }
    return loadCourseCatalog(silent: false, forceRefresh: false);
  }

  Future<void> loadCourseCatalog({
    bool silent = false,
    bool forceRefresh = false,
  }) async {
    if (isDemoMode) {
      _initDemoSelectionSandbox();
      hasLoadedCourseCatalog = true;
      _bindGrabSessionForCurrentContext(preserveExistingTasks: true);
      if (!silent) notifyListeners();
      return;
    }
    final client = _client;
    if (client == null) return;
    await _ensureStudySystemDetected(client);
    if (!canSelectCourses) {
      hasLoadedCourseCatalog = true;
      notifyListeners();
      return;
    }

    const loadKey = 'courseCatalog';
    await _dedupeLoad(
      loadKey,
      joinExisting: !forceRefresh,
      () async {
        final gen = _sessionGeneration;
        final seq = _nextLoadSeq(loadKey);

        Future<void> loadCatalog() async {
          try {
            final result = await _runNetworkAction(
              client,
              (c) async {
                final scopes = await c.loadCourseScopes(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  systemId: studySystemId,
                );
                var nextScopeId = selectedScopeId;
                var offers = const <CourseOffer>[];
                if (scopes.isEmpty) {
                  nextScopeId = '';
                } else {
                  if (nextScopeId.isEmpty ||
                      !scopes.any((s) => s.id == nextScopeId)) {
                    nextScopeId = scopes.first.id;
                  }
                  offers = await c.listCourses(
                    schoolId: schoolId,
                    accountKey: accountKey,
                    systemId: studySystemId,
                    scopeId: nextScopeId,
                    query: CourseQuery(scopeId: nextScopeId),
                  );
                }
                final selected = await c.loadSelectedCourses(
                  schoolId: schoolId,
                  accountKey: accountKey,
                  systemId: studySystemId,
                );
                return (
                  scopes: scopes,
                  scopeId: nextScopeId,
                  offers: offers,
                  selected: selected,
                );
              },
              bypassRemoteCache: forceRefresh,
            );
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            selectionRoundClosed = false;
            selectionClosedMessage = '';
            courseScopes = result.scopes;
            selectedScopeId = result.scopeId;
            courseOffers = result.offers;
            if (result.scopes.isEmpty) {
              sectionsByCourse = const <String, List<CourseSection>>{};
            }
            selectedCourses = result.selected;
            hasLoadedCourseCatalog = true;
            _bindGrabSessionForCurrentContext(preserveExistingTasks: true);
          } on AcademicException catch (error) {
            if (!_isCurrentLoad(loadKey, gen, seq)) return;
            if (error.status == AcademicStatus.ROUND_CLOSED) {
              selectionRoundClosed = true;
              selectionClosedMessage = error.message.trim().isEmpty
                  ? '当前不属于选课阶段'
                  : error.message.trim();
              courseScopes = const <CourseScope>[];
              selectedScopeId = '';
              courseOffers = const <CourseOffer>[];
              sectionsByCourse = const <String, List<CourseSection>>{};
              selectedCourses = const <SelectedCourse>[];
              hasLoadedCourseCatalog = true;
              _bindGrabSessionForCurrentContext(preserveExistingTasks: true);
              if (!silent) {
                statusMessage = '自主选课暂未开放：$selectionClosedMessage';
              }
            } else {
              if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
                _recordNetworkUnreachable(error);
              }
              if (!silent) {
                lastError = _formatAcademicFailure('加载选课目录', error);
                statusMessage = lastError!;
              }
            }
          }
        }

        if (silent) {
          isLoadingCourseCatalog = true;
          notifyListeners();
          try {
            await loadCatalog();
          } finally {
            if (gen == _sessionGeneration) {
              isLoadingCourseCatalog = false;
              notifyListeners();
            }
          }
        } else {
          await _runBusy(
            onStart: () => isLoadingCourseCatalog = true,
            () async {
              try {
                await loadCatalog();
              } finally {
                isLoadingCourseCatalog = false;
              }
            },
          );
        }
      },
    );
  }

  Future<void> selectCourseScope(String scopeId) async {
    selectedScopeId = scopeId;
    sectionsByCourse = const <String, List<CourseSection>>{};
    _bindGrabSessionForCurrentContext(preserveExistingTasks: true);
    await searchCourses();
  }

  Future<void> searchCourses({
    String keyword = '',
    String teacher = '',
    bool onlyAvailable = false,
  }) async {
    final kw = keyword.trim().toLowerCase();
    final tc = teacher.trim().toLowerCase();
    if (isDemoMode) {
      courseOffers = _allDemoOffers.where((offer) {
        if (selectedScopeId.isNotEmpty &&
            offer.scopeId.isNotEmpty &&
            offer.scopeId != selectedScopeId) {
          return false;
        }
        if (kw.isNotEmpty &&
            !offer.name.toLowerCase().contains(kw) &&
            !offer.id.toLowerCase().contains(kw)) {
          return false;
        }
        if (tc.isNotEmpty && !offer.teacher.toLowerCase().contains(tc)) {
          return false;
        }
        if (onlyAvailable && offer.isFull) return false;
        return true;
      }).toList(growable: false);
      notifyListeners();
      return;
    }

    final client = _client;
    if (client == null || !canSelectCourses) return;
    if (selectionRoundClosed) {
      await loadCourseCatalog();
      return;
    }
    if (selectedScopeId.isEmpty) {
      await loadCourseCatalog();
      if (selectedScopeId.isEmpty) return;
    }

    await _runBusy(() async {
      try {
        final fetched = await _runWithAutoRelogin(
          client,
          (c) => c.listCourses(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            scopeId: selectedScopeId,
            query: CourseQuery(
              keyword: keyword.trim(),
              teacher: teacher.trim(),
              scopeId: selectedScopeId,
            ),
          ),
        );
        courseOffers = onlyAvailable
            ? fetched.where((o) => !o.isFull).toList(growable: false)
            : fetched;
      } on AcademicException catch (error) {
        if (error.status == AcademicStatus.ROUND_CLOSED) {
          selectionRoundClosed = true;
          selectionClosedMessage =
              error.message.trim().isEmpty ? '当前不属于选课阶段' : error.message.trim();
          courseOffers = const <CourseOffer>[];
        } else {
          lastError = _formatAcademicFailure('检索可选课程', error);
        }
        statusMessage = lastError ?? selectionClosedMessage;
      }
    });
  }

  /// 仅供 AI 工具使用的无副作用可选课程检索（绝不替换课程页的 `courseOffers` 与筛选条件）。
  Future<List<CourseOffer>> querySelectableCoursesForAi({
    String keyword = '',
    String teacher = '',
    bool onlyAvailable = false,
  }) async {
    final kw = keyword.trim().toLowerCase();
    final tc = teacher.trim().toLowerCase();
    if (isDemoMode) {
      return _allDemoOffers.where((offer) {
        if (selectedScopeId.isNotEmpty &&
            offer.scopeId.isNotEmpty &&
            offer.scopeId != selectedScopeId) {
          return false;
        }
        if (kw.isNotEmpty &&
            !offer.name.toLowerCase().contains(kw) &&
            !offer.id.toLowerCase().contains(kw)) {
          return false;
        }
        if (tc.isNotEmpty && !offer.teacher.toLowerCase().contains(tc)) {
          return false;
        }
        if (onlyAvailable) {
          final demoSections = _allDemoSections[offer.id];
          if (demoSections != null && demoSections.isNotEmpty) {
            if (demoSections.every((s) => s.isFull)) return false;
          } else if (offer.isFull) {
            return false;
          }
        }
        return true;
      }).toList(growable: false);
    }

    final client = _client;
    if (client == null || !canSelectCourses || selectionRoundClosed) {
      return const <CourseOffer>[];
    }
    if (selectedScopeId.isEmpty) {
      await loadCourseCatalog();
      if (selectedScopeId.isEmpty || selectionRoundClosed) {
        return const <CourseOffer>[];
      }
    }

    if (kw.isEmpty && tc.isEmpty && courseOffers.isNotEmpty) {
      return List<CourseOffer>.unmodifiable(courseOffers);
    }

    try {
      final fetched = await _runWithAutoRelogin(
        client,
        (c) => c.listCourses(
          schoolId: schoolId,
          accountKey: accountKey,
          systemId: studySystemId,
          scopeId: selectedScopeId,
          query: CourseQuery(
            keyword: keyword.trim(),
            teacher: teacher.trim(),
            scopeId: selectedScopeId,
          ),
        ),
      );
      return fetched;
    } on AcademicException {
      return const <CourseOffer>[];
    }
  }

  Future<List<CourseSection>> loadSectionsForCourse(
    String courseId, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = sectionsByCourse[courseId];
      if (cached != null) return cached;
    }
    if (isDemoMode) {
      final demo = _allDemoSections[courseId] ?? const <CourseSection>[];
      sectionsByCourse = <String, List<CourseSection>>{
        ...sectionsByCourse,
        courseId: demo,
      };
      notifyListeners();
      return demo;
    }
    final client = _client;
    if (isOfflineReadOnly || client == null) {
      sectionLoadErrorsByCourse = <String, String>{
        ...sectionLoadErrorsByCourse,
        courseId: '当前处于离线缓存模式，连接教务后可查看实时教学班余量',
      };
      notifyListeners();
      return const <CourseSection>[];
    }
    if (!canSelectCourses) return const <CourseSection>[];

    final gen = _sessionGeneration;
    loadingSectionCourseIds = <String>{...loadingSectionCourseIds, courseId};
    if (sectionLoadErrorsByCourse.containsKey(courseId)) {
      final nextErr = Map<String, String>.of(sectionLoadErrorsByCourse)
        ..remove(courseId);
      sectionLoadErrorsByCourse = nextErr;
    }
    notifyListeners();
    try {
      final list = await _runNetworkAction(
        client,
        (c) => c.listCourseSections(
          schoolId: schoolId,
          accountKey: accountKey,
          systemId: studySystemId,
          courseId: courseId,
          scopeId: selectedScopeId,
        ),
        bypassRemoteCache: forceRefresh,
      );
      if (gen != _sessionGeneration) return const <CourseSection>[];
      sectionsByCourse = <String, List<CourseSection>>{
        ...sectionsByCourse,
        courseId: list,
      };
      return list;
    } on AcademicException catch (error) {
      if (gen == _sessionGeneration) {
        final msg = _formatAcademicFailure('加载教学班', error);
        sectionLoadErrorsByCourse = <String, String>{
          ...sectionLoadErrorsByCourse,
          courseId: msg,
        };
        lastError = msg;
        statusMessage = lastError!;
      }
      return const <CourseSection>[];
    } finally {
      if (gen == _sessionGeneration) {
        loadingSectionCourseIds =
            loadingSectionCourseIds.difference(<String>{courseId});
        notifyListeners();
      }
    }
  }

  /// 用户在确认弹窗点击确定后执行选课（硬红线 2：`confirmed: true`）。
  Future<SelectionOutcome> selectCourseConfirmed(
    CourseOffer offer,
    CourseSection section,
  ) async {
    if (isDemoMode) {
      if (selectedCourses.any((s) => s.sectionId == section.id)) {
        const outcome = SelectionOutcome(
          AcademicStatus.ALREADY_SELECTED,
          '演示沙盒：你已选过该教学班',
        );
        statusMessage = outcome.message;
        notifyListeners();
        return outcome;
      }
      if (section.isFull) {
        final outcome = SelectionOutcome(
          AcademicStatus.NO_CAPACITY,
          isGrabFeatureEnabled
              ? '该教学班当前满员，建议加入抢课队列捡漏'
              : '该教学班当前满员，暂无法选入',
        );
        statusMessage = outcome.message;
        notifyListeners();
        return outcome;
      }
      selectedCourses = <SelectedCourse>[
        ...selectedCourses,
        SelectedCourse(
          id: 'sel-${section.id}',
          courseId: offer.id,
          sectionId: section.id,
          name: offer.name,
          teacher: section.teacher,
          time: section.time,
          location: section.location,
        ),
      ];
      final outcome = SelectionOutcome(
        AcademicStatus.SUCCESS,
        '演示沙盒：已选入「${offer.name}（${section.name}）」',
        offer.name,
        section.id,
      );
      statusMessage = outcome.message;
      notifyListeners();
      return outcome;
    }

    final client = _client;
    if (client == null) {
      return const SelectionOutcome(AcademicStatus.SESSION_EXPIRED, '请先登录');
    }
    return _runBusy(() async {
      try {
        final scope = offer.scopeId.isNotEmpty ? offer.scopeId : selectedScopeId;
        final outcome = await _runWithAutoRelogin(
          client,
          (c) => c.selectCourse(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            courseId: offer.id,
            sectionId: section.id,
            scopeId: scope,
            confirmed: true,
          ),
        );
        if (outcome.isSuccess) {
          await _handleEnrollmentMutationSuccess(client);
        } else {
          lastError = outcome.message.isEmpty
              ? '选课未成功（${outcome.status.name}）'
              : outcome.message;
        }
        statusMessage = outcome.message.isEmpty
            ? '选课结果：${outcome.status.name}'
            : outcome.message;
        return outcome;
      } on AcademicException catch (error) {
        lastError = '选课请求异常（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
        return SelectionOutcome(error.status, error.message);
      }
    });
  }

  /// 用户在退课二次确认弹窗点击确定后执行退课（硬红线 2：`confirmed: true`）。
  Future<SelectionOutcome> dropCourseConfirmed(SelectedCourse item) async {
    if (isDemoMode) {
      selectedCourses = selectedCourses
          .where((s) => s.id != item.id)
          .toList(growable: false);
      final outcome = SelectionOutcome(
        AcademicStatus.SUCCESS,
        '演示沙盒：已退选「${item.name}」',
        item.name,
        item.sectionId,
      );
      statusMessage = outcome.message;
      notifyListeners();
      return outcome;
    }

    final client = _client;
    if (client == null) {
      return const SelectionOutcome(AcademicStatus.SESSION_EXPIRED, '请先登录');
    }
    return _runBusy(() async {
      try {
        final outcome = await _runWithAutoRelogin(
          client,
          (c) => c.dropCourse(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            courseId: item.courseId.isEmpty ? item.id : item.courseId,
            sectionId: item.sectionId.isEmpty ? item.id : item.sectionId,
            scopeId: selectedScopeId,
            confirmed: true,
          ),
        );
        if (outcome.isSuccess) {
          await _handleEnrollmentMutationSuccess(client);
        } else {
          lastError = outcome.message.isEmpty
              ? '退课未成功（${outcome.status.name}）'
              : outcome.message;
        }
        statusMessage = outcome.message.isEmpty
            ? '退课结果：${outcome.status.name}'
            : outcome.message;
        return outcome;
      } on AcademicException catch (error) {
        lastError = '退课请求异常（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
        return SelectionOutcome(error.status, error.message);
      }
    });
  }

  Future<void> _handleEnrollmentMutationSuccess(AcademicClient client) async {
    final scope = _scopeStorageKey;
    final targetTerm = scheduleTermId.trim();
    await _cache.invalidate(
      scope,
      AcademicCacheKind.schedule,
      subKey: targetTerm,
    );
    await _cache.invalidate(
      scope,
      AcademicCacheKind.enrolledCourses,
      subKey: targetTerm,
    );
    await _cache.invalidate(scope, AcademicCacheKind.academicProgress);
    _cacheUpdatedAtMs.remove(
      _cacheTimestampKey(AcademicCacheKind.schedule, subKey: targetTerm),
    );
    _cacheUpdatedAtMs.remove(
      _cacheTimestampKey(AcademicCacheKind.enrolledCourses, subKey: targetTerm),
    );
    _cacheUpdatedAtMs.remove(
      _cacheTimestampKey(AcademicCacheKind.academicProgress),
    );
    hasLoadedSchedule = false;
    _loadedScheduleTermId = '';
    hasLoadedAcademicProgress = false;

    selectedCourses = await client.loadSelectedCourses(
      schoolId: schoolId,
      accountKey: accountKey,
      systemId: studySystemId,
    );
    if (studySystemId.toLowerCase() == 'zf') {
      try {
        final uname =
            identity.studentId.isEmpty ? accountKey : identity.studentId;
        final updatedEnrolled = await _runNetworkAction(
          client,
          (c) => c.fetchEnrolledCourses(
            schoolId: schoolId,
            accountKey: accountKey,
            systemId: studySystemId,
            username: uname,
            termId: targetTerm,
          ),
          bypassRemoteCache: true,
        );
        enrolledCourses = updatedEnrolled;
        hasLoadedEnrolledCourses = true;
        _loadedEnrolledTermId = targetTerm;
        final savedAt = await _cache.writeEnrolledCourses(
          scope,
          targetTerm,
          updatedEnrolled,
        );
        _setCacheTimestamp(
          AcademicCacheKind.enrolledCourses,
          savedAt,
          subKey: targetTerm,
        );
      } on AcademicException catch (error) {
        if (error.status == AcademicStatus.SESSION_EXPIRED) rethrow;
      }
    }
  }

  // ===================== 抢课队列、轮询驱动与常驻保活 =====================

  void _bindGrabSessionForCurrentContext({
    bool preserveExistingTasks = false,
  }) {
    if (!isGrabFeatureEnabled) {
      _grabSession = null;
      _latestGrabState = null;
      grabSnapshot = GrabStates.snapshot(GrabStates.empty());
      return;
    }
    final previousTasks = preserveExistingTasks && _grabSession != null
        ? _grabSession!.tasks()
        : _prefs.loadGrabQueue(_scopeStorageKey);

    if (isDemoMode) {
      _grabSession = GrabSession(
        engine: const GrabEngine(),
        executor: _DemoSandboxGrabExecutor((target) {
          if (!selectedCourses
              .any((s) => s.sectionId == target.teachingClassId)) {
            selectedCourses = <SelectedCourse>[
              ...selectedCourses,
              SelectedCourse(
                id: 'sel-${target.teachingClassId}',
                courseId: target.courseId,
                sectionId: target.teachingClassId,
                name: target.courseId,
                teacher: target.teacher,
                time: target.timeSlot,
              ),
            ];
          }
        }),
      );
    } else if (_client != null && canSelectCourses) {
      _grabSession = _client!.createGrabSession(
        schoolId: schoolId,
        accountKey: accountKey,
        systemId: studySystemId,
        scopeId: selectedScopeId,
      );
    } else {
      _grabSession = GrabSession(
        engine: const GrabEngine(),
        executor: _DemoSandboxGrabExecutor((_) {}),
      );
    }

    if (previousTasks.isNotEmpty) {
      _grabSession!.restore(previousTasks);
    }
    _latestGrabState = null;
    grabSnapshot = _grabSession!.snapshot();
  }

  Future<void> _persistGrabQueue() async {
    final session = _grabSession;
    if (session == null) return;
    grabSnapshot = session.snapshot();
    await _prefs.saveGrabQueue(_scopeStorageKey, session.tasks());
  }

  Future<void> enqueueGrab({
    required CourseOffer offer,
    required CourseSection section,
    required GrabMode mode,
    int? startAtEpochSeconds,
  }) async {
    if (!isGrabFeatureEnabled) return;
    if (_grabSession == null) _bindGrabSessionForCurrentContext();
    final session = _grabSession!;
    final scope = offer.scopeId.isNotEmpty
        ? offer.scopeId
        : (selectedScopeId.isEmpty ? 'default' : selectedScopeId);
    final task = GrabTask(
      id: 'task-${offer.id}-${section.id}',
      name:
          '${offer.name}（${section.name.isEmpty ? section.id : section.name}）',
      mode: mode,
      startAtEpochSeconds: startAtEpochSeconds,
      targets: <GrabTarget>[
        GrabTarget(
          roundId: scope,
          courseId: offer.id,
          teachingClassId: section.id,
          teacher: section.teacher.isEmpty ? offer.teacher : section.teacher,
          timeSlot: section.time.isEmpty ? offer.time : section.time,
        ),
      ],
    );
    session.addTask(task);
    await _persistGrabQueue();
    _appendGrabLog('已加入抢课队列：${task.name} [${mode.name}]');
    statusMessage = '已加入抢课队列：${task.name}';
    notifyListeners();
  }

  void _appendGrabLog(String message) {
    final dt = _nowProvider();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    grabLogs.insert(0, '[$hh:$mm:$ss] $message');
    if (grabLogs.length > 120) {
      grabLogs.removeRange(120, grabLogs.length);
    }
  }

  Future<void> startGrabLoop() async {
    if (!isGrabFeatureEnabled) return;
    if (isGrabLoopRunning) return;
    if (!isDemoMode && (isOfflineReadOnly || _client == null)) {
      lastError = '当前处于离线缓存模式，请先前往「设置」连接教务后再启动抢课轮询';
      statusMessage = lastError!;
      notifyListeners();
      return;
    }
    if (_grabSession == null) _bindGrabSessionForCurrentContext();
    if (_grabSession!.taskCount() == 0) {
      statusMessage = '抢课队列为空，请先从「课程」页添加候选教学班';
      notifyListeners();
      return;
    }

    isGrabLoopRunning = true;
    _appendGrabLog('启动抢课轮询循环（每 2 秒推进一拍）');
    await _residency.updateGrabRunning(
      running: true,
      statusSummary: '抢课运行中（${_grabSession!.taskCount()} 项任务）',
    );
    await _pushGlanceSnapshot();
    await _pushGrabLiveActivity();
    notifyListeners();

    await stepGrabOnce();
    if (!isGrabLoopRunning) return;
    _grabTimer?.cancel();
    _grabTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      stepGrabOnce();
    });
  }

  void stopGrabLoop() {
    _stopGrabLoopInternal(endLiveActivity: true, keepBriefly: true);
  }

  void _stopGrabLoopInternal({
    required bool endLiveActivity,
    bool keepBriefly = true,
    bool pushGlanceSnapshot = true,
  }) {
    _grabTimer?.cancel();
    _grabTimer = null;
    if (!isGrabLoopRunning) return;
    isGrabLoopRunning = false;
    _appendGrabLog('已暂停抢课循环');
    unawaited(
      _residency.updateGrabRunning(
        running: false,
        statusSummary: '已就绪',
      ),
    );
    if (pushGlanceSnapshot) {
      unawaited(_pushGlanceSnapshot());
    }
    if (endLiveActivity) {
      unawaited(
        _endGrabLiveActivity(
          keepBriefly: keepBriefly,
          overrideSummary: '已暂停抢课轮询',
        ),
      );
    }
    notifyListeners();
  }

  Future<void> stepGrabOnce({int? nowEpochSeconds}) async {
    if (!isGrabFeatureEnabled) return;
    final session = _grabSession;
    if (session == null) return;
    final effectiveNow = nowEpochSeconds ?? _nowEpoch();
    final tick = await session.advance(effectiveNow);
    _latestGrabState = tick.state;
    grabSnapshot = session.snapshot();
    for (final line in tick.log) {
      _appendGrabLog(line);
    }
    for (final note in tick.notifications) {
      await _notifications.notifyGrabOutcome(
        title: note.succeeded ? '抢课成功' : '抢课状态变更',
        body: note.message,
      );
    }
    final finishedAll = session.isStopped() ||
        (session.taskCount() > 0 &&
            session.settledCount() >= grabSnapshot.candidates.length);
    if (finishedAll) {
      if (isGrabLoopRunning) {
        _stopGrabLoopInternal(endLiveActivity: false);
      }
      if (session.isStopped() && session.stopReason().isNotEmpty) {
        statusMessage = '抢课已停止：${session.stopReason()}';
      }
      await _endGrabLiveActivity(
        keepBriefly: true,
        nowEpochSeconds: effectiveNow,
      );
    } else {
      await _pushGrabLiveActivity(nowEpochSeconds: effectiveNow);
    }
    notifyListeners();
  }

  Future<void> moveGrabTask(String taskId, int offset) async {
    if (!isGrabFeatureEnabled) return;
    if (_grabSession?.moveTask(taskId, offset) == true) {
      await _persistGrabQueue();
      notifyListeners();
    }
  }

  Future<void> setGrabTaskEnabled(String taskId, bool enabled) async {
    if (!isGrabFeatureEnabled) return;
    if (_grabSession?.setTaskEnabled(taskId, enabled) == true) {
      await _persistGrabQueue();
      notifyListeners();
    }
  }

  Future<void> setGrabTaskMode(
    String taskId,
    GrabMode mode, {
    int? startAtEpochSeconds,
  }) async {
    if (!isGrabFeatureEnabled) return;
    final session = _grabSession;
    if (session == null) return;
    session.setTaskMode(taskId, mode);
    session.setTaskStartAt(
      taskId,
      mode == GrabMode.SCHEDULED ? startAtEpochSeconds : null,
    );
    await _persistGrabQueue();
    notifyListeners();
  }

  Future<void> removeGrabTask(String taskId) async {
    if (!isGrabFeatureEnabled) return;
    if (_grabSession?.removeTask(taskId) == true) {
      await _persistGrabQueue();
      notifyListeners();
    }
  }

  Future<void> clearGrabQueue() async {
    if (!isGrabFeatureEnabled) return;
    _stopGrabLoopInternal(endLiveActivity: false);
    _grabSession?.clear();
    _latestGrabState = null;
    await _persistGrabQueue();
    grabLogs.clear();
    await _endGrabLiveActivity(
      keepBriefly: false,
      overrideSummary: '抢课队列已清空',
    );
    notifyListeners();
  }

  // ===================== 通知、中继健康检测、自检与生命周期 =====================

  Future<void> _rescheduleNotificationsIfNeeded() async {
    if (!remindersEnabled) {
      await _notifications.clearCourseReminders();
      return;
    }
    final nowEpoch = _nowEpoch();
    final reminders = CourseReminderPlanner.plan(
      entries: displayIcsEntries,
      semesterStart: semesterStart,
      periodTimes: periodTimes,
      fromEpochSeconds: nowEpoch,
      untilEpochSeconds: nowEpoch + 30 * 86400,
      leadMinutes: reminderLeadMinutes,
      limit: 60,
      totalWeeks: totalWeeks,
      dateOverrides: scheduleOverrides,
    );
    await _notifications.syncCourseReminders(reminders);
  }

  Future<void> updateReminderSettings({
    required bool enabled,
    required int leadMinutes,
  }) async {
    if (enabled) {
      await _notifications.requestPermission();
    }
    await _prefs.setRemindersEnabled(enabled);
    await _prefs.setReminderLeadMinutes(leadMinutes);
    await _rescheduleNotificationsIfNeeded();
    statusMessage = enabled
        ? '已开启课前 $leadMinutes 分钟提醒（上限 60 条滚动排期）'
        : '已关闭课前本地通知';
    notifyListeners();
  }

  Future<void> updateRelayBaseUrl(String url) async {
    await _prefs.setRelayBaseUrl(url);
    lastRelayHealth = null;
    statusMessage = '已更新 Web 无状态中继地址：${_prefs.relayBaseUrl}';
    notifyListeners();
  }

  Future<RelayHealthStatus> probeRelayHealth([String? urlOverride]) async {
    return _runWithFlag(
      (value) => isProbingRelay = value,
      () async {
        final overrideTrimmed = urlOverride?.trim() ?? '';
        final target =
            overrideTrimmed.isNotEmpty ? overrideTrimmed : _prefs.relayBaseUrl.trim();
        final status = await _relayProber(target);
        if (overrideTrimmed.isNotEmpty && status.ok) {
          await _prefs.setRelayBaseUrl(overrideTrimmed);
        }
        lastRelayHealth = status;
        statusMessage = status.message;
        return status;
      },
    );
  }

  Future<void> updateWorkerBaseUrl(String url) async {
    await _prefs.setWorkerBaseUrl(url);
    lastWorkerHealth = null;
    statusMessage = _prefs.workerBaseUrl.isEmpty
        ? '已清空有状态 Worker 网关地址'
        : '已更新有状态 Worker 网关地址：${_prefs.workerBaseUrl}';
    notifyListeners();
  }

  Future<RelayHealthStatus> probeWorkerGatewayHealth([
    String? urlOverride,
  ]) async {
    return _runWithFlag(
      (value) => isProbingWorker = value,
      () async {
        final overrideTrimmed = urlOverride?.trim() ?? '';
        final target = overrideTrimmed.isNotEmpty
            ? overrideTrimmed
            : _prefs.workerBaseUrl.trim();
        final status = await WorkerSessionHttpEngine.probeUrl(
          target,
          client: _workerHttpClient,
        );
        if (overrideTrimmed.isNotEmpty && status.ok) {
          await _prefs.setWorkerBaseUrl(overrideTrimmed);
        }
        lastWorkerHealth = status;
        statusMessage = status.message;
        return status;
      },
    );
  }

  Future<void> updateCloseToTray(bool enabled) async {
    if (await _residency.setCloseToTray(enabled)) {
      await _prefs.setCloseToTray(enabled);
      lastError = null;
    } else {
      lastError =
          enabled ? '开启“关闭到托盘”失败，已保持原设置' : '关闭“关闭到托盘”失败，已保持原设置';
      statusMessage = lastError!;
    }
    notifyListeners();
  }

  Future<void> updateLaunchAtStartup(bool enabled) async {
    if (await _residency.setLaunchAtStartup(enabled)) {
      await _prefs.setLaunchAtStartupEnabled(enabled);
      lastError = null;
    } else {
      lastError = enabled ? '注册开机自启失败，已保持原设置' : '取消开机自启失败，已保持原设置';
      statusMessage = lastError!;
    }
    notifyListeners();
  }

  Future<void> updateThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await _prefs.setThemeMode(mode);
    notifyListeners();
    await _pushGlancePreferences();
    if (_glanceBridge.isSupported && !_glanceBridge.ownsMacOsMenuBar) {
      await _pushGlanceSnapshot();
    }
  }

  Future<void> updateMotionPreference(MotionPreference preference) async {
    if (motionPreference == preference) return;
    motionPreference = preference;
    await _prefs.setMotionPreferenceKey(preference.name);
    notifyListeners();
  }

  Future<void> updateAppleGlassPreference(
    AppleGlassPreference preference,
  ) async {
    if (appleGlassPreference == preference) return;
    appleGlassPreference = preference;
    await _prefs.setAppleGlassPreferenceKey(preference.name);
    notifyListeners();
    await _pushGlancePreferences();
  }

  Future<void> updateShowMenuBarLiveTitle(bool enabled) async {
    await _prefs.setShowMenuBarLiveTitle(enabled);
    notifyListeners();
    await _pushGlancePreferences();
  }

  // ===================== 14 天物化课表速览（macOS 菜单栏、Windows 托盘与 iOS/Android 小组件） =====================

  bool get _effectiveIsDark {
    if (themeMode == ThemeMode.dark) return true;
    if (themeMode == ThemeMode.light) return false;
    try {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark;
    } catch (_) {
      return false;
    }
  }

  GlanceGrabStatus _buildGlanceGrabStatus() {
    if (!isGrabFeatureEnabled) {
      return GlanceGrabStatus.idle;
    }
    final localRunning = isGrabLoopRunning;
    final localCount = localRunning
        ? (_grabSession?.taskCount() ?? grabSnapshot.taskCount)
        : 0;
    final cloudGrab = cloudGrabSnapshot;
    final cloudRunning =
        !isDemoMode && cloudGrab != null && cloudGrab.running && !cloudGrab.stopped;
    final cloudCount = cloudRunning
        ? cloudGrab.tasks.where((t) => t.enabled && !t.done).length
        : 0;
    final running = localRunning || cloudRunning;
    if (!running) {
      return GlanceGrabStatus.idle;
    }
    final activeCount = localCount + cloudCount;
    final summary = <String>[
      if (localRunning) '本地轮询中（$localCount 项）',
      if (cloudRunning) '云端托管中（${cloudCount > 0 ? cloudCount : cloudGrab.taskCount} 项）',
    ].join(' · ');
    return GlanceGrabStatus(
      running: true,
      activeCount: activeCount,
      summary: summary,
    );
  }

  /// 基于当前内存课表、自定义课程、考试与抢课运行态构建脱敏 14 天 [GlanceSnapshot]。
  GlanceSnapshot buildCurrentGlanceSnapshot() {
    final nowSec = _nowEpoch();
    final grabStatus = _buildGlanceGrabStatus();
    final hasAnyScheduleData = isDemoMode ||
        hasLoadedSchedule ||
        schedule.entries.isNotEmpty ||
        customCourses.isNotEmpty ||
        exams.isNotEmpty;
    if (!hasAnyScheduleData) {
      return GlanceSnapshot.empty(
        generatedAtEpochSec: nowSec,
        schoolLabel: schoolName,
        termId: scheduleTermId,
        semesterStart: semesterStart.toString(),
        totalWeeks: totalWeeks,
        grabStatus: grabStatus,
      );
    }

    final officialEntries =
        schedule.entries.map((s) => s.toIcsEntry()).toList(growable: false);
    final customEntries = customCourses
        .map(
          (c) => IcsEntry(
            name: c.name,
            teacher: c.teacher,
            location: c.location,
            day: c.day.clamp(1, 7),
            startPeriod: c.startPeriod,
            endPeriod:
                c.endPeriod < c.startPeriod ? c.startPeriod : c.endPeriod,
            weeks: c.toIcsEntry().weeks,
            weeksText: c.weeksText,
          ),
        )
        .toList(growable: false);

    return GlanceSnapshotBuilder.build(
      nowEpochSec: nowSec,
      semesterStart: semesterStart,
      totalWeeks: totalWeeks,
      periodTimes: periodTimes,
      entries: officialEntries,
      customEntries: customEntries,
      exams: exams,
      mode: isDemoMode ? GlanceSnapshot.modeDemo : GlanceSnapshot.modeLive,
      schoolLabel: schoolName,
      termId: scheduleTermId,
      grabStatus: grabStatus,
      dateOverrides: scheduleOverrides,
    );
  }

  Future<void> _pushGlanceSnapshot() {
    if (_disposed) return Future<void>.value();
    return _enqueueGlanceSync(() async {
      if (_disposed) return;
      await _drainLiveActivityCleanup();
      if (_disposed) return;
      final snapshot = buildCurrentGlanceSnapshot();
      _latestGlanceSnapshot = snapshot;
      _lastGlancePushEpochSec = snapshot.generatedAtEpochSec;
      await _syncGlanceOutputs(snapshot);
    });
  }

  Future<void> _syncGlanceOutputs(GlanceSnapshot snapshot) async {
    if (_disposed) return;
    await _glanceBridge.updateSnapshot(
      snapshot,
      showLiveTitle: showMenuBarLiveTitle,
      isDark: _effectiveIsDark,
      liquidGlassEnabled: isAppleLiquidGlassEnabled,
    );
    await _residency.updateGlanceSnapshot(snapshot);
    final shouldSyncCourseActivity = supportsLiveActivities &&
        !_suppressAutoCourseLiveActivityOnce &&
        (_liveActivityStatus.courseActivityActive ||
            autoStartCourseLiveActivity) &&
        (!_liveActivityStatusLoaded || _liveActivityStatus.activitiesEnabled);
    if (shouldSyncCourseActivity) {
      await _syncCourseLiveActivityWithSnapshot(snapshot, silent: true);
    }
  }

  // ===================== iOS 灵动岛实时活动（Course + Grab） =====================

  /// 刷新 iOS 灵动岛系统支持状态、权限与运行态。
  Future<LiveActivityStatus> refreshLiveActivityStatus() async {
    if (!_liveActivityBridge.isSupported) {
      _liveActivityStatus = LiveActivityStatus.unsupported;
      _liveActivityStatusLoaded = true;
      return _liveActivityStatus;
    }
    try {
      _liveActivityStatus = await _liveActivityBridge.getStatus();
    } catch (_) {
      _liveActivityStatus = LiveActivityStatus.unsupported;
    }
    _liveActivityStatusLoaded = true;
    if (!_disposed) {
      notifyListeners();
    }
    return _liveActivityStatus;
  }

  /// 手动启动或刷新「今日课表灵动岛」。
  Future<CourseLiveActivityResult> startOrUpdateCourseLiveActivity() async {
    if (!supportsLiveActivities) {
      return CourseLiveActivityResult.unsupported;
    }
    final snapshot = buildCurrentGlanceSnapshot();
    _latestGlanceSnapshot = snapshot;
    return _syncCourseLiveActivityWithSnapshot(snapshot, silent: false);
  }

  Future<CourseLiveActivityResult> _syncCourseLiveActivityWithSnapshot(
    GlanceSnapshot snapshot, {
    required bool silent,
  }) async {
    await _drainLiveActivityCleanup();
    if (_disposed || !supportsLiveActivities) {
      return CourseLiveActivityResult.unsupported;
    }
    CourseLiveActivityResult result;
    try {
      result = await _liveActivityBridge.startOrUpdateCourseActivity(snapshot);
    } catch (_) {
      result = const CourseLiveActivityResult(
        active: false,
        phase: 'error',
        reason: 'bridge_error',
      );
    }
    if (_disposed) return result;

    final normalizedReason = result.reason.trim().toLowerCase();
    final normalizedPhase = result.phase.trim().toLowerCase();
    final isUnsupportedReason = normalizedReason == 'unsupported' ||
        normalizedReason == 'unsupported_os' ||
        normalizedPhase == 'unsupported';
    final isDisabledReason = normalizedReason == 'activities_disabled' ||
        normalizedReason == 'disabled' ||
        normalizedReason == 'not_authorized';
    _liveActivityStatus = _liveActivityStatus.copyWith(
      supported: isUnsupportedReason ? false : true,
      activitiesEnabled: result.active
          ? true
          : ((isDisabledReason || isUnsupportedReason)
              ? false
              : _liveActivityStatus.activitiesEnabled),
      courseActivityActive: result.active,
    );
    _liveActivityStatusLoaded = true;

    if (!silent) {
      if (result.active) {
        final label =
            result.courseName.trim().isNotEmpty ? result.courseName.trim() : '今日日程';
        statusMessage = '已开启今日课表灵动岛：$label';
      } else if (isUnsupportedReason) {
        statusMessage = '当前系统版本不支持灵动岛实时活动（需 iOS 16.2 及以上）';
      } else if (isDisabledReason) {
        statusMessage = '系统未开启“实时活动”权限，请前往 iOS 设置开启后重试';
      } else if (normalizedReason == 'no_classes_today' ||
          normalizedPhase == 'finished' ||
          normalizedPhase == 'empty') {
        statusMessage = '今日已无剩余课程，无需开启课表灵动岛';
      } else {
        statusMessage = '暂无法开启课表灵动岛';
      }
      notifyListeners();
    } else {
      notifyListeners();
    }
    return result;
  }

  /// 结束当前活跃的「今日课表灵动岛」。
  Future<bool> endCourseLiveActivity() async {
    if (!_liveActivityBridge.isSupported) return false;
    var ok = false;
    try {
      ok = await _liveActivityBridge.endCourseActivity();
    } catch (_) {
      ok = false;
    }
    if (_disposed) return ok;
    _liveActivityStatus = _liveActivityStatus.copyWith(
      courseActivityActive: false,
    );
    statusMessage = '已结束课表灵动岛';
    notifyListeners();
    return ok;
  }

  /// 一键切换「今日课表灵动岛」开关状态。
  Future<CourseLiveActivityResult> toggleCourseLiveActivity() async {
    if (_liveActivityStatus.courseActivityActive) {
      await endCourseLiveActivity();
      return const CourseLiveActivityResult(
        active: false,
        phase: 'ended',
        reason: 'user_ended',
      );
    }
    return startOrUpdateCourseLiveActivity();
  }

  /// 设置「打开 App 时自动上岛显示今日课程」偏好。
  Future<void> setAutoStartCourseLiveActivity(bool enabled) async {
    await _prefs.setAutoStartCourseLiveActivity(enabled);
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 设置「抢课期间在灵动岛显示轮询进度」偏好。
  Future<void> setGrabLiveActivityEnabled(bool enabled) async {
    if (!isGrabFeatureEnabled) return;
    await _prefs.setGrabLiveActivityEnabled(enabled);
    if (!enabled && _liveActivityStatus.grabActivityActive) {
      await _endGrabLiveActivity(
        keepBriefly: false,
        overrideSummary: '已关闭抢课灵动岛显示',
      );
    } else if (enabled && isGrabLoopRunning && supportsLiveActivities) {
      await _pushGrabLiveActivity();
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  static (String courseName, String sectionName) _splitGrabTaskLabel(
    String rawTaskName,
    GrabTarget? target,
  ) {
    final trimmed = rawTaskName.trim();
    if (trimmed.endsWith('）')) {
      final openIdx = trimmed.lastIndexOf('（');
      if (openIdx > 0) {
        final course = trimmed.substring(0, openIdx).trim();
        final section = trimmed.substring(openIdx + 1, trimmed.length - 1).trim();
        if (course.isNotEmpty) {
          return (
            course,
            section.isNotEmpty
                ? section
                : (target?.teachingClassId ?? ''),
          );
        }
      }
    }
    final fallbackCourse =
        trimmed.isNotEmpty ? trimmed : (target?.courseId ?? '抢课队列');
    final fallbackSection = (target?.teachingClassId.trim().isNotEmpty ?? false)
        ? target!.teachingClassId.trim()
        : (target?.teacher.trim() ?? '');
    return (fallbackCourse, fallbackSection);
  }

  static String _grabModeLabel(GrabMode mode) => switch (mode) {
        GrabMode.SCAVENGE => '满员捡漏',
        GrabMode.SCHEDULED => '定时开抢',
        GrabMode.IMMEDIATE => '立即执行',
      };

  static String _grabOutcomeLabel(
    String outcomeCode, {
    bool isScheduledWaiting = false,
  }) =>
      switch (outcomeCode) {
        'SUCCEEDED' => '已抢入',
        'ALREADY_SELECTED' => '已在已选',
        'NEEDS_CONFIRMATION' => '待核实',
        'SUBMITTED' => '提交中',
        'NO_CAPACITY' => '暂无余量',
        'CONFLICT' => '时间冲突',
        'ROUND_CLOSED' => '轮次已关闭',
        'EXHAUSTED' => '已达上限',
        'FAILED' => '已停机',
        _ => isScheduledWaiting ? '等待开抢' : '排队待命',
      };

  static String _stripLogTimestampPrefix(String raw) {
    final match = RegExp(r'^\[\d{2}:\d{2}:\d{2}\]\s*').firstMatch(raw);
    return match == null ? raw.trim() : raw.substring(match.end).trim();
  }

  GrabLiveActivityPayload _buildGrabLiveActivityPayload({
    required int nowEpochSeconds,
    bool? runningOverride,
    String? overrideSummary,
  }) {
    final tasks = _grabSession?.tasks() ?? const <GrabTask>[];
    final state = _latestGrabState;
    final snap = grabSnapshot;
    const settledSet = <GrabOutcome>{
      GrabOutcome.SUCCEEDED,
      GrabOutcome.ALREADY_SELECTED,
      GrabOutcome.EXHAUSTED,
      GrabOutcome.FAILED,
      GrabOutcome.ROUND_CLOSED,
      GrabOutcome.CONFLICT,
    };

    GrabTask? primaryTask;
    GrabTarget? primaryTarget;
    GrabOutcome primaryOutcome = GrabOutcome.PENDING;

    // 优先展示处于待核实/提交中/进行中的启用任务，否则回退首个任务
    for (final task in tasks) {
      if (!task.enabled || task.targets.isEmpty) continue;
      final idx = (state?.candidateIndex[task.id] ?? 0)
          .clamp(0, task.targets.length - 1);
      final target = task.targets[idx];
      final outcome = state?.outcomes[target.key] ?? GrabOutcome.PENDING;
      if (outcome == GrabOutcome.NEEDS_CONFIRMATION ||
          outcome == GrabOutcome.SUBMITTED) {
        primaryTask = task;
        primaryTarget = target;
        primaryOutcome = outcome;
        break;
      }
      if (primaryTask == null && !settledSet.contains(outcome)) {
        primaryTask = task;
        primaryTarget = target;
        primaryOutcome = outcome;
      }
    }
    if (primaryTask == null && tasks.isNotEmpty) {
      primaryTask = tasks.firstWhere(
        (t) => t.enabled,
        orElse: () => tasks.first,
      );
      if (primaryTask.targets.isNotEmpty) {
        final idx = (state?.candidateIndex[primaryTask.id] ?? 0)
            .clamp(0, primaryTask.targets.length - 1);
        primaryTarget = primaryTask.targets[idx];
        primaryOutcome =
            state?.outcomes[primaryTarget.key] ?? GrabOutcome.PENDING;
      }
    }

    final (courseName, sectionName) = primaryTask != null
        ? _splitGrabTaskLabel(primaryTask.name, primaryTarget)
        : ('抢课队列', '');
    final mode = primaryTask?.mode ?? GrabMode.IMMEDIATE;
    final modeLabel = _grabModeLabel(mode);
    final attemptCount = state == null
        ? 0
        : state.attempts.values.fold<int>(0, (sum, count) => sum + count);
    final activeCount = snap.tasks
        .where((t) => t.enabled && t.settledCount < t.candidateCount)
        .length;

    var outcomeCode = primaryOutcome.name;
    if (snap.stopped && outcomeCode == GrabOutcome.PENDING.name) {
      outcomeCode = GrabOutcome.FAILED.name;
    }
    final scheduledStart = primaryTask?.startAtEpochSeconds;
    final isScheduledWaiting = mode == GrabMode.SCHEDULED &&
        scheduledStart != null &&
        scheduledStart > nowEpochSeconds &&
        outcomeCode == GrabOutcome.PENDING.name;
    final outcomeLabel = _grabOutcomeLabel(
      outcomeCode,
      isScheduledWaiting: isScheduledWaiting,
    );

    double? nextAttemptEpochSec;
    final nextAtFromState =
        primaryTarget == null ? null : state?.nextAttemptAt[primaryTarget.key];
    if (nextAtFromState != null && nextAtFromState > nowEpochSeconds) {
      nextAttemptEpochSec = nextAtFromState.toDouble();
    } else if (isScheduledWaiting) {
      nextAttemptEpochSec = scheduledStart.toDouble();
    }

    final effectiveRunning = runningOverride ?? isGrabLoopRunning;
    final String summary;
    if (overrideSummary != null && overrideSummary.trim().isNotEmpty) {
      summary = overrideSummary.trim();
    } else if (snap.stopped && snap.stopReason.isNotEmpty) {
      summary = '已熔断停机：${snap.stopReason}';
    } else if (outcomeCode == GrabOutcome.SUCCEEDED.name) {
      summary = '已成功抢入 $courseName';
    } else if (outcomeCode == GrabOutcome.ALREADY_SELECTED.name) {
      summary = '$courseName 已在已选名单';
    } else if (outcomeCode == GrabOutcome.NEEDS_CONFIRMATION.name) {
      summary = '超时待核实，仅只读查询已选名单';
    } else if (outcomeCode == GrabOutcome.NO_CAPACITY.name) {
      summary = '第 $attemptCount 次尝试 · 暂无余量，等待下一拍';
    } else if (isScheduledWaiting) {
      summary = '等待定时开抢（队列 $activeCount 项）';
    } else if (grabLogs.isNotEmpty) {
      summary = _stripLogTimestampPrefix(grabLogs.first);
    } else {
      summary = effectiveRunning ? '正在轮询 $activeCount 项志愿' : '抢课队列待命';
    }

    return GrabLiveActivityPayload(
      schoolLabel: schoolName.trim().isNotEmpty ? schoolName.trim() : 'CourseLens',
      isDemo: isDemoMode,
      running: effectiveRunning,
      modeLabel: modeLabel,
      targetCourseName: courseName,
      targetSectionName: sectionName,
      attemptCount: attemptCount,
      activeCount: activeCount,
      outcomeCode: outcomeCode,
      outcomeLabel: outcomeLabel,
      nextAttemptEpochSec: nextAttemptEpochSec,
      summary: summary,
    );
  }

  Future<void> _pushGrabLiveActivity({int? nowEpochSeconds}) async {
    if (!isGrabFeatureEnabled) return;
    await _drainLiveActivityCleanup();
    if (_disposed || !supportsLiveActivities || !grabLiveActivityEnabled) {
      return;
    }
    if (_liveActivityStatusLoaded && !_liveActivityStatus.activitiesEnabled) {
      return;
    }
    final payload = _buildGrabLiveActivityPayload(
      nowEpochSeconds: nowEpochSeconds ?? _nowEpoch(),
    );
    var active = false;
    try {
      active = await _liveActivityBridge.startOrUpdateGrabActivity(payload);
    } catch (_) {
      active = false;
    }
    if (_disposed) return;
    if (_liveActivityStatus.grabActivityActive != active) {
      _liveActivityStatus = _liveActivityStatus.copyWith(
        grabActivityActive: active,
      );
      notifyListeners();
    }
  }

  Future<void> _endGrabLiveActivity({
    required bool keepBriefly,
    int? nowEpochSeconds,
    String? overrideSummary,
  }) async {
    if (_disposed || !_liveActivityBridge.isSupported) return;
    if (!_liveActivityStatus.grabActivityActive && !grabLiveActivityEnabled) {
      return;
    }
    final payload = _buildGrabLiveActivityPayload(
      nowEpochSeconds: nowEpochSeconds ?? _nowEpoch(),
      runningOverride: false,
      overrideSummary: overrideSummary,
    );
    try {
      await _liveActivityBridge.endGrabActivity(
        finalSummary: payload.summary,
        outcomeCode: payload.outcomeCode,
        outcomeLabel: payload.outcomeLabel,
        keepBriefly: keepBriefly,
      );
    } catch (_) {
      // 安全降级，不阻断抢课收尾流程
    }
    if (_disposed) return;
    if (_liveActivityStatus.grabActivityActive) {
      _liveActivityStatus = _liveActivityStatus.copyWith(
        grabActivityActive: false,
      );
      notifyListeners();
    }
  }

  Future<void> _enqueueLiveActivityCleanup(Future<void> Function() task) {
    final previous = _pendingLiveActivityCleanup;
    late final Future<void> current;
    current = () async {
      if (previous != null) {
        await previous;
      }
      await task();
    }()
        .whenComplete(() {
      if (identical(_pendingLiveActivityCleanup, current)) {
        _pendingLiveActivityCleanup = null;
      }
    });
    _pendingLiveActivityCleanup = current;
    return current;
  }

  Future<void> _drainLiveActivityCleanup() async {
    while (true) {
      final pending = _pendingLiveActivityCleanup;
      if (pending == null) return;
      await pending;
    }
  }

  Future<void> _endOrphanedGrabLiveActivity() {
    final hadGrab = _liveActivityStatus.grabActivityActive;
    if (hadGrab) {
      _liveActivityStatus = _liveActivityStatus.copyWith(
        grabActivityActive: false,
      );
    }
    if (!_liveActivityBridge.isSupported) {
      if (hadGrab && !_disposed) {
        notifyListeners();
      }
      return Future<void>.value();
    }
    return _enqueueLiveActivityCleanup(() async {
      try {
        await _liveActivityBridge.endGrabActivity(keepBriefly: false);
      } catch (_) {}
      if (hadGrab && !_disposed) {
        notifyListeners();
      }
    });
  }

  Future<void> _endAllLiveActivities() {
    final hadActive = _liveActivityStatus.courseActivityActive ||
        _liveActivityStatus.grabActivityActive;
    if (hadActive) {
      _liveActivityStatus = _liveActivityStatus.copyWith(
        courseActivityActive: false,
        grabActivityActive: false,
      );
    }
    if (!_liveActivityBridge.isSupported) {
      if (hadActive && !_disposed) {
        notifyListeners();
      }
      return Future<void>.value();
    }
    return _enqueueLiveActivityCleanup(() async {
      try {
        await _liveActivityBridge.endAllActivities();
      } catch (_) {}
      if (hadActive && !_disposed) {
        notifyListeners();
      }
    });
  }

  Future<void> _pushGlancePreferences() async {
    if (_disposed) return;
    await _glanceBridge.setPreferences(
      showLiveTitle: showMenuBarLiveTitle,
      isDark: _effectiveIsDark,
      liquidGlassEnabled: isAppleLiquidGlassEnabled,
    );
  }

  Future<void> _enqueueGlanceSync(Future<void> Function() task) {
    final previous = _pendingGlanceSync;
    late final Future<void> current;
    current = () async {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {}
      }
      await task();
    }()
        .whenComplete(() {
      if (identical(_pendingGlanceSync, current)) {
        _pendingGlanceSync = null;
      }
    });
    _pendingGlanceSync = current;
    return current;
  }

  Future<void> _clearGlanceSnapshot() {
    if (_disposed) return Future<void>.value();
    _latestGlanceSnapshot = null;
    _lastGlancePushEpochSec = null;
    return _enqueueGlanceSync(() async {
      if (_disposed) return;
      await _glanceBridge.clearSnapshot();
      await _residency.clearGlanceSnapshot();
    });
  }

  /// App 从后台切回前台时刷新桌面/锁屏小组件快照与状态（30 秒节流避免短时间重复刷盘）。
  Future<void> onAppResumed() async {
    if (_disposed || !_glanceBridge.isSupported) return;
    final nowSec = _nowEpoch();
    final lastPush = _lastGlancePushEpochSec;
    if (lastPush != null && (nowSec - lastPush).abs() < 30) {
      return;
    }
    if (!hasLoadedSchedule && customCourses.isEmpty && exams.isEmpty) {
      return;
    }
    await _pushGlanceSnapshot();
    if (supportsMobileWidgets && !_disposed) {
      await refreshGlanceDiagnostics();
    }
  }

  /// 刷新移动端桌面/锁屏小组件的共享存储通道诊断信息（App Group / 共享 Keychain 等）。
  Future<GlanceDiagnostics?> refreshGlanceDiagnostics() async {
    if (_disposed || !supportsMobileWidgets) {
      _glanceDiagnostics = null;
      return null;
    }
    final diag = await _glanceBridge.getDiagnostics();
    if (_disposed) return null;
    _glanceDiagnostics = diag;
    notifyListeners();
    return diag;
  }

  /// 手动立即将当前课表与考试快照推送至桌面/锁屏小组件，并刷新底层共享通道诊断信息。
  Future<GlanceDiagnostics?> syncGlanceWidgetsNow() async {
    if (_disposed || !_glanceBridge.isSupported) return null;
    _isSyncingGlanceWidgets = true;
    notifyListeners();
    try {
      await _pushGlanceSnapshot();
      final diag = await refreshGlanceDiagnostics();
      if (!_disposed) {
        if (diag != null && !diag.hasCrossProcessChannel) {
          statusMessage =
              '已写入本机课表，但当前签名缺少共享 App Group 与共享 Keychain 权限，桌面小组件可能无法读取';
        } else {
          statusMessage = '已将当前课表与考试快照同步至桌面小组件';
        }
      }
      return diag;
    } finally {
      _isSyncingGlanceWidgets = false;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  void _switchTabByName(String tab) {
    switch (tab.trim().toLowerCase()) {
      case 'courses':
        selectTab(CourseLensTabs.courses);
      case 'ai':
        selectTab(CourseLensTabs.ai);
      case 'exams':
        openExamsTab();
      case 'grab':
        selectTab(
          isGrabFeatureEnabled ? CourseLensTabs.grab : CourseLensTabs.schedule,
        );
      case 'settings':
        openSettings();
      case 'schedule':
      default:
        selectTab(CourseLensTabs.schedule);
    }
  }

  Future<void> _handleGlanceOpenTab(String tab) async {
    if (_disposed) return;
    if (_residency.supportsDesktopTray || _glanceBridge.ownsMacOsMenuBar) {
      await _residency.showWindow();
      if (_disposed) return;
    }
    _switchTabByName(tab);
  }

  Future<void> _handleExternalRefreshRequested() async {
    if (_disposed) return;
    if (isDemoMode) {
      await startDemoMode();
      return;
    }
    if (isOfflineReadOnly || _client == null) {
      await _pushGlanceSnapshot();
      return;
    }
    await loadSchedule(forceRefresh: true);
    if (!_disposed && !sessionExpired) {
      await loadExams(forceRefresh: true);
    }
    if (!_disposed) {
      await _pushGlanceSnapshot();
    }
  }

  Future<void> runSelfTest() async {
    if (isRunningSelfTest) return;
    isRunningSelfTest = true;
    selfTestSteps = const <SelfTestStepResult>[];
    notifyListeners();
    try {
      selfTestSteps = await SelfTestRunner.runAll(
        bundle: _bundle,
        grabCourseEnabled: isGrabFeatureEnabled,
      );
      final passed = selfTestSteps.where((s) => s.passed).length;
      statusMessage = '离线全链路自检完成：$passed / ${selfTestSteps.length} 步通过';
    } finally {
      isRunningSelfTest = false;
      notifyListeners();
    }
  }

  // ===================== 有状态 Worker 云端任务中心、无人值守抢课与推送 =====================

  Future<({String workerUrl, String apiKey})?> _resolveTargetWorkerCredentials({
    String? workerUrlOverride,
    String? apiKeyOverride,
  }) async {
    final rawUrl = (workerUrlOverride != null &&
            workerUrlOverride.trim().isNotEmpty)
        ? workerUrlOverride.trim()
        : (isWorkerSessionActive ? activeWorkerUrl.trim() : '');
    if (rawUrl.isEmpty) return null;

    final String normalizedUrl;
    try {
      normalizedUrl = WorkerSessionHttpEngine.normalizeWorkerBaseUrl(rawUrl);
    } catch (_) {
      return null;
    }
    if (normalizedUrl.isEmpty) return null;

    final overrideKey = apiKeyOverride?.trim() ?? '';
    if (overrideKey.isNotEmpty) {
      return (workerUrl: normalizedUrl, apiKey: overrideKey);
    }

    if (normalizedUrl == activeWorkerUrl.trim() &&
        _activeWorkerApiKey.trim().isNotEmpty) {
      return (workerUrl: normalizedUrl, apiKey: _activeWorkerApiKey.trim());
    }

    final fromSaved = await loadSavedWorkerApiKey(normalizedUrl);
    if (fromSaved != null && fromSaved.trim().isNotEmpty) {
      if (normalizedUrl == activeWorkerUrl.trim()) {
        _activeWorkerApiKey = fromSaved.trim();
      }
      return (workerUrl: normalizedUrl, apiKey: fromSaved.trim());
    }

    if (!isDemoMode && _client != null) {
      try {
        final legacyKey = await _client!.loadWorkerApiKey(schoolId, accountKey);
        if (legacyKey != null && legacyKey.trim().isNotEmpty) {
          if (normalizedUrl == activeWorkerUrl.trim()) {
            _activeWorkerApiKey = legacyKey.trim();
          }
          return (workerUrl: normalizedUrl, apiKey: legacyKey.trim());
        }
      } catch (_) {}
    }
    return null;
  }

  /// 按需加载有状态 Worker 的云端任务、抢课、推送与代理缓存统计（同会话仅自动加载一次）。
  Future<void> ensureWorkerCloudStateLoaded({bool forceRefresh = false}) {
    if (!isWorkerSessionActive) return Future<void>.value();
    if (!forceRefresh && _hasLoadedWorkerCloudState) {
      return Future<void>.value();
    }
    return _dedupeLoad(
      'workerCloud',
      joinExisting: !forceRefresh,
      () => refreshWorkerCloudState(silent: !forceRefresh),
    );
  }

  /// 并行拉取当前已连接 Worker 的任务列表、云端抢课队列、Webhook、成绩/考试巡检状态与代理缓存统计。
  Future<void> refreshWorkerCloudState({bool silent = false}) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return;
    }

    final gen = _sessionGeneration;
    await _runWithFlag(
      (value) => isLoadingCloudTasks = value,
      clearError: !silent,
      () async {
        try {
          final results = await Future.wait<Object?>(<Future<Object?>>[
            WorkerSessionHttpEngine.fetchCloudTasks(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            ),
            if (isGrabFeatureEnabled)
              WorkerSessionHttpEngine.fetchCloudGrab(
                workerBaseUrl: creds.workerUrl,
                apiKey: creds.apiKey,
                client: _workerHttpClient,
              ).then<Object?>(
                (v) => v,
                onError: (Object err) {
                  if (err is AcademicException &&
                      err.status == AcademicStatus.UNSUPPORTED) {
                    return null;
                  }
                  throw err;
                },
              )
            else
              Future<Object?>.value(null),
            WorkerSessionHttpEngine.fetchWebhookConfig(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            ),
            WorkerSessionHttpEngine.fetchMonitorStatus(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            ),
            WorkerSessionHttpEngine.fetchCacheStats(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            ).then<Object?>((v) => v, onError: (_) => null),
            WorkerSessionHttpEngine.fetchCalendarConfig(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            ).then<Object?>((v) => v, onError: (_) => null),
          ]);
          if (gen != _sessionGeneration) return;
          cloudTasksSnapshot = results[0] as CloudTaskListSnapshot?;
          cloudGrabSnapshot = results[1] as CloudGrabSnapshot?;
          workerWebhookConfig = results[2] as WorkerWebhookConfig?;
          workerMonitorStatus = results[3] as WorkerMonitorStatus?;
          final cacheStat = results[4] as WorkerCacheStats?;
          if (cacheStat != null) {
            workerCacheStats = cacheStat;
          }
          final calCfg = results[5] as CloudCalendarConfig?;
          if (calCfg != null) {
            cloudCalendarConfig = calCfg;
          }
          _hasLoadedWorkerCloudState = true;
          _markNetworkReachable();
          unawaited(_pushGlanceSnapshot());
          if (!silent && cloudTasksSnapshot != null) {
            statusMessage =
                '已刷新云端任务中心：共 ${cloudTasksSnapshot!.tasks.length} 项任务（${cloudTasksSnapshot!.activeTaskCount} 项运行中）';
          }
        } on AcademicException catch (error) {
          if (gen == _sessionGeneration) {
            if (error.status == AcademicStatus.NETWORK_RETRYABLE) {
              _recordNetworkUnreachable(error);
            }
            if (!silent) {
              lastError = _formatAcademicFailure('读取云端状态', error);
              statusMessage = lastError!;
            }
          }
        } catch (error) {
          if (!silent && gen == _sessionGeneration) {
            lastError = '读取云端状态异常：$error';
            statusMessage = lastError!;
          }
        }
      },
    );
  }

  /// 查询当前已连接有状态 Worker 的代理响应缓存统计（`GET /v1/cache`）。
  Future<WorkerCacheStats?> refreshWorkerCacheStats({
    bool silent = false,
  }) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }
    final gen = _sessionGeneration;
    try {
      final stats = await WorkerSessionHttpEngine.fetchCacheStats(
        workerBaseUrl: creds.workerUrl,
        apiKey: creds.apiKey,
        client: _workerHttpClient,
      );
      if (gen != _sessionGeneration) return null;
      workerCacheStats = stats;
      notifyListeners();
      return stats;
    } on AcademicException catch (error) {
      if (!silent && gen == _sessionGeneration) {
        lastError = '读取云端缓存统计失败（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    } catch (error) {
      if (!silent && gen == _sessionGeneration) {
        lastError = '读取云端缓存统计异常：$error';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }
  }

  /// 仅清除本地业务数据缓存（保留已保存账号、凭据、Worker 密钥与自定义课程）。
  Future<int> clearLocalAcademicCache({bool allAccounts = false}) async {
    if (isDemoMode && !allAccounts) {
      statusMessage = '演示模式不会写入本地业务缓存';
      notifyListeners();
      return 0;
    }
    final removed = allAccounts
        ? await _cache.clearAll()
        : await _cache.clearAccount(_scopeStorageKey);
    _cacheUpdatedAtMs.clear();
    _hasLoadedCatalog = false;
    hasLoadedSchedule = false;
    _loadedScheduleTermId = '';
    hasLoadedGrades = false;
    hasLoadedExams = false;
    hasLoadedAcademicProgress = false;
    hasLoadedEnrolledCourses = false;
    _loadedEnrolledTermId = '';
    _hasLoadedClassroomFilters = false;
    statusMessage = removed > 0
        ? '已清除 $removed 项本地业务缓存（已保留账号凭据与自定义课程）'
        : '当前暂无可清除的本地业务缓存';
    notifyListeners();
    return removed;
  }

  /// 清空有状态 Worker 云端代理响应缓存（`DELETE /v1/cache`）。
  Future<int?> clearRemoteWorkerCache({String? category}) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }
    final gen = _sessionGeneration;
    return _runWithFlag(
      (value) => isClearingRemoteCache = value,
      clearError: true,
      () async {
        try {
          final cleared = await WorkerSessionHttpEngine.clearRemoteCache(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            category: category,
            client: _workerHttpClient,
          );
          if (gen != _sessionGeneration) return cleared;
          try {
            workerCacheStats = await WorkerSessionHttpEngine.fetchCacheStats(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            );
          } catch (_) {}
          final cleanCat = category?.trim() ?? '';
          statusMessage = cleanCat.isEmpty
              ? '已清空云端 Worker 代理缓存（共清理 $cleared 项）'
              : '已清空云端 Worker「$cleanCat」分类缓存（共清理 $cleared 项）';
          return cleared;
        } on AcademicException catch (error) {
          if (gen == _sessionGeneration) {
            lastError = '清空云端缓存失败（${error.status.name}）：${error.message}';
            statusMessage = lastError!;
          }
          return null;
        } catch (error) {
          if (gen == _sessionGeneration) {
            lastError = '清空云端缓存异常：$error';
            statusMessage = lastError!;
          }
          return null;
        }
      },
    );
  }

  /// 查询统一云端任务列表（`GET /v1/tasks`）。
  Future<CloudTaskListSnapshot?> loadCloudTasks({bool silent = false}) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }

    return _runWithFlag(
      (value) => isLoadingCloudTasks = value,
      () async {
        try {
          final snap = await WorkerSessionHttpEngine.fetchCloudTasks(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          cloudTasksSnapshot = snap;
          if (!silent) {
            lastError = null;
            statusMessage =
                '已同步云端任务列表：${snap.tasks.length} 项任务（${snap.activeTaskCount} 项启用中）';
          }
          return snap;
        } on AcademicException catch (error) {
          if (!silent) {
            lastError = '加载云端任务列表失败（${error.status.name}）：${error.message}';
            statusMessage = lastError!;
          }
          return null;
        } catch (error) {
          if (!silent) {
            lastError = '加载云端任务列表异常：$error';
            statusMessage = lastError!;
          }
          return null;
        }
      },
    );
  }

  /// 查询单个云端任务完整详情与执行日志（`GET /v1/tasks/:taskId`）。
  Future<CloudTaskDetail?> loadCloudTaskDetail(
    String taskId, {
    bool silent = false,
  }) async {
    if (!isGrabFeatureEnabled && taskId.trim().startsWith('grab:')) {
      return null;
    }
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }

    if (!silent) {
      isLoadingCloudTasks = true;
      notifyListeners();
    }
    try {
      final detail = await WorkerSessionHttpEngine.fetchCloudTaskDetail(
        workerBaseUrl: creds.workerUrl,
        apiKey: creds.apiKey,
        taskId: taskId,
        client: _workerHttpClient,
      );
      cloudTaskDetails = <String, CloudTaskDetail>{
        ...cloudTaskDetails,
        detail.taskId: detail,
      };
      if (!silent) {
        lastError = null;
      }
      return detail;
    } on AcademicException catch (error) {
      if (!silent) {
        lastError = '加载任务详情失败（${error.status.name}）：${error.message}';
        statusMessage = lastError!;
      }
      return null;
    } catch (error) {
      if (!silent) {
        lastError = '加载任务详情异常：$error';
        statusMessage = lastError!;
      }
      return null;
    } finally {
      if (!silent) {
        isLoadingCloudTasks = false;
      }
      notifyListeners();
    }
  }

  /// 修改单个云端任务开关、巡检间隔或基线（`PATCH /v1/tasks/:taskId`）。
  Future<CloudTaskDetail?> updateCloudTaskConfig(
    String taskId,
    Map<String, Object?> patch,
  ) async {
    if (!isGrabFeatureEnabled && taskId.trim().startsWith('grab:')) {
      return null;
    }
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final detail = await WorkerSessionHttpEngine.patchCloudTask(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            taskId: taskId,
            patch: patch,
            client: _workerHttpClient,
          );
          cloudTaskDetails = <String, CloudTaskDetail>{
            ...cloudTaskDetails,
            detail.taskId: detail,
          };
          statusMessage =
              '已更新云端任务「${detail.title}」：${detail.enabled ? "已开启" : "已关闭"}';
          await refreshWorkerCloudState(silent: true);
          return detail;
        } on AcademicException catch (error) {
          lastError = '更新云端任务失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '更新云端任务异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 立即手动触发一次云端任务（`POST /v1/tasks/:taskId/run`；`grab:*` 必须传入 `confirmed: true`）。
  Future<CloudTaskDetail?> triggerCloudTaskNow(
    String taskId, {
    bool confirmed = false,
  }) async {
    if (!isGrabFeatureEnabled && taskId.trim().startsWith('grab:')) {
      return null;
    }
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final detail = await WorkerSessionHttpEngine.runCloudTask(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            taskId: taskId,
            confirmed: confirmed,
            client: _workerHttpClient,
          );
          cloudTaskDetails = <String, CloudTaskDetail>{
            ...cloudTaskDetails,
            detail.taskId: detail,
          };
          statusMessage = detail.summary.lastSummary.isNotEmpty
              ? '已执行「${detail.title}」：${detail.summary.lastSummary}'
              : '已触发执行云端任务「${detail.title}」';
          await refreshWorkerCloudState(silent: true);
          return detail;
        } on AcademicException catch (error) {
          lastError = '执行云端任务失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          if (error.status == AcademicStatus.RESULT_UNKNOWN) {
            unawaited(refreshWorkerCloudState(silent: true));
          }
          return null;
        } catch (error) {
          lastError = '执行云端任务异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 删除单个云端抢课任务（`DELETE /v1/tasks/grab:<id>`）。
  Future<bool> deleteCloudTaskById(String taskId) async {
    if (!isGrabFeatureEnabled && taskId.trim().startsWith('grab:')) {
      return false;
    }
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          await WorkerSessionHttpEngine.deleteCloudTask(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            taskId: taskId,
            client: _workerHttpClient,
          );
          final nextDetails = Map<String, CloudTaskDetail>.from(cloudTaskDetails)
            ..remove(taskId.trim());
          cloudTaskDetails = nextDetails;
          statusMessage = '已移除云端任务：$taskId';
          await refreshWorkerCloudState(silent: true);
          return true;
        } on AcademicException catch (error) {
          lastError = '删除云端任务失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return false;
        } catch (error) {
          lastError = '删除云端任务异常：$error';
          statusMessage = lastError!;
          return false;
        }
      },
    );
  }

  /// 将本地抢课队列与云端最新任务合并同步至云端 Durable Object（`GET /v1/grab` 后再 `PUT /v1/grab/queue`）：
  /// - 同 ID 任务以本机最新配置更新；
  /// - 仅本机存在的任务追加至云端；
  /// - 仅云端存在的任务完整保留，绝不静默删除；
  /// - 若同步前无法读取最新云端状态则中止提交，防止以不完整列表覆盖云端独有任务。
  Future<CloudGrabSnapshot?> syncLocalGrabQueueToCloud({
    int pollIntervalSec = 2,
    int scavengeIntervalSec = 10,
    bool resetOutcomes = false,
  }) async {
    if (!isGrabFeatureEnabled) return null;
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    if (_grabSession == null) {
      _bindGrabSessionForCurrentContext();
    }
    final localTasks = _grabSession?.tasks() ?? const <GrabTask>[];

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        // 1. 写入前必须拉取最新云端任务快照；拉取失败直接中止，严禁用不完整列表覆盖远端。
        final CloudGrabSnapshot latestCloud;
        try {
          latestCloud = await WorkerSessionHttpEngine.fetchCloudGrab(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = latestCloud;
        } on AcademicException catch (error) {
          lastError =
              '合并同步已中止：无法读取最新云端任务列表（${error.status.name}：${error.message}），已取消提交以防误删云端独有任务';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '合并同步已中止：无法读取最新云端任务列表（$error），已取消提交以防误删云端独有任务';
          statusMessage = lastError!;
          return null;
        }

        // 2. 本机队列为空时绝不清空云端独有任务（显式清空仅走「清空云端队列」二次确认入口）。
        if (localTasks.isEmpty) {
          if (latestCloud.tasks.isNotEmpty) {
            statusMessage =
                '本机队列为空，已保留云端现有 ${latestCloud.tasks.length} 项独有任务（如需清空请使用「清空云端队列」）';
            await loadCloudTasks(silent: true);
            return latestCloud;
          }
          lastError = '本地与云端抢课队列均为空，请先在「课程」页添加候选志愿后再同步到云端';
          statusMessage = lastError!;
          return null;
        }

        // 3. 按任务 ID 合并本机队列与云端独有任务后再提交 PUT /v1/grab/queue。
        final merged = CloudGrabSnapshot.mergeLocalAndCloudTasks(
          localTasks: localTasks,
          cloudTasks: latestCloud.tasks,
          resetOutcomes: resetOutcomes,
        );

        try {
          final snap = await WorkerSessionHttpEngine.putCloudGrabQueue(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            queuePayload: CloudGrabSnapshot.mergedQueuePayload(
              merged: merged,
              pollIntervalSec: pollIntervalSec,
              scavengeIntervalSec: scavengeIntervalSec,
              maxAttemptsPerTarget: latestCloud.maxAttemptsPerTarget,
              resetOutcomes: resetOutcomes,
            ),
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = snap;
          if (merged.preservedCloudOnlyCount > 0) {
            statusMessage =
                '已合并同步至云端（共 ${snap.taskCount} 项：同步 ${localTasks.length} 项本机任务，保留 ${merged.preservedCloudOnlyCount} 项仅云端任务）';
          } else {
            statusMessage = '已合并同步 ${snap.taskCount} 项抢课志愿至云端网关（待确认启动）';
          }
          await loadCloudTasks(silent: true);
          return snap;
        } on AcademicException catch (error) {
          lastError = '同步云端抢课队列失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '同步云端抢课队列异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 经用户显式二次确认后，启动云端无人值守抢课（`POST /v1/grab/start`）。
  Future<CloudGrabSnapshot?> startCloudGrabConfirmed({
    bool syncLocalFirst = true,
    int pollIntervalSec = 2,
    int scavengeIntervalSec = 10,
  }) async {
    if (!isGrabFeatureEnabled) return null;
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    if (_grabSession == null) {
      _bindGrabSessionForCurrentContext();
    }
    final localTasks = _grabSession?.tasks() ?? const <GrabTask>[];
    final hasExistingCloudTasks =
        (cloudGrabSnapshot?.tasks.isNotEmpty ?? false) ||
            (cloudTasksSnapshot?.grabTasks.isNotEmpty ?? false);

    if (localTasks.isEmpty && !hasExistingCloudTasks) {
      lastError = '本地与云端抢课队列均为空，请先在「课程」页添加候选志愿';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        CloudGrabMergeResult? mergedResult;
        if (syncLocalFirst && localTasks.isNotEmpty) {
          // 启动前同步本机配置时同样先拉取云端最新任务并做合并，发送 merge: true + localTasks 与兼容 tasks。
          try {
            final latestCloud = await WorkerSessionHttpEngine.fetchCloudGrab(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              client: _workerHttpClient,
            );
            cloudGrabSnapshot = latestCloud;
            mergedResult = CloudGrabSnapshot.mergeLocalAndCloudTasks(
              localTasks: localTasks,
              cloudTasks: latestCloud.tasks,
            );
          } on AcademicException catch (error) {
            lastError =
                '启动云端抢课已中止：无法读取最新云端任务列表（${error.status.name}：${error.message}），已取消提交以防误删云端独有任务';
            statusMessage = lastError!;
            return null;
          } catch (error) {
            lastError =
                '启动云端抢课已中止：无法读取最新云端任务列表（$error），已取消提交以防误删云端独有任务';
            statusMessage = lastError!;
            return null;
          }
        }

        try {
          final snap = await WorkerSessionHttpEngine.startCloudGrab(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            confirmed: true,
            merge: mergedResult != null,
            localTasks: mergedResult?.localTasksPayload,
            tasks: mergedResult?.tasksPayload,
            pollIntervalSec: pollIntervalSec,
            scavengeIntervalSec: scavengeIntervalSec,
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = snap;
          unawaited(_pushGlanceSnapshot());
          statusMessage =
              '已启动云端无人值守抢课（共 ${snap.taskCount} 项任务，客户端离线亦可继续轮询）';
          await loadCloudTasks(silent: true);
          return snap;
        } on AcademicException catch (error) {
          lastError = '启动云端抢课失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          if (error.status == AcademicStatus.RESULT_UNKNOWN) {
            unawaited(refreshWorkerCloudState(silent: true));
          }
          return null;
        } catch (error) {
          lastError = '启动云端抢课异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 暂停云端无人值守抢课轮询（`POST /v1/grab/pause`）。
  Future<CloudGrabSnapshot?> pauseCloudGrabEngine() async {
    if (!isGrabFeatureEnabled) return null;
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final snap = await WorkerSessionHttpEngine.pauseCloudGrab(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = snap;
          unawaited(_pushGlanceSnapshot());
          statusMessage = '已暂停云端无人值守抢课轮询';
          await loadCloudTasks(silent: true);
          return snap;
        } on AcademicException catch (error) {
          lastError = '暂停云端抢课失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '暂停云端抢课异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 经用户显式二次确认后，手动推进一拍云端抢课（`POST /v1/grab/step`）。
  Future<CloudGrabSnapshot?> stepCloudGrabConfirmed({String? taskId}) async {
    if (!isGrabFeatureEnabled) return null;
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final snap = await WorkerSessionHttpEngine.stepCloudGrab(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            confirmed: true,
            taskId: taskId,
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = snap;
          final latestMsg =
              snap.logs.isNotEmpty ? snap.logs.first.message : '已完成单拍推进';
          statusMessage = '云端单拍执行完成：$latestMsg';
          await loadCloudTasks(silent: true);
          return snap;
        } on AcademicException catch (error) {
          lastError = '云端单拍执行失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          if (error.status == AcademicStatus.RESULT_UNKNOWN) {
            unawaited(refreshWorkerCloudState(silent: true));
          }
          return null;
        } catch (error) {
          lastError = '云端单拍执行异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 清空云端抢课队列（`DELETE /v1/grab`）。
  Future<CloudGrabSnapshot?> clearCloudGrabQueue() async {
    if (!isGrabFeatureEnabled) return null;
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final snap = await WorkerSessionHttpEngine.clearCloudGrab(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          cloudGrabSnapshot = snap;
          unawaited(_pushGlanceSnapshot());
          cloudTaskDetails = Map<String, CloudTaskDetail>.fromEntries(
            cloudTaskDetails.entries.where((e) => !e.key.startsWith('grab:')),
          );
          statusMessage = '已清空云端抢课队列';
          await loadCloudTasks(silent: true);
          return snap;
        } on AcademicException catch (error) {
          lastError = '清空云端抢课队列失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '清空云端抢课队列异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 将内嵌 WebView 扫码/SSO/滑块登录提取到的 Cookie 推送至云端 Worker 加密保存并立即连接。
  Future<bool> pushBrowserCaptureToWorker({
    required BrowserLoginCapture capture,
    required String portalUrl,
    String? workerUrlOverride,
    String? apiKeyOverride,
    String label = '',
    String systemId = 'AUTO',
  }) async {
    if (capture.cookies.isEmpty) {
      lastError = '未提取到有效教务 Cookie，请确认已在内嵌浏览器中登录成功';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    final creds = await _resolveTargetWorkerCredentials(
      workerUrlOverride: workerUrlOverride,
      apiKeyOverride: apiKeyOverride,
    );
    if (creds == null) {
      lastError = '请先填写有效的 Worker 网关地址与 API Key';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    isBusy = true;
    lastError = null;
    notifyListeners();
    try {
      final effectivePortal =
          portalUrl.trim().isNotEmpty ? portalUrl.trim() : capture.finalUrl;
      final pushed = await WorkerSessionHttpEngine.pushSessionCookies(
        workerBaseUrl: creds.workerUrl,
        apiKey: creds.apiKey,
        cookies: capture.cookies.map((c) => c.toJson()).toList(growable: false),
        portalUrl: effectivePortal,
        systemId: systemId,
        client: _workerHttpClient,
      );
      isBusy = false;
      final connected = await loginWithWorkerApiKey(
        workerUrl: creds.workerUrl,
        apiKey: creds.apiKey,
        label: label,
      );
      if (connected && lastError == null) {
        final injected = pushed.injectedCookieCount ?? 0;
        statusMessage =
            '已向云端注入 ${injected > 0 ? injected : capture.cookies.length} 条会话 Cookie 并激活托管会话';
        notifyListeners();
      }
      return connected;
    } on AcademicException catch (error) {
      lastError = '注入云端 Cookie 失败（${error.status.name}）：${error.message}';
      statusMessage = lastError!;
      isBusy = false;
      notifyListeners();
      return false;
    } catch (error) {
      lastError = '注入云端 Cookie 异常：$error';
      statusMessage = lastError!;
      isBusy = false;
      notifyListeners();
      return false;
    }
  }

  /// 保存云端多通道 Webhook 推送配置（`PUT /v1/webhook`）。
  Future<WorkerWebhookConfig?> saveWorkerWebhook(
    Map<String, Object?> payload,
  ) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final cfg = await WorkerSessionHttpEngine.saveWebhookConfig(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            payload: payload,
            client: _workerHttpClient,
          );
          workerWebhookConfig = cfg;
          statusMessage =
              '已保存云端推送配置（${cfg.resolvedProvider} · ${cfg.maskedUrl}）';
          await loadCloudTasks(silent: true);
          return cfg;
        } on AcademicException catch (error) {
          lastError = '保存云端推送配置失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '保存云端推送配置异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 清除云端 Webhook 推送配置（`DELETE /v1/webhook`）。
  Future<WorkerWebhookConfig?> deleteWorkerWebhook() async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final cfg = await WorkerSessionHttpEngine.deleteWebhookConfig(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          workerWebhookConfig = cfg;
          statusMessage = '已清除云端推送 Webhook 配置';
          await loadCloudTasks(silent: true);
          return cfg;
        } on AcademicException catch (error) {
          lastError = '清除云端推送配置失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '清除云端推送配置异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  /// 发送一次云端测试推送（`POST /v1/webhook/test`）。
  Future<WorkerWebhookConfig?> sendWorkerWebhookTest() async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    return _runWithFlag(
      (value) => isMutatingCloudState = value,
      clearError: true,
      () async {
        try {
          final cfg = await WorkerSessionHttpEngine.testWebhook(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          workerWebhookConfig = cfg;
          statusMessage =
              '云端测试推送已发送（${cfg.resolvedProvider} · ${cfg.maskedUrl}）';
          return cfg;
        } on AcademicException catch (error) {
          lastError = '云端测试推送失败（${error.status.name}）：${error.message}';
          statusMessage = lastError!;
          return null;
        } catch (error) {
          lastError = '云端测试推送异常：$error';
          statusMessage = lastError!;
          return null;
        }
      },
    );
  }

  // ===================== Worker WebCAL 只读日历订阅管理 =====================

  /// 查询当前 Worker 的 WebCAL 只读日历订阅配置（`GET /v1/calendar/config`）。
  Future<CloudCalendarConfig?> refreshCloudCalendarConfig({
    bool silent = false,
  }) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }

    final gen = _sessionGeneration;
    return _runWithFlag(
      (value) => isLoadingCloudCalendar = value,
      clearError: !silent,
      () async {
        try {
          final cfg = await WorkerSessionHttpEngine.fetchCalendarConfig(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          if (gen != _sessionGeneration) return null;
          cloudCalendarConfig = cfg;
          _markNetworkReachable();
          return cfg;
        } on AcademicException catch (error) {
          if (gen == _sessionGeneration && !silent) {
            lastError = _formatAcademicFailure('查询 WebCAL 日历订阅状态', error);
            statusMessage = lastError!;
          }
          return null;
        } catch (error) {
          if (gen == _sessionGeneration && !silent) {
            lastError = '查询 WebCAL 日历订阅状态异常：$error';
            statusMessage = lastError!;
          }
          return null;
        }
      },
    );
  }

  /// 开启或重置可吊销的只读 WebCAL 订阅令牌，并自动上传当前脱敏课表与考期快照。
  Future<CloudCalendarRotateResult?> rotateCloudCalendarToken() async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return null;
    }

    final gen = _sessionGeneration;
    return _runWithFlag(
      (value) => isMutatingCloudCalendar = value,
      clearError: true,
      () async {
        try {
          final rotated = await WorkerSessionHttpEngine.rotateCalendarToken(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          if (gen != _sessionGeneration) return null;
          lastRotatedCalendarUrls = rotated;
          final baseCfg = cloudCalendarConfig ?? const CloudCalendarConfig();
          cloudCalendarConfig = baseCfg.copyWith(
            enabled: rotated.enabled,
            hasToken: true,
            tokenHint: rotated.tokenHint,
          );

          final payload = buildCurrentCalendarSyncPayload();
          try {
            final synced = await WorkerSessionHttpEngine.syncCalendarSnapshot(
              workerBaseUrl: creds.workerUrl,
              apiKey: creds.apiKey,
              payload: payload,
              client: _workerHttpClient,
            );
            if (gen == _sessionGeneration) {
              cloudCalendarConfig = (cloudCalendarConfig ?? baseCfg).copyWith(
                enabled: rotated.enabled,
                hasToken: true,
                tokenHint: rotated.tokenHint,
                hasSnapshot: true,
                snapshotUpdatedAt: synced.updatedAt,
                classCount: synced.classCount,
                examCount: synced.examCount,
                mergedMonitorExamCount: synced.mergedMonitorExamCount,
                calendarName: payload.calendarName,
                termId: payload.termId,
                etag: synced.etag,
              );
              statusMessage =
                  '已生成只读 WebCAL 订阅链接并同步 ${synced.classCount} 门排课、${synced.examCount} 场考试';
            }
          } catch (_) {
            if (gen == _sessionGeneration) {
              statusMessage = '已生成只读 WebCAL 订阅链接（请点击「立即同步课表与考期」上传快照）';
            }
          }
          _markNetworkReachable();
          return rotated;
        } on AcademicException catch (error) {
          if (gen == _sessionGeneration) {
            lastError = _formatAcademicFailure('生成 WebCAL 订阅链接', error);
            statusMessage = lastError!;
          }
          return null;
        } catch (error) {
          if (gen == _sessionGeneration) {
            lastError = '生成 WebCAL 订阅链接异常：$error';
            statusMessage = lastError!;
          }
          return null;
        }
      },
    );
  }

  /// 将当前已加载的脱敏课表与考期快照推送至 Worker（`PUT /v1/calendar/snapshot`）。
  Future<CloudCalendarSyncResult?> syncCloudCalendarSnapshot({
    bool silent = false,
  }) async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      if (!silent) {
        lastError = '当前未连接有状态 Worker 网关';
        statusMessage = lastError!;
        notifyListeners();
      }
      return null;
    }

    final gen = _sessionGeneration;
    Future<CloudCalendarSyncResult?> runSync() async {
      try {
        final payload = buildCurrentCalendarSyncPayload();
        final synced = await WorkerSessionHttpEngine.syncCalendarSnapshot(
          workerBaseUrl: creds.workerUrl,
          apiKey: creds.apiKey,
          payload: payload,
          client: _workerHttpClient,
        );
        if (gen != _sessionGeneration) return null;
        final baseCfg = cloudCalendarConfig ?? const CloudCalendarConfig();
        cloudCalendarConfig = baseCfg.copyWith(
          hasSnapshot: true,
          snapshotUpdatedAt: synced.updatedAt,
          classCount: synced.classCount,
          examCount: synced.examCount,
          mergedMonitorExamCount: synced.mergedMonitorExamCount,
          calendarName: payload.calendarName,
          termId: payload.termId,
          etag: synced.etag,
        );
        _markNetworkReachable();
        if (!silent) {
          statusMessage =
              'WebCAL 云端日历快照已同步：${synced.classCount} 门排课、${synced.examCount} 场考试';
        }
        return synced;
      } on AcademicException catch (error) {
        if (gen == _sessionGeneration && !silent) {
          lastError = _formatAcademicFailure('同步 WebCAL 日历快照', error);
          statusMessage = lastError!;
        }
        return null;
      } catch (error) {
        if (gen == _sessionGeneration && !silent) {
          lastError = '同步 WebCAL 日历快照异常：$error';
          statusMessage = lastError!;
        }
        return null;
      }
    }

    if (silent) {
      final result = await runSync();
      if (!_disposed && gen == _sessionGeneration && result != null) {
        notifyListeners();
      }
      return result;
    }
    return _runWithFlag(
      (value) => isMutatingCloudCalendar = value,
      clearError: true,
      runSync,
    );
  }

  /// 吊销 WebCAL 订阅令牌并清空云端日历快照（`DELETE /v1/calendar`）。
  Future<bool> disableCloudCalendar() async {
    final creds = await _resolveTargetWorkerCredentials();
    if (creds == null) {
      lastError = '当前未连接有状态 Worker 网关';
      statusMessage = lastError!;
      notifyListeners();
      return false;
    }

    final gen = _sessionGeneration;
    return _runWithFlag(
      (value) => isMutatingCloudCalendar = value,
      clearError: true,
      () async {
        try {
          await WorkerSessionHttpEngine.clearCalendarFeed(
            workerBaseUrl: creds.workerUrl,
            apiKey: creds.apiKey,
            client: _workerHttpClient,
          );
          if (gen != _sessionGeneration) return false;
          lastRotatedCalendarUrls = null;
          cloudCalendarConfig = const CloudCalendarConfig(
            enabled: false,
            hasToken: false,
          );
          statusMessage = '已吊销 WebCAL 订阅链接并清空云端日历快照';
          return true;
        } on AcademicException catch (error) {
          if (gen == _sessionGeneration) {
            lastError = _formatAcademicFailure('关闭 WebCAL 日历订阅', error);
            statusMessage = lastError!;
          }
          return false;
        } catch (error) {
          if (gen == _sessionGeneration) {
            lastError = '关闭 WebCAL 日历订阅异常：$error';
            statusMessage = lastError!;
          }
          return false;
        }
      },
    );
  }

  /// 当 Worker 会话激活且 WebCAL 已开启时，在课表/考期/自定义课/作息变更后静默尽力同步云端日历快照。
  void _scheduleAutoCloudCalendarSync() {
    if (_disposed ||
        !isWorkerSessionActive ||
        isDemoMode ||
        cloudCalendarConfig?.enabled != true) {
      return;
    }
    unawaited(
      _dedupeLoad(
        'calendarAutoSync',
        joinExisting: true,
        () => syncCloudCalendarSnapshot(silent: true).then((_) {}),
      ),
    );
  }

  Future<void> clearAllLocalData() async {
    _stopGrabLoopInternal(
      endLiveActivity: false,
      pushGlanceSnapshot: false,
    );
    cloudCalendarConfig = null;
    lastRotatedCalendarUrls = null;
    await _clearGlanceSnapshot();
    await _endAllLiveActivities();
    final failedSteps = <String>[];
    final client = _client;
    if (client != null && isDemoMode && !await _tryStoreOp(client.clearAll)) {
      failedSteps.add('当前会话凭据');
    }
    final liveClient = (!isDemoMode && client != null)
        ? client
        : _makeLiveClient(
            allowedHosts: const <String>[],
            requireSecure: false,
          );
    if (!await _tryStoreOp(liveClient.clearAll)) {
      failedSteps.add('本机保存的账号凭据与 Cookie 会话');
    }
    if (!await _tryStoreOp(_workerGatewayVault.forgetAll)) {
      failedSteps.add('Worker API Key');
    }
    if (!await ai.clearAllData()) {
      failedSteps.add('AI 模型 API Key');
    }
    await _prefs.purgeAllWebOptInWorkerApiKeys();
    await _cache.clearAll();
    await _notifications.clearCourseReminders();
    await _prefs.clear();
    themeMode = _prefs.themeMode;
    motionPreference =
        MotionPreference.fromStorageKey(_prefs.motionPreferenceKey);
    appleGlassPreference =
        AppleGlassPreference.fromStorageKey(_prefs.appleGlassPreferenceKey);
    totalWeeks = _prefs.totalWeeks;
    periodTimes = _prefs.loadPeriodTimes();
    profiles = const <AccountProfile>[];
    savedSessions = const <SavedAccount>[];
    savedWorkerGateways = const <SavedWorkerGateway>[];
    lastRelayHealth = null;
    lastWorkerHealth = null;
    activeWorkerUrl = '';
    _activeWorkerApiKey = '';
    cloudTasksSnapshot = null;
    cloudTaskDetails = const <String, CloudTaskDetail>{};
    cloudGrabSnapshot = null;
    workerWebhookConfig = null;
    workerMonitorStatus = null;
    workerCacheStats = null;
    cloudCalendarConfig = null;
    lastRotatedCalendarUrls = null;
    grabLogs.clear();
    _suppressAutoCourseLiveActivityOnce = true;
    try {
      await startDemoMode();
    } finally {
      _suppressAutoCourseLiveActivityOnce = false;
    }
    if (failedSteps.isNotEmpty) {
      _reportSecureStoreFailures(
        '本地偏好已重置并回到演示模式，但部分凭据未能清除',
        failedSteps,
      );
      return;
    }
    statusMessage = '已彻底清除本机保存的凭据、Worker 密钥、Cookie 会话与本地偏好，回到演示模式';
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _grabTimer?.cancel();
    ai.dispose();
    unawaited(_glanceBridge.dispose());
    unawaited(_residency.dispose());
    super.dispose();
  }
}
