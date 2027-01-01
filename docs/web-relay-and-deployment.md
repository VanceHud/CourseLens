# Web 无状态 HTTP 中继与 Cloudflare 部署指南

## 为什么 Web 端需要无状态 HTTP 中继？

现代浏览器的**同源策略（CORS）**与 **Fetch 规范**会对纯前端网页施加两项硬性限制：

1. 高校教务站点通常不返回允许第三方网页读取的 `Access-Control-Allow-Origin` 响应头；
2. 浏览器禁止前端 JavaScript 读取响应中的 `Set-Cookie`（尤其是 `HttpOnly` 会话 Cookie）以及跨源 `302 Location` 中间跳详情。

因此，CourseLens 在 **Web (Wasm / JS)** 端采用 **「前端内存会话 + 自控无状态 HTTP 中继」** 架构：

- **演示模式（Demo）**：直接读取内置静态夹具，**无需启动或配置中继**；
- **真实教务连接**：由 [`RelayHttpEngine`](../lib/data/http/relay_http_engine.dart) 将单次 HTTP 请求序列化后发送至你自控的中继端点 `POST /v1/forward`，中继仅作为无状态网络通道转发请求，并将状态码、最终 URL、响应体（Base64）以及完整多跳 `hopCookies` 原样带回给浏览器内存中的 [`CookieJar`](../lib/core/net/cookie_jar.dart)。

> [!IMPORTANT]
> 中继网关**不保存、不缓存、不打印**任何账号密码与 Cookie。为最大化隐私控制，请使用本地中继或将中继部署在你自己的服务器 / Cloudflare 账号中。

---

## 中继 HTTP 协议契约

两套官方中继实现（[`tools/relay_server.dart`](../tools/relay_server.dart) 与 [`relay/cloudflare_worker.js`](../relay/cloudflare_worker.js)）严格遵循完全相同的路由契约：

| 路由 | 方法 | 说明 |
| --- | --- | --- |
| `/health` | `GET` / `HEAD` / `OPTIONS` | 健康检查，返回 `{"ok":true,"service":"courselens-relay"}` 与 CORS 头 |
| `/cli-auth`（及 `/cli-auth/`） | `GET` / `HEAD` | 无状态网页凭据桥接页（`GET /cli-auth[?relay=1]`，教务与 CAS 地址由中继环境变量 `CLI_AUTH_PORTAL_URL` / `CLI_AUTH_CAS_URL` 配置），供原生 CLI 与密码保险箱类 AI Agent 在纯浏览器内存中登录并提取 `HttpOnly` 会话 Cookie |
| `/v1/forward` | `POST` / `OPTIONS` | 接收 `{ method, url, headers, bodyBase64, followRedirects, allowedHosts, requireSecure }` 并逐跳转发 |
| 其它 `GET`/`HEAD`（非 `/v1/*`、非 `/cli-auth`） | `GET` / `HEAD` | 仅 Cloudflare Worker 统一托管模式生效：当绑定了 `env.ASSETS` 时回退提供 Flutter Web 静态资源；独立中继模式返回 `404` |

中继核心安全机制：
- 仅允许 `GET` / `POST`；
- 校验 `allowedHosts` 与 `requireSecure`；
- 最多追踪 `12` 次重定向，超出返回 `502`；
- 阻断 SSRF 内网/环回/保留地址；
- 跳出白名单的重定向不继续追踪，在响应头追加 `X-CourseLens-Blocked-Redirect` 并交由前端 `HostGuardedHttpEngine` 抛出 `UNTRUSTED_URL`。

### `/cli-auth` 无状态网页凭据桥接与响应安全头

由于高校教务门户普遍将 `JSESSIONID` 设为 `HttpOnly`，常规网页脚本无法直接读取导出 Cookie。`tools/relay_server.dart`（如 `http://127.0.0.1:8787/cli-auth`）与 `relay/cloudflare_worker.js`（如 `<your-relay-origin>/cli-auth`）统一在 `GET` / `HEAD` `/cli-auth`（及 `/cli-auth/`）提供零存储网页凭据桥接页，在浏览器纯内存中执行 `BigInt` RSA PKCS#1 v1.5 / CAS / 强智 `scode` 登录协议，通过同源 `POST /v1/forward` 返回的 `hopCookies` 捕获会话并输出至 `#cli-cookie-json` 与 `#cli-import-cmd`。

