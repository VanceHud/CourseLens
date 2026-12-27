# 安全模型与 7 条硬红线

CourseLens 的设计目标之一，是在不引入第三方中心化后台存储用户账号的前提下，保证五端客户端在身份凭据、网络边界与教务写操作上的可验证安全性。

下面列出本项目强制执行的 **7 条安全与正确性硬红线**，其中绝大多数均由自动化单元测试与打包环境内置自检（[`SelfTestRunner`](../lib/ui/state/self_test_runner.dart)）持续守护。

## 红线总览

### 1. 安全存储不可用时快速失败，绝不静默降级明文
- **实现**：[`PlatformSecureStore`](../lib/data/storage/secure_store_adapter.dart) 封装系统级安全存储（iOS/macOS Keychain、Android EncryptedSharedPreferences/Keystore、Windows DPAPI）。当底层抛出 `PlatformException` 或存储损坏时，统一转为 `SecureStoreException`，由 [`AcademicClient`](../lib/core/academic_client.dart) 映射为 `AcademicStatus.STORAGE_UNAVAILABLE` 抛出，绝不回退写入 `SharedPreferences` 明文。
- **Web 端策略**：`createPlatformSecureStore()` 在 Web 下显式返回 [`InMemorySecureStore`](../lib/core/port/storage.dart)，凭据与 Cookie 仅驻留当前标签页内存，绝不写入 `localStorage` / `sessionStorage`。
- **验证**：`SelfTestRunner` 第 21 步 & `test/core/net_test.dart`。

### 2. 选课 / 退课写操作未获显式确认前零网络发包
- **实现**：[`ZhengfangSelection`](../lib/core/selection/zhengfang_selection.dart) 的 `select(...)` 与 `drop(...)` 要求显式传入 `confirmed: true`。只要 `confirmed != true`，方法在任何网络调用前即直接返回 `AcademicStatus.VALIDATION_FAILED`。
- **UI 护栏**：实连模式下，单次选/退课（[`AppleCoursesScreen`](../lib/ui/apple/apple_courses_screen.dart)）以及启动抢课单拍/轮询（[`GrabScreen`](../lib/ui/grab/grab_screen.dart)，需开启 `ENABLE_GRAB_COURSE=true`）均会弹出二次确认对话框。AI 教务助手的写操作工具（`propose_*`）同样只产出待确认动作卡片，绝不自动发起写请求。
- **验证**：`SelfTestRunner` 第 22 步 & `test/core/login_study_selection_test.dart`。

### 3. 超时 `RESULT_UNKNOWN` 严禁自动重发写包
- **实现**：当 `POST` 请求已发出但遭遇超时或连接中断时，[`IoHttpEngine`](../lib/data/http/io_http_engine.dart) 与 [`RelayHttpEngine`](../lib/data/http/relay_http_engine.dart) 将异常标记为 `AcademicStatus.RESULT_UNKNOWN`。
- **状态机行为**：[`GrabEngine`](../lib/core/grab/grab_engine.dart) 收到 `RESULT_UNKNOWN` 后，将候选教学班置为 `GrabOutcome.NEEDS_CONFIRMATION`，后续时钟节拍**只发出只读查验指令 `GrabConfirmResult`** 查询已选名单核实结果，绝不再发出 `GrabSubmit`（若连续核实失败达上限则触发熔断停机）。
- **验证**：`SelfTestRunner` 第 23 步 & [`test/core/grab_schedule_test.dart`](../test/core/grab_schedule_test.dart)。

### 4. 逐跳主机白名单与浏览器导航护栏
- **HostPolicy 五条纪律（[`lib/core/net/host_policy.dart`](../lib/core/net/host_policy.dart)）**：
  1. 仅允许 `http` / `https` 协议（拦截 `javascript:`、`file:`、`data:` 等）；
  2. 拒绝包含 `userinfo` 的钓鱼 URL（如 `https://jw.example.edu.cn@evil.com/`）；
  3. 开启 `requireSecure` 时严禁任何明文 `http` 降级；
  4. 端口必须精确匹配；
  5. 主机名必须完全相等，不做隐式通配。
