# 系统架构与协议设计

CourseLens 采用**端口与适配器（Hexagonal / Clean Architecture）**分层架构：业务逻辑、协议状态机与安全策略全部沉淀在零平台依赖的纯 Dart 内核中，桌面/移动/Web 五端只负责提供各自对应的硬件存储、HTTP 传输与原生外壳能力。

## 分层总览

```mermaid
flowchart TB
  UI["UI 与状态编排层 (lib/ui/)\nAppController · AiController · AdaptiveAppShell (AppleGlassShell)\n课程/课表/AI助手/学业/(可选)抢课 · 引导页 · 设置 · SelfTestRunner"]
  Core["纯 Dart 协议内核 (lib/core/)\n零 Flutter / 零 dart:io / 零 dart:html / 零 dart:js_interop"]
  Ports["抽象端口 (lib/core/port/)\nHttpEngine · SecureStore · KeyValueStore · TextDecoder · SecureRandom"]
  Data["五端平台适配层 (lib/data/)\nIoHttpEngine / RelayHttpEngine / WorkerSessionHttpEngine · PlatformSecureStore / InMemorySecureStore\nAcademicCacheStore · SchoolPresetRegistry · AiHttpTransport · AppleWindowBridge\nGlanceBridge · LiveActivityBridge · ResidencyService · WebSessionBridge · IcsExporter · NotificationService"]
  Relay["无状态中继 & 有状态 Worker 网关\ntools/relay_server.dart · relay/cloudflare_worker.js · workers/session_gateway (含 WebCAL 订阅)"]

  UI --> Core
  UI --> Data
  Core --> Ports
  Data -.实现.-> Ports
  Data --Web端--> Relay
```

## 1. 纯 Dart 协议内核（`lib/core/`）

`lib/core/` 在 Dart VM 与 WebAssembly（`dart2wasm`）下运行完全相同的确定性代码。任何对 `package:flutter/`、`dart:io`、`dart:html` 或 `dart:js_interop` 的导入都会触发 [`test/widget_test.dart`](../test/widget_test.dart) 的自动守卫失败。

| 模块 | 职责与核心类 | 代码位置 |
| --- | --- | --- |
| 业务总门面 | `AcademicClient`：统一暴露登录、课表、成绩、考试、学业进度、空教室、已选名单、选/退课与 `.ics` 导出接口 | [`lib/core/academic_client.dart`](../lib/core/academic_client.dart) |
| 抽象端口 | `HttpEngine`、`SecureStore`、`KeyValueStore`、`TextDecoder`、`SecureRandom` | [`lib/core/port/`](../lib/core/port/) |
| 加密与编码 | 零外部加密库依赖的 `BigInt` RSA PKCS#1 v1.5（`ZhengfangRsa`）与严格 `Base64Codec` | [`lib/core/crypto/`](../lib/core/crypto/) |
| 登录协议流 | 新正方直连 `ZhengfangJwglxtLoginFlow`、CAS 认证 `ZhengfangCasLoginFlow`、浏览器会话接管 `BrowserSessionImportFlow` | [`lib/core/login/`](../lib/core/login/) |
| 教务读取与探测 | `StudyProbe`、`StudyReader`、`StudyTransport`：覆盖课表（含 `sjkList` 实践课）、成绩（含分项明细）、考试、校区作息、学业进度（`N105515`）、已选名单（`N255010`）、空教室（`N2155`） | [`lib/core/study/`](../lib/core/study/) |
| 解析与数学 | `SystemDetector`、HTML/JSON 解析器、GBK/UTF-8 嗅探（`PageCharset`）、`GradeMath`（加权均分、必修绩点、初修/补考/重修去重、补考绩点 1.00 封顶） | [`lib/core/parse/`](../lib/core/parse/) |
| 自主选课 | `ZhengfangSelection`：轮次/分类读取、课程查询、教学班余量查询与确认门禁后的选/退课请求 | [`lib/core/selection/zhengfang_selection.dart`](../lib/core/selection/zhengfang_selection.dart) |
| 抢课纯状态机 | `GrabEngine`、`GrabSession`、`GrabRunner`、`GrabExecutor`、`GrabQueueJson`（由全局开关 `CourseLensFeatures.grabCourseEnabled` 控制，默认关闭） | [`lib/core/grab/`](../lib/core/grab/) |
| AI 教务助手内核 | `AiAgentRunner`、`AiToolRegistry`（10 只读 + 6 提案工具，关闭抢课时为 15 个）、`AiAcademicAnalytics`、`OpenAiSseParser`、`AiConfig`（BYOK 多服务商预设） | [`lib/core/ai/`](../lib/core/ai/) |
| 功能开关 | `CourseLensFeatures`（`ENABLE_GRAB_COURSE` 默认 `false`，同步管控 App 与 CLI） | [`lib/core/feature_flags.dart`](../lib/core/feature_flags.dart) |
| 课表与日历规划 | `WeekGridPlanner`、`ScheduleConflicts`、`PeriodScheduleBuilder`、`ScheduleDateOverride`（调休停课/补课）、`FreeSlotParticipant`（零 PII 多人空档掩码）、`GpaScaleKind`（五种绩点换算）、`SandboxCandidate`（选课排课沙盘）、`IcsExport`、`GlanceSnapshot` / `GlanceSnapshotBuilder`、`CalendarSyncPayload`、`CourseReminderPlanner` | [`lib/core/schedule/`](../lib/core/schedule/) |
| 会话与凭据隔离 | `SessionStore`、`AccountSession`（`epoch` + 可重入 `Zone` 协议锁 + `retire()`）、`CredentialVault`、`SessionArchive` | [`lib/core/session/`](../lib/core/session/) |
| 网络安全与 Cookie | `HostPolicy`、RFC 6265 `CookieJar` & `SetCookie`、`GuardedHttpEngine`、`HostGuardedHttpEngine`、`FixtureHttpEngine` | [`lib/core/net/`](../lib/core/net/) |