在本地中继进程环境中设置 `CLI_AUTH_PORTAL_URL` 和可选的 `CLI_AUTH_CAS_URL`。桥接页只对这些 HTTPS 地址开放密码表单。`?relay=1` 可在生成的导入命令中附带中继地址。手动导入时先运行命令，再将 Cookie JSON 粘贴到隐藏输入提示。

页面唯一源文件为 [`relay/cli_auth.html`](../relay/cli_auth.html)；修改后执行 `npm run cli-auth:gen` 重新生成两端常量（`relay/cli_auth_html.js` 与 `tools/cli_auth_html.g.dart`，请勿手改），CI 通过 `npm run cli-auth:check` 校验生成文件未过期。

`/cli-auth` 响应强制附带以下安全响应头：
- `Content-Type: text/html; charset=utf-8`
- `Cache-Control: no-store`（禁止浏览器与中间代理落盘缓存）
- `Referrer-Policy: no-referrer`（阻断桥接页来源地址外泄）
- `X-Frame-Options: DENY`（防点击劫持）
- `Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'`

其中 `connect-src 'self'` 将前端网络请求严格锁死在当前中继同源（`POST /v1/forward`），`form-action 'none'` 彻底禁止原生 HTML 表单默认提交；页面内部**零 `localStorage`、`sessionStorage`、`indexedDB` 与 `document.cookie` 调用**，站点参数控件（`#portal-url`、`#portal-system`、`#cas-url`、`#include-relay`）置于 `#login-form`（`<form id="login-form">`）外部并声明 `autocomplete="off"`，`#login-form` 仅含 `#username`、`#password`、`#login-submit` 且在点击提交瞬间立即清空 `#password.value = ''`，认证完成后将状态置为 `#auth-status[data-state="authenticated"]` 并输出 `#cli-cookie-json` 与 `#cli-import-cmd`。配合 `courselens auth import-cookie` 与密码保险箱类 AI Agent 的完整选择器契约请参见 [`docs/cli-and-agent-skill.md`](cli-and-agent-skill.md)。

---

## 方式一：本地运行 Dart 无状态中继（推荐开发与本机使用）

适用于本地运行 `flutter run -d chrome` 或本地静态预览 Web 构建。

### 直接运行

```bash
# 默认监听 http://127.0.0.1:8787，CORS 默认为 *
dart run tools/relay_server.dart --port=8787

# 如需限制允许的网页源
dart run tools/relay_server.dart --port=8787 --cors=http://localhost:8080
```

### 编译为独立原生可执行文件（无需目标机器安装 Dart SDK）

```bash
dart compile exe tools/relay_server.dart -o build/courselens_relay
./build/courselens_relay --port=8787
```

启动后，在应用 **「设置 -> Web 无状态转发网关 (Stateless Relay)」** 中确认地址为 `http://127.0.0.1:8787`（本地环回运行时默认即为此值），点击 **「测试中继连通性」** 验证返回绿色「转发网关在线」。

---

## 方式二：部署到自己的 Cloudflare Workers（一键部署 / GitHub 自动更新 / 手动部署）

仓库根目录提供了开箱即用的 Cloudflare Workers 配置 [`wrangler.jsonc`](../wrangler.jsonc)、[`package.json`](../package.json)、Worker 脚本 [`relay/cloudflare_worker.js`](../relay/cloudflare_worker.js)、自动化构建脚本 [`tools/cf_workers_build.sh`](../tools/cf_workers_build.sh) 与环境变量合并发布脚本 [`tools/cf_deploy.mjs`](../tools/cf_deploy.mjs)。

### 模式 A：同源一体托管（Flutter Web Wasm/JS + 中继同域名）

推荐使用统一 Worker + Static Assets 模式部署，优点是：
- 前端页面与 `/v1/forward` 处于同一源（Same-Origin），应用加载后 [`PreferencesStore.resolveDefaultRelayUrl`](../lib/data/storage/preferences_store.dart) 会自动推导当前页面 `origin` 作为中继地址，用户打开网页即可使用，无需手动填写中继 URL；
- 静态资源与 Worker 同体部署，`run_worker_first: ["/health", "/cli-auth", "/cli-auth/", "/v1/*"]` 保证健康探针、无状态 `/cli-auth` 网页凭据桥接页与 `/v1/forward` 转发路由优先走 Worker，其余路由由 `env.ASSETS`（SPA fallback）托管 Flutter Web，并通过 `"keep_vars": true` 保留你在 Cloudflare 后台设置的运行时环境变量。

