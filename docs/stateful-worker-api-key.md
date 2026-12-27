# 独立有状态 Cloudflare Worker 会话托管网关（API Key 认证）指南

除了项目根目录下面向纯前端跨域转发的**无状态中继**（[`relay/cloudflare_worker.js`](../relay/cloudflare_worker.js)），仓库在 [`workers/session_gateway/`](../workers/session_gateway/) 下提供了一个**完全独立的有状态 Cloudflare Worker 会话托管网关（`courselens-session-gateway`）**。

通过将其部署到你自己的 Cloudflare 账号（兼容 Cloudflare Workers Free Plan），教务系统的账号密码与登录会话 Cookie 将完全由你私有的 **Durable Object（SQLite 存储）** 在云端按需懒续期维护（无请求零后台唤醒）；**五端 Flutter App** 与 **原生 `courselens` CLI / AI Agent** 只需凭借高熵 `API Key` 即可查询课表、成绩、考试、培养方案、空教室及执行受控选退课，实现**客户端设备零教务密码、零原始 Cookie 落盘**。

---

## 1. 为什么独立于无状态 Web Relay？

| 维度 | 无状态 Web 中继（`relay/cloudflare_worker.js`） | 有状态会话托管网关（`workers/session_gateway/`） |
| --- | --- | --- |
| **设计定位** | 协助纯浏览器前端跨越 CORS 与多跳 `302 Set-Cookie` 限制 | 个人私有云端教务会话保险箱，供多设备 App 与 CLI / AI Agent 共享在线态 |
| **云端存储状态** | **完全无状态**（零 Durable Object / KV / D1） | **有状态**（Durable Object `PortalSessionVault` 持久化 Cookie Jar 与元数据） |
| **教务凭据位置** | 客户端本地内存或平台安全存储 | 仅存于你自己的 Cloudflare Worker Secrets（客户端只存 `API Key`） |
| **自动续期能力** | 由活跃客户端触发重登 | 默认**按需懒保活**（无请求零后台唤醒；有请求顺路刷新会话，遇到 HTTP `901`/`401`/`403`/登录页重定向时代次单飞锁自动重登 1 次；纯扫码门户可选开启 `alarm()`） |
| **配置文件** | 仓库根目录 [`wrangler.jsonc`](../wrangler.jsonc) | 独立配置 [`workers/session_gateway/wrangler.jsonc`](../workers/session_gateway/wrangler.jsonc) |

---

## 2. 架构与数据流

```mermaid
flowchart LR
  subgraph Clients["客户端（零教务密码 · 零原始 Cookie）"]
    App["五端 Flutter App\n设置 -> Worker API Key 托管"]
    CLI["原生 courselens CLI / AI Agent\nauth worker / COURSELENS_API_KEY"]
  end

  subgraph CF["用户自建 Cloudflare Worker (workers/session_gateway)"]
    Edge["Edge Entry (src/index.js)\nSHA-256 + timingSafeEqual API Key 鉴权"]
    DO["Durable Object: PortalSessionVault\nSQLite CookieJar · 代次单飞锁 · 按需懒保活"]
  end

  Portal["高校教务系统 / CAS\n(ZF / ZF_OLD / QZ / QZ_OLD)"]

  App -->|"HTTPS + Bearer API_KEY"| Edge
  CLI -->|"HTTPS + Bearer API_KEY"| Edge
  Edge --> DO
  DO -->|"逐跳同域白名单 + SSRF 护栏\nRSA / CAS / scode 按需自动登录续期"| Portal
```

核心安全保障（严格遵循 [`docs/security.md`](security.md) 7 条硬红线）：
1. **常量时间 API Key 校验**：边缘入口将请求头 `Authorization: Bearer <key>`（或 `X-CourseLens-Key`）与 `COURSELENS_API_KEY`（支持逗号分隔多把 Key 以便平滑轮换）统一做 `SHA-256` 摘要后执行 `crypto.subtle.timingSafeEqual`，彻底防御时序侧信道。
2. **Cookie 双向隔离**：客户端发往 `/v1/proxy` 的 `Cookie` 头与上游响应的 `Set-Cookie` 头均被严格剥离，原始教务 `JSESSIONID` 永不离开 Durable Object。
3. **严格同校主机白名单与 SSRF 阻断**：Worker 仅允许访问由 `PORTAL_URL` 与可选 `PORTAL_CAS_URL` 推导出的同可注册高校域名（精确识别 `.edu.cn` / `.ac.cn` 双标签后缀），并阻断环回、私网（RFC1918）、链路本地（`169.254.0.0/16` 元数据地址）与 IPv6 ULA。
4. **写操作超时禁重发（红线 #3）**：对正方选退课写接口或会话过期触发自动重登时，客户端 `WorkerSessionHttpEngine` 在 `POST` 超时后抛出 `RESULT_UNKNOWN` 交由只读已选名单核验，绝不盲目重复提交写请求。

