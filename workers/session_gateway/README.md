# CourseLens 有状态会话网关（`courselens-session-gateway`）

[![Deploy to Cloudflare](https://deploy.workers.cloudflare.com/button)](https://deploy.workers.cloudflare.com/?url=https://github.com/VanceHud/CourseLens/tree/main/workers/session_gateway)

部署在你个人 Cloudflare 账号下的独立有状态会话网关（基于 Cloudflare Workers + SQLite Durable Objects，兼容 Workers Free Plan）：
- **零客户端凭据落盘**：五端 Flutter App（「设置 -> Worker API Key 托管」）与原生 `courselens` CLI / AI Agent 仅通过高熵 `Bearer API Key` 访问网关，本地设备零教务密码、零原始 Cookie。
- **默认按需懒保活**：平时零后台唤醒（不额外消耗请求额度），客户端请求遇到会话过期时由 Durable Object 代次单飞锁自动重登并重放。
- **云端任务中心**：支持默认关闭的成绩/考试/课表变动定时巡检、扫码/SSO 动态 Cookie 注入（AES-256-GCM 静态加密存储）、只读 WebCAL (`.ics`) 日历订阅、默认关闭（需显式设 `GRAB_ENABLED=true`）且带二次确认门禁的云端无人值守抢课，以及多通道 Webhook 通知。

## 一键部署填写说明

点击上方 **Deploy to Cloudflare** 按钮后，在 Cloudflare 部署向导中填入以下 4 项加密 Secrets（仅存储在你的 Cloudflare 加密密钥库，**绝不会明文写入克隆后的 Git 仓库**）：

1. **`COURSELENS_API_KEY`**：自定义的网关访问密钥（推荐在本地执行 `openssl rand -hex 32` 生成 64 位随机十六进制串；切勿使用示例弱口令）。
2. **`PORTAL_URL`**：学校教务系统根地址（如 `https://jwglxt.qust.edu.cn/jwglxt`）。
3. **`PORTAL_USERNAME`**：学号 / 教务账号。
4. **`PORTAL_PASSWORD`**：教务或统一认证密码；若学校仅支持扫码/动态码登录、只通过 App WebView 或 `courselens worker push-cookies` 注入 Cookie，请填写 `COOKIE_ONLY`。

部署完成后，复制生成的 `https://courselens-session.<你的子域>.workers.dev` 地址：

```bash
# 探活验证
curl -s https://courselens-session.<你的子域>.workers.dev/health

# 在 CLI 中绑定保存
courselens auth worker --url https://courselens-session.<你的子域>.workers.dev --name main
```

完整架构、手工 Wrangler CLI 部署与 API 契约详见 [`../../docs/stateful-worker-api-key.md`](../../docs/stateful-worker-api-key.md)。


## 查询与选退课

`/v1/proxy` 接收已支持的只读查询。`/v1/selection` 接收带 `confirmed: true` 的正方选退课请求。请同步更新 Worker、App 与 CLI。重新上报会话 Cookie 会隔离旧缓存并暂停正在运行的抢课。
