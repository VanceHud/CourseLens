<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/brand_mark_dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/brand/brand_mark.png" />
    <img src="assets/brand/brand_mark.png" alt="CourseLens Logo" width="84" />
  </picture>
  <h1>CourseLens</h1>
  <p>面向高校学子的跨五端（<strong>Web · Android · Windows · macOS · iOS</strong>）纯 Dart 内核教务客户端</p>

  <p>
    <a href="https://github.com/VanceHud/CourseLens/actions/workflows/build-all-platforms.yml"><img src="https://github.com/VanceHud/CourseLens/actions/workflows/build-all-platforms.yml/badge.svg" alt="Build All 5 Platforms" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT" /></a>
    <img src="https://img.shields.io/badge/Version-1.2.6-1f6feb" alt="Version 1.2.6" />
    <img src="https://img.shields.io/badge/Flutter-%3E%3D3.41.0-02569B?logo=flutter" alt="Flutter >= 3.41.0" />
    <img src="https://img.shields.io/badge/Dart-%5E3.11.0-0175C2?logo=dart" alt="Dart ^3.11.0" />
    <img src="https://img.shields.io/badge/Platforms-Web%20%7C%20Android%20%7C%20Windows%20%7C%20macOS%20%7C%20iOS-success" alt="Platforms" />
  </p>

  <p>
    <a href="https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens"><img src="https://deploy.workers.cloudflare.com/button" alt="Deploy to Cloudflare" /></a>
  </p>

  <p>
    <strong>简体中文</strong> · <a href="README.en.md">English</a>
  </p>
</div>

---

**CourseLens** 是一个以**100% 纯 Dart 协议内核**驱动的开源高校教务客户端。无需任何自建中心化账号服务器——所有密码加密、会话 Cookie、课表规划与选课逻辑均在本地设备（或浏览器标签页内存）完成，支持 **开箱即用的离线演示模式** 与 **真实高校教务直连 / SSO 接管**。

## 核心特性

### 1. 纯 Dart 协议内核（`lib/core/`）
零 `package:flutter/`、零 `dart:io`、零 `dart:html`、零 `dart:js_interop` 依赖，在 Dart VM 与 WebAssembly (`dart2wasm`) 下共享同一套确定性代码：

- **多协议登录与身份识别**：支持新正方原生直连 `jwglxt`（CSRF + 零外部依赖 `BigInt` RSA PKCS#1 v1.5 加密、裸域名自动探测升级 `/jwglxt`）、CAS 统一认证、以及原生端内嵌浏览器 SSO / 扫码会话接管。
- **四套教务系统家族自动识别**：`SystemDetector` 自动识别 **新正方 (`ZF`)**、**旧正方 (`ZF_OLD`)**、**新强智 (`QZ`)** 与 **旧强智 (`QZ_OLD`)**，支持 GBK / GB18030 / UTF-8 自动编码探测解码。
- **课表排课、日历生态与全平台日常触达（Everyday Reach）**：
  - 7 日周视图、智能学期首周推算与按学期独立持久化、今日高亮、本周 / 非本周切换、自定义课程、实践课程（`sjkList`）与 **调休停课 / 补课覆盖**（[`ScheduleDateOverride`](lib/core/schedule/schedule_overrides.dart)）；
  - 区间图贪心泳道排布（`WeekGridPlanner`）、时间冲突检测（`ScheduleConflicts`）、一键作息生成（`PeriodScheduleBuilder`，含大课间及校区官方作息拉取/预设）、**零 PII 多人空档匹配**（[`FreeSlotParticipant`](lib/core/schedule/free_slot_matcher.dart)）与 **选课排课沙盘**（[`SandboxCandidate`](lib/core/schedule/schedule_sandbox.dart)）；
  - **14 天脱敏速览快照（`GlanceSnapshot` v1）与增强日历导出**：RFC 5545 标准 `.ics` 导出（支持合并考试日程与 `VALARM` 课前/考前提醒、FNV-1a 64-bit 确定性 UID、75 字节 UTF-8 安全折行与导出前核对弹窗）、有状态 Worker **只读 WebCAL 日历订阅**（`/v1/calendar/:token.ics`、自动合并考期巡检与 `ETag`/`304` 缓存）及 `Asia/Shanghai` 本地课前通知提醒（滚动注册最多 60 条未来提醒，适配 iOS 64 条上限）；
  - **桌面菜单栏/托盘、移动端小组件与 iOS 灵动岛**：macOS 原生 Liquid Glass 菜单栏弹出面板与 Windows 动态托盘；Android 4 款 Material You 与 iOS `CourseLensWidgets` 桌面/锁屏小组件（支持 `courselens://open?tab=...` 深链与动态 App Group / Keychain 共享回退）；iOS 双场景灵动岛（今日课表 + 可选抢课实时进度，原生 `timerInterval` 离线倒计时、iOS 17+ 锁屏「下一节 ▸」免解锁切课）与零 APNs `AppIntents` 快捷指令自动化。