---

## 3. 部署与配置步骤

### 3.1 本地开发与单元测试

```bash
# 安装 Wrangler 依赖（首次）
npm ci

# 运行有状态 Worker 离线全链路单元测试（Node >= 22.19.0，Wrangler 4.173+ 的启动最低版本）
npm run session-worker:test

# 复制本地开发环境变量模板并填入测试配置（已加入 .gitignore）
cp workers/session_gateway/.dev.vars.example workers/session_gateway/.dev.vars

# 启动本地有状态 Worker 开发实例（默认 http://127.0.0.1:8788）
npm run session-worker:dev
```

### 3.2 部署到你自己的 Cloudflare Workers

#### 方式 A：通过 Deploy to Cloudflare 按钮一键部署（推荐）

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens/tree/main/workers/session_gateway)

点击按钮后，Cloudflare 会基于子目录 [`workers/session_gateway/`](../workers/session_gateway/) 自动创建构建流水线并完成 SQLite Durable Object（`PortalSessionVault`）迁移，部署向导中的 4 项凭据会作为 **Cloudflare Encrypted Secrets** 加密保存（**绝不写入克隆后的 Git 仓库**）：
- `COURSELENS_API_KEY`：自定义高强度随机密钥（推荐本地运行 `openssl rand -hex 32` 生成；禁止使用弱示例值）。
- `PORTAL_URL`：学校教务系统根地址（如 `https://jwglxt.qust.edu.cn/jwglxt`）。
- `PORTAL_USERNAME`：学号 / 教务账号。
- `PORTAL_PASSWORD`：教务或统一认证密码（若学校仅支持扫码/动态码登录、只通过 App WebView 或 `courselens worker push-cookies` 动态注入 Cookie，请填写占位符 `COOKIE_ONLY`，网关会自动视为空密码而不触发账密重登）。

#### 方式 B：通过 Wrangler CLI 手动部署

1. 登录 Wrangler 并写入加密 Secrets（密钥仅保存在你的 Cloudflare 账号加密存储中，绝不写入代码库）：

```bash
# 1) 生成一把高强度随机 API Key（妥善保存，稍后填入 App 或 CLI）
openssl rand -hex 32

# 2) 配置 API Key（支持逗号分隔多把 Key，例如分别给手机 App 与桌面 CLI）
npx wrangler secret put COURSELENS_API_KEY --config workers/session_gateway/wrangler.jsonc

# 3) 配置高校教务系统根地址（例如青科大：https://jwglxt.qust.edu.cn/jwglxt）
npx wrangler secret put PORTAL_URL --config workers/session_gateway/wrangler.jsonc

# 4) 账号密码自动登录与续期（支持新正方 jwglxt RSA、CAS 统一认证、强智 scode）
npx wrangler secret put PORTAL_USERNAME --config workers/session_gateway/wrangler.jsonc
npx wrangler secret put PORTAL_PASSWORD --config workers/session_gateway/wrangler.jsonc

# （可选）若学校走独立 CAS 统一身份认证门户，额外配置 CAS 登录地址：
# npx wrangler secret put PORTAL_CAS_URL --config workers/session_gateway/wrangler.jsonc

# （可选）若学校强制扫码/动态码无法无人值守账密登录，可注入初始 Cookie 种子（若需后台定时保活可额外设置 KEEPALIVE_INTERVAL_SEC=900）：
# npx wrangler secret put PORTAL_COOKIES --config workers/session_gateway/wrangler.jsonc
```

2. 一键发布 Worker（自动完成 Free Plan 兼容的 SQLite Durable Object 迁移 `new_sqlite_classes: ["PortalSessionVault"]`）：

```bash
npm run session-worker:deploy
```

发布成功后，终端会输出你的专属 HTTPS 网关地址，例如：
`https://courselens-session.<your-subdomain>.workers.dev`

可随时探活验证（`/health` 不暴露任何账号或学校信息）：

```bash
curl -s https://courselens-session.<your-subdomain>.workers.dev/health
# {"ok":true,"service":"courselens-session-gateway","mode":"stateful-worker"}
```