## 2. 抢课纯函数状态机（`GrabEngine`）

[`GrabEngine`](../lib/core/grab/grab_engine.dart) 采用纯函数 `reduce(GrabState, GrabEvent) -> GrabDecision` 设计，自身不持有 `Timer` 或任何 IO 对象，由外层 `GrabSession` / `AppController` 驱动时钟脉冲（`GrabTimePassed`）：

- **三种执行模式**：
  - `IMMEDIATE`：立即提交；
  - `SCHEDULED`：到达 `startAtEpochSeconds` 前保持待命；
  - `SCAVENGE`：余量不足（`NO_CAPACITY`）时按冷却节拍持续捡漏。
- **状态防穿透与防重发**：
  - 提交前若处于实连模式，UI 层（[`GrabScreen`](../lib/ui/grab/grab_screen.dart)）强制二次弹窗确认；
  - 若 POST 提交遇到超时或传输层未知状态（`RESULT_UNKNOWN`），状态机将目标置为 `NEEDS_CONFIRMATION`，后续节拍**仅产出只读核实指令 `GrabConfirmResult`**，绝不盲目重发 `GrabSubmit`。

## 3. 五端平台适配层（`lib/data/`）

通过 Dart 条件导入（`if (dart.library.io)` / `if (dart.library.js_interop)`）实现五端统一编译：