#### 路径 1：一键部署（Deploy to Cloudflare）

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens)

点击上方按钮后，Cloudflare 会自动引导你连接 GitHub、Fork 仓库并创建启用 **Workers Builds** 的 Worker，按顺序执行 `npm run build` 与 `npm run deploy`。
- 若环境未预装 Flutter（Cloudflare Workers Builds 默认 Ubuntu 24.04 x86_64 容器），[`tools/cf_workers_build.sh`](../tools/cf_workers_build.sh) 会自动按 `FLUTTER_VERSION`（默认 `3.50.4`，含上游多线程 Skwasm FreeType 竞态修复 `flutter/flutter#193695`）拉取官方 Linux x86_64 Flutter SDK，执行 `flutter build web --wasm --release --no-web-resources-cdn`，并调用 [`tools/optimize_web_build.mjs`](../tools/optimize_web_build.mjs) 裁剪未使用的 `Lucide100`–`Lucide600` 可变字重字体与无用移动端插件资源、复制 [`web/_headers`](../web/_headers)（启用 `COOP: same-origin` / `COEP: credentialless` 以激活多线程 Skwasm），同时维护 `build/web/.assetsignore` 过滤 `.DS_Store`、`.last_build_id`、`*.symbols` 与 `*.map`。

#### 路径 2：在现有 Worker 绑定 GitHub 自动更新 + 后台环境变量（Workers Builds）

适用于已经在 Cloudflare 创建过 Worker（默认 Worker 名称与 `wrangler.jsonc` 中的 `name` 一致，即 `courselens`），希望 push 到 GitHub 时自动重新编译 Flutter Web 并部署，且所有域名、开关与配置全部在 Cloudflare 后台管理：

1. 打开 **Cloudflare Dashboard -> Compute (Workers) -> Workers & Pages** -> 选择你的 Worker（如 `courselens`）-> **Settings -> Build**：
   - 连接你的 GitHub 仓库（如 `VanceHud/CourseLens` 或你自己的 Fork）及生产分支（如 `main`）；
   - **Build command**：`npm run build`
   - **Deploy command**：`npm run deploy`
2. 按需在 **Settings -> Build -> Variables and secrets**（构建期环境变量，`npm run build` 与 `npm run deploy` 均可读取）中配置：

   | 构建变量 | 必填 | 默认值 | 说明 |
   | --- | --- | --- | --- |
   | `CLOUDFLARE_DOMAINS` | 否 | 未设置 | 逗号分隔的自定义域名（如 `course.your-domain.com`）。设置后 `tools/cf_deploy.mjs` 会自动注入 `custom_domain: true` 路由；若同时未设置 `CLOUDFLARE_WORKERS_DEV`，会自动关闭 `*.workers.dev`。 |
   | `CLOUDFLARE_WORKERS_DEV` | 否 | 随 `CLOUDFLARE_DOMAINS` | 设为 `"false"` 或 `"true"`，显式控制是否保留 `*.workers.dev` 子域。若你更习惯在 Dashboard **Domains & Routes** 手动绑定自定义域名（或自动生成的 Build Token 没有 Zone DNS 编辑权限），可**不填 `CLOUDFLARE_DOMAINS`**，仅设置 `CLOUDFLARE_WORKERS_DEV=false`。 |
   | `CLOUDFLARE_WORKER_NAME` | 否 | `courselens` | 覆盖 `wrangler.jsonc` 中的 `name`（若你在后台使用了其他 Worker 名称，需改为与后台 Worker 同名，或保持同名 `courselens`）。 |
   | `CLOUDFLARE_ACCOUNT_ID` | 否 | 自动注入 | 在 Workers Builds 中 Cloudflare 会自动注入所属账号，一般无需手动配置。 |
   | `FLUTTER_VERSION` / `FLUTTER_CHANNEL` | 否 | `3.50.4` / `stable` | 自定义 Web 构建容器拉取的 Flutter SDK 版本与分支（CI 的 `analyze-and-test` 与四端原生构建同样使用 `3.50.4`）。 |

