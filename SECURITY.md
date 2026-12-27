# 安全政策（Security Policy）

CourseLens 涉及高校教务账号口令、会话 Cookie、本地安全存储与无状态 HTTP 转发网关，因此我们将安全性视作最高优先级。

## 支持的版本

当前仅对 `main` 分支最新代码提供安全修复。

## 报告安全漏洞

**请勿通过公开 GitHub Issue 报告安全漏洞。**

如果你发现了潜在的安全隐患，请使用以下任一私密渠道报告：

1. **GitHub Security Advisories（推荐）**：在仓库首页点击 **Security -> Advisories -> Report a vulnerability** 提交私密漏洞报告。
2. 请在报告中尽可能包含：
   - 漏洞类型与影响范围（例如 SSRF 绕过、域名白名单绕过、WebView 导航逃逸、明文凭据落盘、未确认选课发包等）；
   - 受影响的文件路径与触发条件；
   - 最小化复现步骤或 PoC（请勿附带任何真实学号、真实口令或有效会话 Cookie）。

我们通常会在 **72 小时内** 确认收到报告，并在评估后给出修复计划。

## 安全范围说明

以下类别的问题属于本项目的核心安全边界（详见 [`docs/security.md`](docs/security.md)）：

- `tools/relay_server.dart` 或 `relay/cloudflare_worker.js` 中的 SSRF 防护绕过（访问环回、RFC1918 私网、链路本地、CGNAT、IPv6 ULA 等地址）；
- `HostPolicy`、`GuardedHttpEngine`、`HostGuardedHttpEngine` 或 `WebSessionNavigationGuard` 的域名白名单/HTTPS 降级/伪造 `userinfo` 校验绕过；
- 原生端安全存储降级为明文落盘，或 Web 端将口令/Cookie 写入 `localStorage` / `sessionStorage` / `IndexedDB`；
- 选课/退课写操作在 `confirmed != true` 时发包，或 `RESULT_UNKNOWN` 后自动重发写包；
- `CookieJar.retire()` 后仍允许迟到响应写入旧会话。

## 不在范围之内

- 高校教务系统自身服务端的安全漏洞：请直接向对应高校信息化主管部门或 CNVD/EDU-SRC 报告，勿在本仓库公开细节。