- **学业与教务查询**：
  - **成绩单与 GPA 模拟**：多维检索排序、加权均分 / 必修绩点 / 分类学分统计、初修 / 补考 / 重修去重、补考绩点 1.00 封顶守卫、分项成绩明细，以及 **五种 GPA 制式换算**（本校原值 / 标准 4.0 / 北大 4.0 / WES 4.0 / 五分制 5.0）与目标绩点推演模拟器（[`gpa_scales.dart`](lib/core/schedule/gpa_scales.dart)）；
  - **考试与培养方案**：全学期考试倒计时 / 考场座位、学业进度与培养方案学分树（`N105515`）；
  - **全天候已选名单 & 空教室**：非选课阶段仍可查已选课程（`N255010`），支持周次/节次 `BigInt` 位掩码的多条件空教室查询（`N2155`）。
- **AI 教务助手（BYOK，[`lib/core/ai/`](lib/core/ai/)）**：
  - 支持 DeepSeek、OpenAI、Google Gemini、硅基流动、OpenRouter、Ollama 与自定义 OpenAI 兼容端点，纯客户端直连、流式 SSE + Markdown 渲染与多模态图片解析（课表/通知截图）；
  - 内置 **10 项只读查询工具**（日程、课表、成绩、确定性 GPA 推演、考试、培养方案、已选/可选/无冲突推荐、空教室）与 **6 项受控写操作提案工具**（默认关闭抢课时隐藏 `propose_enqueue_grab`，共 15 项），所有写提案均需用户点击确认卡片后方可执行。
- **跨平台液态玻璃 UI、首次引导与离线缓存**：
  - 采用统一 [`AppleGlassShell`](lib/ui/apple/apple_glass_shell.dart) 与 [`shaders/liquid_glass.frag`](shaders/liquid_glass.frag)：iOS 26+ 接入原生 `UITabBar`、`UISegmentedControl`、`UISwitch`、`UISlider`、下拉 `UIMenu` 与 `UIButton.Configuration.glass()`；macOS 26+ 接入 `NSGlassEffectView` 与 `NSMenu`；其余平台与 Web 提供同源光学/GPU 快路径降级及经典简约风格；
  - 内置三步首次引导向导（[`OnboardingScreen`](lib/ui/onboarding/onboarding_screen.dart)）、高校预设注册表（[`SchoolPresetRegistry`](lib/data/presets/school_presets.dart)）与分类型 TTL 非敏感本地缓存（[`AcademicCacheStore`](lib/data/storage/academic_cache_store.dart)）。
- **确定性抢课状态机（`GrabEngine`，默认关闭）**：支持 **立即执行 / 定时开抢 / 满员捡漏** 三种模式与多候选优先级队列，内置实时执行日志与 **28 步离线全链路自检控制台**（[`SelfTestRunner`](lib/ui/state/self_test_runner.dart)）。抢课功能通过 [`CourseLensFeatures.grabCourseEnabled`](lib/core/feature_flags.dart)（默认 `false`；构建时传 `--dart-define=ENABLE_GRAB_COURSE=true` 开启）与 Worker 环境变量 `GRAB_ENABLED="false"` 双端默认关闭，不影响普通单次手动选/退课。

### 2. 五端平台适配能力对比