### 3.3 环境变量与 Secrets 参考

| 变量名 | 必填 | 说明 |
| --- | :---: | --- |
| `COURSELENS_API_KEY`（或 `API_KEY`） | ✅ | 客户端鉴权密钥；支持逗号分隔多把密钥（如 `key_app,key_cli`）以按设备独立吊销 |
| `PORTAL_URL` | ✅ | 高校教务系统根地址（如 `https://jwglxt.qust.edu.cn/jwglxt`，裸域名可自动探测升级 `/jwglxt`） |
| `PORTAL_USERNAME` | 二选一 | 学号 / 教务账号（配合 `PORTAL_PASSWORD` 实现首次按需登录与过期自动重登） |
| `PORTAL_PASSWORD` | 二选一 | 教务或 CAS 登录密码（一键部署纯扫码门户时可填 `COOKIE_ONLY` 占位符） |
| `PORTAL_COOKIES` | 二选一 | 初始 Cookie 种子（支持 `k=v; k2=v2` 或 JSON 字典 `{"JSESSIONID":"..."}`，适合纯扫码门户） |
| `PORTAL_CAS_URL` | 可选 | 学校 CAS 统一身份认证入口（如 `https://sso.example.edu.cn/cas/login`） |
| `PORTAL_SYSTEM` | 可选 | 教务类型提示：`auto`（默认自动探测）、`ZF`、`ZF_OLD`、`QZ`、`QZ_OLD` |
| `GRAB_ENABLED` | 可选 | 云端无人值守抢课总开关（**默认 `"false"`**；关闭时拦截 `/v1/grab*` 与 `/v1/tasks/grab:*` 并跳过历史遗留抢课 Alarm，不影响手动 `/v1/selection`） |
| `SESSION_VERIFY_TTL_SEC` | 可选 | `GET /v1/session` 短时免重复探活窗口秒数（默认 `120`；可通过 `?probe=1` 单次强制探活，设为 `0` 则每次实时探活） |
| `KEEPALIVE_INTERVAL_SEC` | 可选 | 后台 Durable Object `alarm()` 定时探活间隔秒数（**默认 `0`，即纯按需懒保活，无请求时零后台唤醒**；仅纯扫码无密码 `PORTAL_COOKIES` 场景需要时可设为如 `900`） |
| `KEEPALIVE_MAX_IDLE_SEC` | 可选 | 当显式开启 `KEEPALIVE_INTERVAL_SEC > 0` 时，客户端静默超过该秒数后自动暂停后台 Alarm（默认 `86400` = 24 小时） |
| `PROXY_CACHE_ENABLED` | 可选 | 是否启用 `/v1/proxy` 只读教务查询双层缓存（DO 内存 + AES-256-GCM 加密 SQLite，默认 `true`；设为 `false` 可全局关闭；选课/退课/余量/登录/验证码永不缓存） |
| `CACHE_TTL_*_SEC` | 可选 | 按数据分类独立覆写代理缓存有效期（秒，设为 `0` 关闭该类缓存）：`CACHE_TTL_CATALOG_SEC`（默认 `1800`）、`CACHE_TTL_SCHEDULE_SEC`（`1800`）、`CACHE_TTL_GRADES_SEC`（`300`）、`CACHE_TTL_EXAMS_SEC`（`600`）、`CACHE_TTL_PROGRESS_SEC`（`3600`）、`CACHE_TTL_ENROLLED_SEC`（`600`）、`CACHE_TTL_CLASSROOMS_SEC`（`120`）、`CACHE_TTL_STATIC_SEC`（`86400`） |

---

## 4. 在五端 Flutter App 中使用（多网关保存 + 云端任务控制中心）

### 4.1 保存、管理与一键切换多个 Worker 网关 + API Key
1. 打开 CourseLens App，进入底部/侧边栏 **「设置」** 页；
2. 在 **「学校教务登录」** 卡片中切换协议分段至 **「Worker API Key 托管」**；
3. 填入可选的 **网关备注名称**（如 `青科大主网关`）、**有状态 Worker 网关地址**（如 `https://courselens-session-gateway.<your-subdomain>.workers.dev`）与 **Worker API Key**：
   - 点击 **「通过 API Key 连接并保存」**：自动在线核验会话并将网关元数据与加密密钥持久保存；
   - 点击 **「仅保存地址与密钥」**：离线预先保存网关地址与密钥（即使学校教务当前内网维护无法联网探活也不会丢失输入）。

