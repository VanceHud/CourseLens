## 变更说明

<!-- 简要说明本 PR 解决的问题、适配的高校或新增的功能 -->

## 关联 Issue

<!-- 如：Closes #123 -->

## 检查清单

- [ ] 本地运行 `dart analyze --fatal-infos` 零错误、零警告、零 info
- [ ] 本地运行 `flutter test` 全量通过（含 `SelfTestRunner` 28 步自检与 `lib/core/` 纯度守卫）
- [ ] 如新增了测试夹具（`test/fixtures/` 或 `assets/fixtures/`），已彻底脱敏（无真实学号、姓名、密码、Cookie、CSRF/Session Token）
- [ ] 未在 `lib/core/` 中引入 `package:flutter/`、`dart:io`、`dart:html` 或 `dart:js_interop`
- [ ] 未在 `wrangler.jsonc` 等受控配置文件中提交个人 Account ID、私有域名或密钥
- [ ] 相关行为变更已同步更新 README 或 `docs/` 文档（如适用）