| 平台 | HTTP 传输引擎 | 凭据与会话存储 | 内嵌浏览器 SSO / 扫码 | 日常触达、后台保活与导出 |
| --- | --- | --- | --- | --- |
| **macOS / Windows** | `IoHttpEngine`（手动追踪 302） | macOS Keychain / Windows DPAPI | 支持（`InAppWebView` + 域名护栏） | macOS 原生 Liquid Glass 菜单栏弹出面板 / Windows 动态托盘、关闭到托盘、开机自启、防休眠；`.ics`（含考试 + `VALARM`）保存对话框 |
| **Android** | `IoHttpEngine`（手动追踪 302） | Android Keystore | 支持（`InAppWebView` + 域名护栏） | Material You 桌面小组件（下节课/周课表/考期）+ `courselens://` 深链；前台常驻通知服务 + 唤醒锁；系统分享导出 `.ics` |
| **iOS (iPhone)** | `IoHttpEngine`（手动追踪 302） | iOS Keychain | 支持（`InAppWebView` + 域名护栏） | `CourseLensWidgets` 桌面/锁屏小组件（参数化 App Group 适配 SideStore/AltStore）、课表与抢课双场景灵动岛 + 零 APNs `AppIntents` 快捷指令每日自动上岛、前台防息屏轮询；系统分享导出 `.ics` |
| **Web (Wasm / JS)** | `RelayHttpEngine`（对接无状态中继） | 仅当前标签页内存（绝不落盘 `localStorage`） | 受 CORS 限制不支持，引导直连或原生端 | 当前标签页防休眠（Wake Lock API）、有状态 Worker 只读 WebCAL 日历订阅；浏览器下载 `.ics` |

### 3. 支持的教务系统矩阵

| 代号 | 教务家族 | 指纹特征 | 登录方式 | 课表 / 成绩 / 考试 | 选课 / 培养方案 / 空教室 |
| --- | --- | --- | --- | :---: | :---: |
| `ZF` | 新正方 (`jwglxt`) | `login_getpublickey` / `csrftoken` | 原生直连 · CAS · 浏览器接管 | ✅ | ✅（已内置青科大 QUST 主备节点与校区作息预设） |
| `ZF_OLD` | 旧正方 | `default2.aspx` / `CheckCode` | CAS · 浏览器接管 | ✅ | 仅只读 |
| `QZ` | 新强智 (`jsxsd`) | `var scode` · `LoginToXk` | CAS · 浏览器接管 | ✅ | 仅只读 |
| `QZ_OLD` | 旧强智 | `flag=sess` · `EncodeInp` | CAS · 浏览器接管 | ✅ | 仅只读 |

---

## 7 条安全与架构硬红线

1. **安全存储故障拒绝明文降级**：原生端安全存储不可用时立即抛出 `STORAGE_UNAVAILABLE`，Web 端会话仅驻留内存，绝不向 `localStorage` 写入明文密码或 Cookie。
2. **写操作零未确认发包**：选课/退课接口在 `confirmed == true` 前零网络发包，实连模式选课与抢课均强制二次确认。
3. **超时 `RESULT_UNKNOWN` 禁重发**：选课 POST 超时落入 `RESULT_UNKNOWN` 后，状态机转入 `NEEDS_CONFIRMATION` **只读核实已选名单**，绝不盲目重发写包。
4. **逐跳白名单与导航护栏**：每一跳请求与 302 重定向均经 [`HostPolicy`](lib/core/net/host_policy.dart) 校验；内嵌浏览器由 [`WebSessionNavigationGuard`](lib/data/webview/web_session_bridge_io.dart) 严格限制在同可注册高校域内（准确识别 `.edu.cn` 双标签公共后缀）；反代同主机 `https -> 302 http` 自动安全升级。
5. **会话退役封口**：账号切换或退出时调用 `AccountSession.retire()` 永久封存旧 `CookieJar`，彻底杜绝在途迟到响应写穿透。
6. **`lib/core/` 纯 Dart 纯度守卫**：由 [`test/widget_test.dart`](test/widget_test.dart) 自动化测试强制检查，严禁核心层耦合 Flutter 或平台库。
7. **传输安全默认与中继 SSRF 防护**：iOS/macOS 采用默认 ATS 且原生 WebView 使用 HTTPS；Android 设置 `usesCleartextTraffic="false"` 并禁止 WebView 明文与混合内容；本地中继禁用环境代理并校验公网 IP 建立连接，Cloudflare 中继强制要求配置 `ALLOWED_HOSTS` 并拦截环回、RFC1918 私网、链路本地、CGNAT 与 IPv6 ULA 地址，跨来源重定向丢弃原始 Cookie/Authorization 并阻断保留 POST 请求体的跳转。