| 适配模块 | Android / iOS / macOS / Windows | Web (Wasm / JS) |
| --- | --- | --- |
| HTTP 引擎 | `IoHttpEngine`：禁用自动跳转，单跳手动追踪 302 与多值 `Set-Cookie`，并自动升级反代同主机 `https -> http` 跳转 | `RelayHttpEngine`：通过 `POST /v1/forward` 对接本地或 Cloudflare 无状态中继，完整回传 `hopCookies` |
| 安全存储 | `PlatformSecureStore`：基于 `flutter_secure_storage`（Keychain / Keystore / DPAPI），不可用即抛 `STORAGE_UNAVAILABLE` | `InMemorySecureStore`：仅驻留当前标签页内存，绝不写入 `localStorage` |
| 业务缓存与预设 | `AcademicCacheStore`（分类型 TTL 非敏感本地缓存，支持 CLI `--no-cache` 穿透）；`SchoolPresetRegistry`（通用模板与可选高校预设解耦） | 同源内存/本地非敏感展示缓存（严禁存密码/原始 Cookie） |
| 文本解码与提醒 | `charset_text_decoder_io.dart`（GBK/GB18030/UTF-8）；`notification_service_io.dart`（`timezone` + `Asia/Shanghai` 滚动 60 条提醒） | `charset_text_decoder_web.dart`（浏览器原生 `TextDecoder` 瘦身）；`notification_service_web.dart`（轻量无操作存根，避免打包 `timezone` 库） |
| AI 传输与多模态 | `AiHttpTransport`（原生 SSE 流式）+ `AiImagePicker`（相机/相册图片解析） | 浏览器 Fetch SSE 流式 + 文件选择（`ai_http_transport_web.dart`） |
| 原生液态玻璃桥接 | `AppleWindowBridge`：iOS 26+ 原生 `UITabBar` / `UISegmentedControl` / `UISwitch` / `UISlider` / `UIMenu` / `UIButton.Configuration.glass()`；macOS 26+ `NSGlassEffectView` / `NSMenu` | 跨平台光学液态玻璃 / GPU 快路径回退（禁用高开销 Web `BackdropFilter` FBO 回读） |
| 浏览器 SSO 接管 | `InAppWebView` + `WebSessionNavigationGuard` 域名护栏，登录后提取 `CookieManager` 会话导入内核 | 明确提示受同源策略与 `HttpOnly` 限制不支持提取，引导使用直连协议或原生端 |
| 常驻保活 (`ResidencyService`) | macOS/Windows：系统托盘（Windows 动态课表/考期/抢课菜单）+ 关闭到托盘 + 开机自启 + 防休眠；Android：前台通知服务 + 唤醒锁；iOS：前台防息屏 | 仅当前标签页亮屏防休眠轮询（Wake Lock API 不可用时静默降级） |
| 速览与小组件 (`GlanceBridge`) | macOS：`courselens/macos_menubar` 原生 Liquid Glass 菜单栏状态项与 SwiftUI 弹出面板；Android/iOS：`courselens/glance` 推送 14 天脱敏 `GlanceSnapshot` 与 `courselens://open?tab=...` 冷/热深链路由 | 安全无操作存根，零 `dart:io` 泄漏 |
| iOS 灵动岛 (`LiveActivityBridge`) | iOS 16.2+：`courselens/live_activity` 驱动课表与抢课双场景 `ActivityKit` 实时活动（零 APNs），其余原生端自动空操作 | 安全无操作存根，零 `dart:io` 泄漏 |
| `.ics` 导出 | 桌面端弹出系统保存对话框；移动端通过系统分享面板导出（支持课程 + 考试 + `VALARM`） | 生成 UTF-8 Blob 并触发浏览器下载 |
| 本地课前提醒 | `flutter_local_notifications` + `Asia/Shanghai` 时区滚动排布最多 60 条（适配 iOS 64 条上限） | 保持安全无操作降级，不中断主流程 |

> [!TIP]
> **Web 性能与包体优化**：仓库通过 [`web/_headers`](../web/_headers) 启用 `COOP: same-origin` 与 `COEP: credentialless` 以激活多线程 Skwasm，配合 [`tools/optimize_web_build.mjs`](../tools/optimize_web_build.mjs) 自动剔除未使用的 `Lucide100`–`Lucide600` 可变字重字体与移动端插件资源；Web 端默认启用按需懒挂载标签页、`ActiveAppControllerBuilder` 精细化重建范围隔离与无 `BackdropFilter` 回读的 GPU 快路径。

## 4. 全平台日常触达链路（Everyday Reach · M1–M3）

全平台日常触达围绕单一脱敏快照契约 [`GlanceSnapshot`](../lib/core/schedule/glance_snapshot.dart)（Schema v1，严格不含密码、Cookie、学号或姓名等敏感字段）展开：

- **M1 · 日历生态与桌面常驻速览**：
  - `GlanceSnapshotBuilder` 在纯 Dart 内核中将课表、自定义课、考期与抢课运行态物化为未来 14 天日程快照；
  - `IcsExport` 支持课程与考试合并导出及可配置 `VALARM` 提醒；有状态 Cloudflare Worker 提供只读 WebCAL 订阅（`/cal/:token/{all,classes,exams}.ics`，令牌与主 API Key 隔离、支持自动合并考期巡检与 `ETag`/`304` 条件缓存）；
  - macOS 原生 Liquid Glass 菜单栏弹出面板（`courselens/macos_menubar`）与 Windows 动态托盘菜单实时消费 `GlanceSnapshot`。
- **M2 · 移动端桌面 / 锁屏小组件与深链路由**：
  - Android Material You AppWidget（下节课 / 周课表 / 考期倒计时）与 iOS `CourseLensWidgets`（Home Screen + Lock Screen）共享 `GlanceSnapshot` v1，离线按时间线自动推进；
  - 统一通过 `courselens/glance` 通道与 `courselens://open?tab=...` 深链（禁用 Flutter 默认路线接管以避免 `MaterialApp` 未知路由崩溃）直达课表、考期、抢课或设置页；
  - iOS 侧通过统一的 [`GlanceSharedStore`](../ios/CourseLensWidgets/GlanceSharedStore.swift) 实现双层跨进程共享：优先从 Mach-O 签名与 `embedded.mobileprovision` 动态发现宿主与小组件共有的已授权 App Group（原子 JSON 文件 + `UserDefaults` 双写），无 App Group 时自动回退至共享 Keychain Access Group（脱敏快照），全面兼容 Xcode / App Store / SideStore / AltStore / Sideloadly / Feather / ESign 与通配 P12 签名证书。