- **逐跳手动重定向**：`IoHttpEngine`、[`CourseLensRelayServer`](../tools/relay_server.dart) 与 [`relay/cloudflare_worker.js`](../relay/cloudflare_worker.js) 均禁用自动跟随重定向，在每一跳发包前再次执行 `HostPolicy.isAllowed` 校验；发现跳出白名单的 3xx 立即中止并标记 `X-CourseLens-Blocked-Redirect`。
- **反代同主机兼容**：针对高校常见的“Nginx TLS 入口 + Tomcat 80 后端未配 `proxy_redirect`”导致的同主机 `https://host -> 302 http://host` 重定向，四端引擎与 `WebSessionNavigationGuard` 均仅在“源为默认 HTTPS 443 + 目标为**同一主机**默认 HTTP 80 + 无 `userinfo`”时自动升级回 `https://`，跨域明文跳转依然严格拦截。
- **内嵌浏览器机构域识别（[`WebSessionNavigationGuard`](../lib/data/webview/web_session_bridge_io.dart)）**：对高校 SSO 常见的多子域跳转（如 `sso.qust.edu.cn` 与 `jwglxt.qust.edu.cn`），内嵌浏览器内置公共后缀表（正确识别 `.edu.cn` 等双标签公共后缀），仅放行同可注册机构域（如 `*.qust.edu.cn`），严防将 `*.edu.cn` 误放行给其他高校或钓鱼域。
- **验证**：`SelfTestRunner` 第 6–7 步、[`test/data/relay_server_test.dart`](../test/data/relay_server_test.dart)。

### 5. 会话退役封口，杜绝迟到响应写穿透
- **实现**：切换账号、重新登录或退出时，[`SessionStore`](../lib/core/session/session.dart) 会对旧 [`AccountSession`](../lib/core/session/session.dart) 调用 `retire()`，递增 `epoch` 世代号并调用 `CookieJar.retire()`。已退役的 `CookieJar` 永久拒收任何在途迟到 HTTP 响应的 `Set-Cookie` 写入，且 `requireActive()` 立即抛出 `SessionCancelledException`。
- **验证**：`SelfTestRunner` 第 8 步 & [`test/core/net_test.dart`](../test/core/net_test.dart)。

### 6. `lib/core/` 纯 Dart 架构纯度守卫
- **实现**：[`test/widget_test.dart`](../test/widget_test.dart) 自动扫描 `lib/core/` 下全部 `.dart` 文件，禁止出现 `package:flutter/`、`dart:io`、`dart:html` 与 `dart:js_interop`。
- **意义**：保证核心加密、解析、协议与状态机可以在 VM、Wasm 与独立 CLI 中复用并快速单测。

### 7. 传输安全默认与平台权限诚实边界
- **原生 WebView** 使用 HTTPS，iOS/macOS 采用默认 ATS，Android WebView 禁止明文流量和混合内容。Android 资源拦截单独检查 POST 的初始目标，要求命中显式白名单。Android 资源回调只覆盖重定向前的地址，页面导航另有导航回调与载入校验。
- **中继出站保护** 本地中继禁用环境代理，以校验后的公网 IP 建立连接，并保留原主机用于 TLS。Cloudflare 中继要求配置服务端 `ALLOWED_HOSTS`。跨来源重定向会丢弃首跳原始 Cookie 和 Authorization，并拦截会保留 POST 请求体的重定向。
- **凭据桥接** `/cli-auth` 使用服务端配置的 HTTPS 教务与 CAS 入口。CLI 导入命令通过标准输入接收 Cookie，macOS CLI 在进程内调用 Keychain API。Worker 环境密钥绑定到配对的 `COURSELENS_WORKER_URL`。

## Web 无状态转发网关的隐私边界

- **零持久化**：无论本地 `tools/relay_server.dart` 还是 `relay/cloudflare_worker.js`，均不绑定 KV / D1 / R2 / 数据库，也不向磁盘或日志输出请求体、`Cookie` 或 `Set-Cookie`。
- **透明可控**：推荐用户使用本机 `dart run tools/relay_server.dart` 或将 `relay/cloudflare_worker.js` 部署到**自己的** Cloudflare 账号下（详见 [`docs/web-relay-and-deployment.md`](web-relay-and-deployment.md)），确保教务凭据只流经自己完全掌控的基础设施。