详情请阅读 [`docs/security.md`](docs/security.md)。

---

## 快速开始

### 环境要求

- **Flutter SDK**：`>= 3.41.0`（CI 分析与原生构建固定 `3.41.9`；Web Wasm 构建固定 `3.50.2` 以启用多线程 Skwasm 竞态修复 `flutter/flutter#193695`）
- **Dart SDK**：`^3.11.0`
- **Node.js**（可选，用于运行 Cloudflare Worker 单测与 Web 打包优化脚本）：`>= 22.19.0`（Wrangler 4.173+ 的启动最低版本）

### 安装依赖与运行测试

```bash
# 1. 获取依赖
flutter pub get

# 2. 严格静态分析（零 warning / info）
dart analyze --fatal-infos

# 3. 运行全量自动化测试（Core + Relay + CLI + UI 流程 + 28 步自检）
flutter test

# 4. 运行 Cloudflare Worker 与 /cli-auth 生成校验（Node >= 22.19.0）
npm run cli-auth:check && npm run session-worker:test

# 5. 启动应用（默认进入离线演示模式；如需启用抢课页可附加 --dart-define=ENABLE_GRAB_COURSE=true）
flutter run
```

### Web 端运行与无状态中继

浏览器的同源策略（CORS）阻止纯前端直接读取高校教务站点的 `Set-Cookie` 与 `302 Location`。Web 端在**演示模式**下可直接运行；如需在 Web 端连接**真实高校教务**，可启动本地或自托管的无状态中继：

```bash
# 1. 启动本地无状态中继（默认监听 http://127.0.0.1:8787）
dart run tools/relay_server.dart --port=8787

# （可选）编译为独立可执行文件
dart compile exe tools/relay_server.dart -o build/courselens_relay

# 2. 本地调试或构建 Web Wasm 版本
flutter run -d chrome
flutter build web --wasm --release
```

如需将 Web 前端与 [`relay/cloudflare_worker.js`](relay/cloudflare_worker.js) 同源一体部署到自己的 Cloudflare Workers（内置 [`web/_headers`](web/_headers) COOP/COEP `credentialless` 多线程 Skwasm 支持与 [`tools/optimize_web_build.mjs`](tools/optimize_web_build.mjs) 瘦身脚本，同时提供无状态 `GET /cli-auth` 网页凭据桥接页；需配置服务端 `ALLOWED_HOSTS` 及可选的 `CLI_AUTH_PORTAL_URL`，支持一键部署、Workers Builds 自动构建或本地 Wrangler 发布），请参见详细教程：[`docs/web-relay-and-deployment.md`](docs/web-relay-and-deployment.md)。

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens)

### 有状态 Cloudflare Worker 会话托管网关（API Key 跨端接入）

除了无状态转发中继，仓库还提供完全独立的**有状态 Cloudflare Worker + SQLite Durable Object 会话托管服务**（[`workers/session_gateway/`](workers/session_gateway/)）：在自建 Worker 的 Durable Object 中集中维护教务登录状态（AES-256-GCM 静态加密 Cookie），默认采用**按需懒保活（无请求零后台唤醒，有请求顺路刷新并在遇到 HTTP `901` / 登录重定向时代次单飞自动重登）**，提供只读代理双层缓存、只读 WebCAL 订阅、默认关闭的成绩/考试/课表定时巡检，以及默认关闭（`GRAB_ENABLED="false"`）的无人值守抢课能力。五端 Flutter App（「设置 -> Worker API Key 托管」）与原生 CLI（`courselens auth worker` 或环境变量 `COURSELENS_WORKER_URL` + `COURSELENS_API_KEY`）只需凭自设 `API Key` 即可接入，客户端设备**零教务密码、零原始 Cookie 落盘**。部署与配置指南详见 [`docs/stateful-worker-api-key.md`](docs/stateful-worker-api-key.md)。

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens/tree/main/workers/session_gateway)

