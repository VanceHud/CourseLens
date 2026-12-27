# 参与贡献 CourseLens

欢迎向 CourseLens 提交 Issue、高校适配模板、解析修复或功能改进！在提交代码前，请花几分钟阅读以下规范。

## 开发环境准备

- **Flutter SDK**: `>= 3.41.0`（仓库 CI 固定使用 `3.41.9`，参见 [`.github/workflows/build-all-platforms.yml`](.github/workflows/build-all-platforms.yml)）
- **Dart SDK**: `^3.11.0`
- **Node.js**（可选，用于运行 Cloudflare Worker 单元测试与 Web 打包脚本）: `>= 22.19.0`（Wrangler 4.173+ 的启动最低版本）

```bash
flutter pub get
dart analyze --fatal-infos
flutter test
```

## 架构红线（提交前必读）

1. **`lib/core/` 纯 Dart 纯度（硬红线 6）**：
   `lib/core/` 必须保持 100% 纯 Dart，严禁引入 `package:flutter/`、`dart:io`、`dart:html` 或 `dart:js_interop`（测试套件 [`test/widget_test.dart`](test/widget_test.dart) 会自动检查并拦截违规导入）。平台差异能力请通过 `lib/core/port/` 定义接口，并在 `lib/data/` 中使用条件导入实现。
2. **严禁提交任何敏感信息与个人部署绑定**：
   - 不得在代码、测试夹具或配置文件中提交真实账号、密码、Cookie、Session Token、真实学号或未脱敏的学生个人信息；
   - 新增或更新 HTML/JSON 夹具（`test/fixtures/academic/`、`assets/fixtures/`）时，必须将姓名、学号、班级、Cookie、CSRF 令牌替换为合成占位值（参考 [`docs/school-adaptation.md`](docs/school-adaptation.md)）；
   - 如需本地测试 Cloudflare 部署，请使用 gitignored 的 `wrangler.local.jsonc` 或环境变量，切勿把个人 Account ID 或域名提交到 [`wrangler.jsonc`](wrangler.jsonc)。
3. **写操作与协议安全纪律**：
   - 任何选课/退课等状态变更请求必须经过用户显式确认（`confirmed == true`）；
   - 遇到超时 `RESULT_UNKNOWN` 时只能切入 `NEEDS_CONFIRMATION` 查询已选结果，严禁自动重发选课 POST；
   - 所有网络请求与 302 跳转必须经过 `HostPolicy` / `WebSessionNavigationGuard` 校验。

## 代码规范

- 严格遵循 [`analysis_options.yaml`](analysis_options.yaml)（启用了 `strict-casts`、`strict-inference`、`strict-raw-types` 与 `prefer_single_quotes`）。
- 提交前必须确保以下两项零警告通过：
  ```bash
  dart analyze --fatal-infos
  flutter test
  ```
- 如有改动 `SelfTestRunner`（[`lib/ui/state/self_test_runner.dart`](lib/ui/state/self_test_runner.dart)）、核心协议或 Web 中继，请同步更新对应单元测试与 `docs/` 文档。

## 提交信息约定

建议使用 [Conventional Commits](https://www.conventionalcommits.org/) 风格：

- `feat(core): ...` — 核心协议/解析/状态机新特性
- `fix(ui): ...` — UI 交互或布局修复
- `fix(net): ...` — 网络引擎/中继/安全守卫修复
- `docs: ...` — 文档与开源治理更新
- `test: ...` — 测试用例与脱敏夹具补充

## Pull Request 流程

1. Fork 本仓库并基于 `main` 创建特性分支（如 `feat/school-xyz` 或 `fix/grade-parser`）。
2. 完成修改并补充覆盖核心逻辑或 UI 流程的测试（推荐附带离线夹具回放测试）。
3. 本地执行 `dart analyze --fatal-infos` 与 `flutter test` 确保全量通过。
4. 对照 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md) 提交 PR，说明变更背景、测试结果及是否涉及特定高校/教务版本。