持久化与多网关体验：
- **原生端（Android / iOS / macOS / Windows）**：多把 API Key 按网关 `id` 独立加密保存在系统安全存储（Keychain / Keystore / DPAPI）的 `dev.courselens.worker_keys` 独立保险箱中；`SharedPreferences` 仅保存网关地址、备注名与末尾 4 位脱敏尾号（如 `••••9f2a`）。**退出当前会话或切换演示模式不会误删已保存的网关密钥**，下次点击卡片上的 **「一键重连」** 即可免重复输入直接恢复（仅在点击网关右侧删除按钮或底部「清除所有本地数据」时销毁）。
- **Web 端可选记住网关密钥**：默认仅驻留当前标签页内存；勾选 **「在此浏览器记住 Worker 地址与可吊销 API Key」** 后可将网关地址与可随时在 Cloudflare 侧轮换吊销的 API Key 保存在当前浏览器（教务明文密码与原始 Cookie 在 Web 端永不落盘）。
- **扫码 / SSO 动态注入 Cookie**：对于强制企业微信扫码或复杂 CAS 动态码的高校，可在原生端 WebView 完成登录后点击 **「扫码 / SSO 注入 Cookie 到云端」**，一键将抓取到的教务 Cookie 经 AES-256-GCM 加密写入云端 Durable Object。

### 4.2 云端任务控制中心、任务列表与任务详情
连接有状态 Worker 后，设置页顶部自动展示 **「云端 Worker 控制中心」**，选课辅助页同步展示 **「云端无人值守抢课」** 卡片：
- **所有定时巡检任务默认关闭（零干扰按需懒保活）**：
  - `monitor:grades`（成绩变动定时巡检）、`monitor:exams`（考场安排定时巡检）、`monitor:schedule`（调停课与教室变动巡检，启用 WebCAL 时按需自动刷新日历快照）与 `session:keepalive`（纯 Cookie 门户主动心跳）均拥有**独立开关且默认 `OFF`**。
  - 当所有后台任务均为关闭状态时，Durable Object 调用 `deleteAlarm()` 保持**零后台唤醒、零额外请求**；日常查课表、查成绩等客户端请求的**按需懒保活机制（遇到会话过期代次单飞自动重登 1 次）完全独立运行，不受任何影响**。
- **云端任务列表与任务详情面板**：点击 **「查看云端任务列表」** 可查看全部抢课任务与定时巡检任务的状态、周期与下次唤醒时间；点击任一任务进入 **「任务详情」** 可查看累计运行次数、耗时、追踪项数、抢课各候选教学班状态（含 `NEEDS_CONFIRMATION` 只读核验态）、最近成绩/考场变动明细以及按时间倒序排列的执行日志，并支持手动触发单次执行或修改轮询周期。
- **云端无人值守抢课（默认关闭，需设置 Worker 环境变量 `GRAB_ENABLED="true"` 并在 App/CLI 构建时传入 `--dart-define=ENABLE_GRAB_COURSE=true`）**：在「选课辅助」页编排好候选志愿后点击 **「同步本地队列到云端」**，再经显式二次确认（红线 #2）点击 **「启动云端抢课」**，即使关闭手机或电脑，云端 Durable Object 也会按毫秒级 `alarm()` 自动轮询（常规抢课 / 蹲点定时开抢 / 捡漏模式），遇到 `POST` 超时自动转入 `NEEDS_CONFIRMATION` 只读核验（红线 #3），抢课成功或异常时通过多通道 Webhook（Bark / 飞书 / 钉钉 / 企业微信 / Telegram / 通用 JSON + HMAC-SHA256）推送通知。

---

## 5. 在原生 CLI 与 AI Agent 中使用

> [!CAUTION]
> 与 `--password` 相同，CLI **严禁在命令行参数中直接传入 `--api-key` 或 `--webhook-secret` / `--secret`**（会被立即以 `SECURITY_REFUSED` 拒绝，防止被 `ps aux` 或 `.zsh_history` 记录）。请使用交互隐藏输入、`--api-key-stdin`、`--api-key-env` 或环境变量。

### 5.1 保存、查看与切换多个 Worker 网关