---

## 原生 CLI 与 AI Agent Skill

除五端图形界面外，仓库还提供 100% 共享 `lib/core/` 纯 Dart 协议内核、零 Flutter 依赖的**原生命令行工具**（[`tools/courselens_cli.dart`](tools/courselens_cli.dart)）与渐进式披露 **AI Agent Skill**（[`.agents/skills/courselens-cli/SKILL.md`](.agents/skills/courselens-cli/SKILL.md)）：

```bash
# 编译无外部依赖的原生单文件可执行程序并软链接到 ~/.local/bin
dart compile exe tools/courselens_cli.dart -o build/courselens
mkdir -p ~/.local/bin && ln -sf "$(pwd)/build/courselens" ~/.local/bin/courselens

# 开箱即用离线演示（任意目录独立运行）或切换真实教务会话
~/.local/bin/courselens --demo today
~/.local/bin/courselens --demo grades --stats
~/.local/bin/courselens --demo schedule --week 1 --ics /tmp/demo.ics
~/.local/bin/courselens --demo courses
~/.local/bin/courselens --demo select --course-id <id>      # 默认干跑预检（零写发包，退出码 2）
```

- **多后端安全存储、有状态 Worker API Key 托管与无状态 `/cli-auth` 桥接**：支持 macOS Keychain（`dev.courselens.cli`）、Linux `0600` 权限受检会话文件（`~/.config/courselens/session.json`）及只读 `COURSELENS_*` 环境变量；支持通过自建有状态 Worker 网关（`courselens auth worker --url <url>` 或 `COURSELENS_WORKER_URL` + `COURSELENS_API_KEY`，严禁 `--api-key` 明文命令行参数）实现跨端 API Key 接入；亦支持无状态网页凭据桥接 `GET /cli-auth`（适配密码保险箱类 AI Agent 自动填充 `#username` / `#password` 并将 `#cli-cookie-json` 管道导入 `--cookie-stdin`，零明文密码暴露给 LLM）、`.har` 抓包 / Cookie 导入与隐藏回显交互登录（严禁 `--password` 明文命令行参数）。
- **AI 友好、缓存可控与写操作门禁**：默认输出高密度紧凑 Markdown（支持 `--json` 管道过滤与 `--no-cache` 穿透缓存直连教务），内置 `today` 单次聚合日程摘要与 `worker calendar` WebCAL 订阅管理，并对 `select` / `drop`（及开启 `ENABLE_GRAB_COURSE=true` 后的 `worker grab`）强制两步 `--confirm` 确认门禁与 `RESULT_UNKNOWN` 只读核验。
- 完整用法与全局 Skill 安装指南请阅读 [`docs/cli-and-agent-skill.md`](docs/cli-and-agent-skill.md)。

### 给 AI Agent 的一键安装提示词

将以下提示词复制发送给 **Antigravity、Claude Code、Codex、Gemini CLI、Cursor 或 OpenClaw**，即可自动完成 CLI 编译、全局 Skill 挂载与零明文密码安全接入引导：

```text
请帮我自动安装并配置 CourseLens 高校教务 CLI 与 AI Agent Skill，严格按以下步骤执行：

1. 获取源码并编译原生二进制：
   - 若当前不在 CourseLens 仓库根目录，请克隆 `https://github.com/VanceHud/CourseLens.git`（例如克隆到 `~/CourseLens`）并进入该目录；若已在仓库内则直接复用并拉取最新代码。
   - 执行 `flutter pub get && dart compile exe tools/courselens_cli.dart -o build/courselens` 编译零外部依赖的原生单文件可执行程序。
2. 安装命令行并验证离线模式：
   - 执行 `mkdir -p ~/.local/bin && ln -sf "$(pwd)/build/courselens" ~/.local/bin/courselens` 创建软链接，并检查 `~/.local/bin` 是否在 `PATH` 中。
   - 运行 `~/.local/bin/courselens --demo today` 验证离线演示模式正常输出。