3. 在 **Settings -> Variables and secrets**（运行时环境变量，受 `wrangler.jsonc` 的 `"keep_vars": true` 保护，自动部署不会清空）中配置：
   - `ALLOWED_HOSTS` 填写逗号分隔的教务与 SSO 来源，例如 `https://jwglxt.example.edu.cn,https://sso.example.edu.cn`。未配置时 `/v1/forward` 返回 `503`。
   - `CLI_AUTH_PORTAL_URL` 和可选的 `CLI_AUTH_CAS_URL` 指定桥接页的 HTTPS 入口。两者均须符合 `ALLOWED_HOSTS`。
   - `CORS_ORIGIN` 默认仅允许中继自身同源；前端与中继分开部署时填写前端来源（支持逗号分隔多来源）。若同时在该中继上使用 `/cli-auth` 桥接页，必须把中继自身来源也一并列入（例如 `https://app.your-domain.com,https://relay.your-domain.com`），因为桥接页向 `/v1/forward` 发起的 `POST` 请求会携带中继来源的 `Origin` 头。
   - 仓库的 Wrangler 配置启用了 `RELAY_RATE_LIMIT`，每个 Cloudflare 位置按请求来源 IP 每分钟限制 120 次。需要限制中继使用者时，可在自建域名上另设访问控制。

#### 路径 3：本地手动构建与 Wrangler 发布

```bash
# 1. 安装 Wrangler 依赖（首次）
npm ci

# 2. 构建 Flutter Web（复用本机已安装的 flutter；不联网重新下载 SDK）
npm run build

# 3. 登录 Cloudflare（首次）
npx wrangler login
```

配置覆盖参数（任选一种，均不修改受控的 `wrangler.jsonc`）：
- **方式 1（环境变量）：**
  ```bash
  export CLOUDFLARE_DOMAINS="course.your-domain.com"   # 可选；留空则保留 workers.dev
  # export CLOUDFLARE_WORKERS_DEV="false"            # 可选；手动绑定域名时仅关闭 workers.dev
  # export CLOUDFLARE_WORKER_NAME="courselens"       # 可选
  # export CLOUDFLARE_ACCOUNT_ID="你的_account_id"   # 多账号时可选
  ```
- **方式 2（本地覆盖文件，已在 `.gitignore` 中忽略）：**
  创建 `wrangler.local.jsonc` 写入个人覆盖字段（如 `account_id`、`routes`、`workers_dev`），`tools/cf_deploy.mjs` 会将其与 `wrangler.jsonc` 合并为临时 `.wrangler.deploy.json` 并在退出时自动清理：
  ```jsonc
  {
    "routes": [{ "pattern": "course.your-domain.com", "custom_domain": true }],
    "workers_dev": false
  }
  ```

校验并发布：
```bash
npm run deploy -- --dry-run   # 预检产物与绑定配置
npm run deploy                # 正式发布
```

### 模式 B：仅部署独立 Cloudflare Worker 中继（无静态资源）

若你的前端已托管在 GitHub Pages / Vercel / Cloudflare Pages 等静态平台，也可只将 [`relay/cloudflare_worker.js`](../relay/cloudflare_worker.js) 作为独立 Worker 发布（须配置 `ALLOWED_HOSTS`，并在 Worker 运行时环境变量中将 `CORS_ORIGIN` 设为前端来源；若同时在该中继上使用 `/cli-auth` 桥接页，需以逗号分隔一并列入中继自身来源，例如 `https://app.your-domain.com,https://courselens-relay.<subdomain>.workers.dev`），随后在网页端 **「设置 -> Web 无状态转发网关」** 中填入你的 Worker 地址（如 `https://courselens-relay.<subdomain>.workers.dev`）并保存：

```bash
npx wrangler deploy relay/cloudflare_worker.js --name courselens-relay
```

---

## 校园内网教务特别提示

> [!WARNING]
> 若你学校的教务系统**仅限校园网 / 校内 VPN 访问**（外网不可达），部署在公网的 Cloudflare Worker 将无法连接到校内教务服务器。
> 在这种情况下，请：
> - 使用 **Android / iOS / macOS / Windows 原生客户端**（在校园网或校内 VPN 下直连学校内网）；或
> - 在连接了校园网/VPN 的本机运行 `dart run tools/relay_server.dart` 配合 Web 端使用。