```bash
# 1. 绑定并命名保存网关（macOS 自动存入 Keychain，Linux 存入 0600 session.json）
printf '%s\n' "$MY_WORKER_KEY" | courselens auth worker \
  --url https://courselens-session-gateway.<your-subdomain>.workers.dev \
  --name main --api-key-stdin

# 离线预先保存备用网关（跳过即时探活）
printf '%s\n' "$BACKUP_KEY" | courselens auth worker \
  --url https://backup-gateway.<your-subdomain>.workers.dev \
  --name backup --api-key-stdin --no-verify

# 2. 查看已保存网关列表（仅显示 ••••尾号，绝不输出明文 Key）、切换或移除
courselens auth worker --list
courselens auth worker --use backup --no-verify
courselens --worker main today            # 单次命令按已保存别名路由，自动复用对应 API Key
courselens auth logout --keep-workers     # 封口退出当前活跃会话，但保留已保存的网关列表
```

### 5.2 CLI 云端任务列表、抢课、Cookie 注入与 Webhook / 巡检控制

```bash
# 查看云端任务列表与单个任务详情（含指标、变动记录与执行日志）
courselens worker tasks list
courselens worker tasks show monitor:grades

# 按需独立开启/关闭成绩或考试定时巡检（默认全部关闭，关闭时零后台唤醒且不影响懒保活）
courselens worker tasks enable monitor:grades --interval 1800
courselens worker tasks disable monitor:grades
courselens worker monitor check --kind all

# 云端无人值守抢课（两步确认门禁：不加 --confirm 零写发包并以退出码 2 返回预检）
courselens worker grab add --course-id CS301 --class-id JXB01 --name "编译原理" --mode IMMEDIATE
courselens worker grab start              # 退出码 2：仅干跑预检
courselens worker grab start --confirm    # 显式确认后启动云端 Durable Object 轮询
courselens worker grab pause

# 动态推送 .har 或浏览器 Cookie 到云端 Durable Object（扫码/SSO 门户免重部署）
courselens worker push-cookies --url https://jwglxt.qust.edu.cn/jwglxt --har ~/Downloads/sso.har

# 配置多通道 Webhook 推送并发送测试通知
printf '%s\n' "$WEBHOOK_SECRET" | courselens worker webhook set \
  --url https://open.feishu.cn/open-apis/bot/v2/hook/xxx \
  --provider feishu --secret-stdin
courselens worker webhook test

# 管理云端只读 WebCAL (.ics) 日历订阅（独立可吊销 cl_cal_... 令牌，与主 API Key 隔离）
courselens worker calendar enable                       # 签发只读令牌并打印 all/classes/exams 三路 webcal:// 与 https:// 链接
courselens worker calendar sync --lead 15               # 同步脱敏课表与考试快照到云端（可选 --no-alarms / --no-exams）
courselens worker calendar status                       # 查看订阅状态、tokenHint、课表/考试与巡检合并计数、ETag
courselens worker calendar rotate                       # 轮换订阅令牌（旧链接立即 404）
courselens worker calendar disable                      # 吊销令牌并清空云端日历快照
```

### 5.3 零落盘环境变量模式（推荐容器 / 无状态自动化脚本）

```bash
export COURSELENS_WORKER_URL="https://courselens-session-gateway.<your-subdomain>.workers.dev"
export COURSELENS_API_KEY="your-secret-api-key"

courselens today
courselens worker tasks list --json
```

---

## 6. HTTP 接口契约速查

除 `GET /health`（及 `HEAD /health`）、`OPTIONS /*` 与凭独立只读订阅令牌鉴权的 `GET` / `HEAD /v1/calendar/:token.ics` 外，所有 `/v1/*` 控制与代理端点均要求请求头携带 `Authorization: Bearer <API_KEY>`（或 `X-CourseLens-Key: <API_KEY>`）：