3. 安装全局 AI Agent Skill：
   - 自动检测我本机已有的全局 Agent 配置目录（如 `~/.gemini/config/skills/`、`~/.claude/skills/`、`~/.codex/skills/`，或在当前工作区使用 `.agents/skills/`），创建对应的 `courselens-cli` 子目录，并将 `"$(pwd)/.agents/skills/courselens-cli/SKILL.md"` 通过 `ln -sf` 软链接过去。
4. 安全引导连接真实高校教务（严禁索要明文密码）：
   - 运行 `~/.local/bin/courselens auth status --offline` 检查是否已有登录会话。
   - **绝对不要**让我在聊天窗口输入或粘贴教务密码，也不要在命令行传 `--password`。请只询问我的学校教务系统网址（及学号），并提供三种安全接入方式供我选择：
     (A) 密码保险箱自动填充 / `/cli-auth` 无状态网页凭据桥接：打开 `<your-relay-origin>/cli-auth`（或本机配置 `CLI_AUTH_PORTAL_URL` 并启动中继后打开 `http://127.0.0.1:8787/cli-auth`），自动填充 `#username` 与 `#password` 并提交 `#login-submit`，等待 `#auth-status[data-state="authenticated"]` 后将 `#cli-cookie-json` 管道传入 `~/.local/bin/courselens auth import-cookie --url <教务网址> --cookie-stdin`；
     (B) CAS / SSO / 扫码登录学校：引导我提供抓包 `.har` 文件或浏览器 Cookie，用 `~/.local/bin/courselens auth import-cookie --url <教务网址> --har <抓包文件.har>`（或 `--cookie-stdin`）导入；
     (C) 账号密码直连学校：生成完整的终端命令 `~/.local/bin/courselens auth login --url <教务网址> --user <学号>`，让我在自己的本地终端里交互式隐藏输入密码（自动存入 macOS Keychain 或 `0600` 权限会话文件），等我完成后再帮我运行 `~/.local/bin/courselens today` 核验。
```

---

## 五端构建与 CI 矩阵

```bash
flutter build web --wasm --release --no-web-resources-cdn && node tools/optimize_web_build.mjs  # Web (Wasm + JS)
flutter build apk --release                                                                   # Android APK
flutter build windows --release                                                               # Windows Desktop
flutter build macos --release                                                                 # macOS Desktop
flutter build ios --release --no-codesign                                                     # iOS (无签名产物)
```

仓库内置 [`.github/workflows/build-all-platforms.yml`](.github/workflows/build-all-platforms.yml)，在每次 push / PR 至 `main` 时自动执行全量分析测试与五端构建验证。

---

## 深入文档

- [系统架构与协议设计](docs/architecture.md)
- [安全模型与 7 条硬红线](docs/security.md)
- [原生命令行（CLI）与 AI Agent Skill 指南](docs/cli-and-agent-skill.md)
- [有状态 Cloudflare Worker 会话托管网关与 API Key 接入指南](docs/stateful-worker-api-key.md)
- [Web 无状态 HTTP 中继与 Cloudflare 部署指南](docs/web-relay-and-deployment.md)
- [高校适配与脱敏夹具指南](docs/school-adaptation.md)
- [参与贡献指南](CONTRIBUTING.md) · [安全漏洞披露政策](SECURITY.md)

---

## 免责声明与合理使用

1. CourseLens 是一款开源跨平台教务辅助工具，仅用于方便高校学生查看个人课表、成绩、考试安排及在合法合规前提下进行自主选课。
2. 本项目**不提供**任何中心化账号托管服务，不收集任何用户身份信息；所有请求均直接由客户端（或用户自行部署的无状态中继）发往用户指定的学校教务地址。
3. 使用选课或定时/捡漏任务时，请遵守所在高校的信息系统使用规定，合理设置轮询间隔，避免对学校教务服务器造成异常负载。
4. 本项目与任何高校或教务系统厂商均无官方从属或背书关系。

## 开源协议

基于 [MIT License](LICENSE) 开源。