- **M3 · iOS 双场景灵动岛与零 APNs 快捷指令自动化**：
  - `LiveActivityBridge`（`courselens/live_activity`）驱动「今日课表灵动岛」与「抢课轮询实时进度灵动岛」，采用 SwiftUI 原生 `timerInterval` 离线倒计时，全程零 APNs 推送证书依赖；
  - iOS 17+ 锁屏/灵动岛支持交互式「下一节 ▸」免解锁切课（`AdvanceClassLiveActivityIntent`），并内置 `AppIntents` 快捷指令（`启动今日课表灵动岛` / `关闭课表灵动岛` / `查下一节课`），配合 iPhone「快捷指令 → 自动化」实现每日定时自动上岛；
  - **隐私与生命周期红线**：登出账号、清空全部本地数据或切换账号/模式时，`AppController` 立即调用 `GlanceBridge.clearSnapshot()` 与 `LiveActivityBridge.endAllActivities()`，确保桌面菜单栏、移动端小组件与灵动岛零旧账号残留。

## 5. 响应式 UI、液态玻璃与内置诊断（`lib/ui/`）

- **自适应液态玻璃导航外壳（[`AdaptiveAppShell`](../lib/ui/core/adaptive_shell.dart) → [`AppleGlassShell`](../lib/ui/apple/apple_glass_shell.dart)）**：
  - 窄屏（`<= 720px`）：iOS 26+ 使用原生 `UITabBar` 液态玻璃底栏，其余平台采用光学液态玻璃悬浮底栏（[`shaders/liquid_glass.frag`](../shaders/liquid_glass.frag)）；
  - 宽屏（`> 720px`）：macOS 26+ 使用原生 `NSGlassEffectView` 悬浮侧边栏，其余桌面与 Web 端采用同源光学侧边栏，并支持桌面端右侧折叠 AI 副驾驶面板。
- **首次启动引导（[`OnboardingScreen`](../lib/ui/onboarding/onboarding_screen.dart)）**：三步全屏向导（核心特性与隐私说明 → 教务接入/SSO/Worker/演示分流 → 可选 BYOK AI 助手配置）。
- **核心功能视图（默认显示 4 个主标签 + 折叠设置页；开启 `ENABLE_GRAB_COURSE=true` 后显示「抢课」第 5 主标签）**：
  1. `课程`（[`AppleCoursesScreen`](../lib/ui/apple/apple_courses_screen.dart)）：自主选课、全天候已选名单、空教室检索与选课排课沙盘（[`schedule_sandbox_sheet.dart`](../lib/ui/courses/schedule_sandbox_sheet.dart)）；
  2. `课表`（[`AppleScheduleScreen`](../lib/ui/apple/apple_schedule_screen.dart)）：7 日周视图、学期智能推算、调休停课/补课覆盖（[`schedule_overrides_sheet.dart`](../lib/ui/schedule/schedule_overrides_sheet.dart)）、多人空档匹配（[`free_slot_matcher_sheet.dart`](../lib/ui/schedule/free_slot_matcher_sheet.dart)）、实践课、作息设置与 `.ics` 导出；
  3. `AI`（[`AiAssistantScreen`](../lib/ui/ai/ai_assistant_screen.dart)）：流式 Markdown 对话、多服务商 BYOK 快捷配置、多模态图片解析、10 项只读查询工具与需用户卡片确认的 6 项写操作提案工具（默认隐藏抢课提案）；
  4. `学业`（[`GradesScreen`](../lib/ui/grades/grades_screen.dart)）：成绩单与分项明细、五种 GPA 制式换算与推演模拟器（[`gpa_simulator_sheet.dart`](../lib/ui/grades/gpa_simulator_sheet.dart)）、考试倒计时/座位、学业进度与培养方案树；
  5. `抢课`（[`GrabScreen`](../lib/ui/grab/grab_screen.dart)，默认由 `CourseLensFeatures.grabCourseEnabled` 隐藏关闭）：候选项优先级队列、定时时刻编辑、实时日志与安全状态徽章；
  6. `设置`（[`SettingsScreen`](../lib/ui/settings/settings_screen.dart)）：演示/实连/Worker API Key 托管、云端任务控制中心（含成绩/考试/课表巡检）、主题/液态玻璃/提醒/托盘/灵动岛开关、本地缓存管理与 **28 步离线全链路自检**（[`SelfTestRunner`](../lib/ui/state/self_test_runner.dart)）。