| 方法与路径 | 说明 |
| --- | --- |
| `GET /health` | 公开探活，返回 `{"ok":true,"service":"courselens-session-gateway","mode":"stateful-worker"}` |
| `GET /v1/session[?offline=1\|probe=1]` | 确保云端教务会话在线（窗口内免重复探活，`?probe=1` 强制在线核验，失效时代次单飞自动重登），返回脱敏后的 `baseUrl`、`systemId`、`username`、`identity`、`keepaliveMode`（默认 `"lazy"`）；若已存储的 Cookie / Webhook 密文因 `API_KEY` 轮换、门户配置变更或存储损坏而无法解密，`unreadableVault.cookies` / `unreadableVault.webhook` 会给出 `reason` 与 `detectedAt`，原密文保留在 `v1:cookies:unreadable` / `v1:webhook:unreadable`（恢复原密钥后可人工找回；`DELETE /v1/session` / `DELETE /v1/webhook` 视为确认重置并清除） |
| `POST /v1/session/refresh` | 强制重新执行一次教务登录或探活并更新 Durable Object 中的 CookieJar |
| `POST /v1/session/cookies` | 动态注入扫码/CAS/SSO 抓取的 Cookie 并采用 `AES-256-GCM`（HKDF 派生自 `API_KEY`）加密持久化至 SQLite |
| `DELETE /v1/session` | 显式销毁云端 Durable Object 中缓存的教务 Cookie 会话并重新计算/清理后台 Alarm |
| `GET /v1/tasks` | 返回统一云端任务列表快照（抢课任务 + `monitor:grades` + `monitor:exams` + `monitor:schedule` + `session:keepalive`、懒保活就绪态与下次 Alarm 时间） |
| `GET /v1/tasks/:taskId` | 返回单个任务的完整详情、运行指标、候选志愿/最近变动记录与最新执行日志 |
| `PATCH /v1/tasks/:taskId` | 单独开启/关闭指定任务、调整轮询间隔 `intervalSec` 或重置巡检基线 `resetBaseline` |
| `POST /v1/tasks/:taskId/run` | 立即单次执行指定任务（若 `taskId` 为 `grab:<id>`，请求体必须显式包含 `{"confirmed":true}`） |
| `DELETE /v1/tasks/:taskId` | 删除指定的云端抢课任务 `grab:<id>` |
| `GET /v1/grab` · `PUT /v1/grab/queue` · `DELETE /v1/grab` | 查看、替换或清空云端无人值守抢课队列 |
| `POST /v1/grab/start` · `POST /v1/grab/pause` · `POST /v1/grab/step` | 启动、暂停或单拍步进云端抢课引擎（`start` 与 `step` 强制校验 `{"confirmed":true}`） |
| `GET /v1/webhook` · `PUT /v1/webhook` · `POST /v1/webhook/test` · `DELETE /v1/webhook` | 查看（自动脱敏 URL 且不回传密钥）、加密保存、测试发送或清除多通道 Webhook 配置 |
| `GET /v1/monitor` · `PATCH /v1/monitor` · `POST /v1/monitor/check` | 查看、独立开关配置（默认 `enabled: false`）或立即执行一次成绩/考试变动巡检 |
| `POST /v1/proxy` | 转发已知只读教务查询，按会话隔离缓存。会话过期时可重登并重放查询，`bypassCache` 可穿透缓存 |
| `POST /v1/selection` | 转发显式确认的正方选课或退课 POST。请求须包含 `confirmed: true`。无法确认写入结果时返回 `RESULT_UNKNOWN`，由调用方查验已选名单 |
| `GET /v1/cache` · `DELETE /v1/cache[?category=...]` | 查看代理缓存命中统计与各数据分类活跃条目数（不含业务正文），或清空全量/指定分类代理缓存 |
| `GET /v1/calendar/config` | 查看云端 WebCAL 日历订阅状态、脱敏 `tokenHint`、快照更新时间、课表/考试条目数、云端考试巡检合并数（`mergedMonitorExamCount`）、日历名、`termId` 与当前 `etag`（不回传明文令牌） |
| `POST /v1/calendar/token/rotate` | 启用或轮换高熵只读订阅令牌（`cl_cal_<64hex>`，云端仅存 SHA-256 摘要并做常量时间校验），返回一次性明文 `token`、`tokenHint` 及 `all`/`classes`/`exams` 三路 `https://` 与 `webcal://` 订阅链接 |
| `PUT /v1/calendar/snapshot` | 上传符合 Schema v1（`CalendarSyncPayload`）的脱敏课表与考试快照（严禁任何学号/密码/Cookie/API Key 等 PII 字段，校验失败返回 `400 VALIDATION_FAILED`），返回条目计数、`updatedAt` 与新 `etag` |
| `DELETE /v1/calendar` | 吊销当前 WebCAL 订阅令牌并删除云端日历快照（旧链接立即返回 `404`，不影响主 `API_KEY` 与教务会话） |
| `GET` / `HEAD /v1/calendar/:token.ics[?include=all\|classes\|exams&alarms=1\|0&lead=0..120]` | **公开只读 WebCAL 订阅端点**（仅凭 `:token` 鉴权，零教务上游请求、零 Durable Object Alarm 唤醒）：动态渲染 RFC 5545 `.ics`（自动合并 `monitor:exams` 最新考场变动、支持 `VALARM` 提醒与 `ETag` / `If-None-Match` -> `304 Not Modified`） |
