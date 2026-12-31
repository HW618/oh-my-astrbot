# 实现状态

> 本文档以 `dev` 分支的实际代码为准，记录“已经能用”“部分可用”“尚未实现”的边界。产品意图与里程碑见 [PRD](PRD.md)，接口契约见 [API_MAPPING](API_MAPPING.md)，v0.3.0 范围与状态契约见 [封板设计](superpowers/specs/2026-12-30-v0.3.0-release-design.md) 和 [客户端契约](superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)。

| 文档属性 | 内容 |
| :--- | :--- |
| **代码基线** | `dev` 分支 v0.3.0 实现（合并自 `fix/v0.3.0-design-review`） |
| **应用版本** | `0.3.0+4`（`pubspec.yaml`） |
| **目标版本** | v0.3.0 封板（客户端已实现，待真实实例联调与图标方向确认） / v1.0 稳定化（Android，面向本人与朋友） |
| **验证结果** | `flutter analyze` 无告警；`flutter test --reporter compact` 331 项通过；此前 `flutter build apk --debug --target-platform android-arm64` 成功（本轮修复未重新构建 APK） |
| **更新日期** | 2026-12-31 |

图例：✅ 已实现并验证　🟡 部分实现/有边界　⏳ 计划中　❌ 本期不做

---

## 1. 能力矩阵

### 1.1 连接、鉴权与安全

| 能力 | 状态 | 代码位置 | 说明 |
| :--- | :--- | :--- | :--- |
| 多实例 Profile 管理 | ✅ | `lib/features/settings/`、`lib/core/storage/profile_repository.dart` | 新增、编辑、切换、删除；按实例隔离存储 |
| HTTP / HTTPS 连接 | ✅ | `lib/core/network/astrbot_http.dart` | 局域网 HTTP 与 HTTPS 均可 |
| 自签名证书指纹信任 | ✅ | `lib/core/network/astrbot_http.dart` | 展示 SHA-256 指纹，仅信任当前实例，不做全局 TLS 放行 |
| Dashboard 用户名/密码登录 | ✅ | `lib/core/auth/auth_service.dart` | `POST /api/v1/auth/login` |
| TOTP 二次验证 | ✅ | `lib/features/onboarding/`、`test/features/totp_dialog_test.dart` | 需要时弹出验证码输入 |
| 7 天 JWT 静默续登 | ✅ | `lib/core/auth/`、`lib/core/network/api_client.dart` | 解析 `exp`；401 时用安全存储中的密码重登并重试一次 |
| 凭据安全存储 | ✅ | `lib/core/storage/secure_storage.dart` | 密码与 JWT 仅进入 Keystore / Keychain |
| 登录态能力体检 | 🟡 | `AstrBotApiClient.checkAccess` | 只探测 `/chat/sessions`；JWT 登录态默认拥有全部 Scope，UI 统一显示已授权 |
| 应用锁（生物识别/PIN） | ⏳ | — | v1.0 工作流 D，尚未接入 `local_auth` |
| “仅 JWT”模式 | ⏳ | — | 目前默认保存密码以支持静默续登 |

### 1.2 对话与消息

| 能力 | 状态 | 代码位置 | 说明 |
| :--- | :--- | :--- | :--- |
| SSE 流式对话 | ✅ | `lib/core/network/api_client.dart`、`sse_parser.dart` | `POST /api/v1/chat`，逐事件解析 |
| Markdown / GFM 表格 / 代码块 | ✅ | `lib/shared/widgets/markdown_message.dart`、`code_block.dart` | 代码块有语言标识、横向滚动、复制；**无语法高亮** |
| LaTeX 公式 | ⏳ | — | 当前不解析 `$...$` / `$$...$$` |
| 思考与工具活动组 | ✅ | `lib/features/chat/presentation/widgets/chat_activity.dart` | 流式中只展示当前步骤内容；结束后整组收成一行摘要（步数 / 耗时 / 失败数）；点击摘要展开步骤，点击步骤展开参数与结果；失败步骤默认展开 |
| Tool Call / MCP 调用 | ✅ | 同上 | 状态、耗时、参数、结果、错误；随活动组折叠 |
| 停止生成 | ✅ | `ChatController.stop` | `POST /chat/sessions/{id}/stop` |
| 断线续接流 | ✅ | `ChatController._recoverFromInterruption`、`_recoverSession` | SSE 中断后先用 `GET /chat/runs/{run_id}/stream` 自动续流，续流失败自动以 `GET /chat/sessions/{id}` 的服务端历史为准；`is_running` 为 true 时每 2 秒轮询直至回答落盘；进程被杀后下次启动恢复未完成会话 |
| 内联重连状态 | ✅ | `ChatRecoveryStatus`、`ChatState.recoveryPhase` | 5 秒内不出现连接相关文案；超过 5 秒在思考位显示“仍在生成，正在恢复…”；冷启动立即显示“正在恢复完整回答…”；传输层抖动不再占用顶部 banner |
| 消息编辑重发 | ✅ | `ChatController.editMessage` | `PATCH /chat/sessions/{id}/messages/{mid}` |
| 重新生成 | ✅ | `lib/features/persona_model/` | 支持临时覆盖 provider / model |
| `/` 命令面板 | ✅ | `lib/features/chat/presentation/widgets/command_palette.dart` | `GET /api/v1/commands`；按名称/别名/描述/插件过滤 |
| 进入对话自动聚焦输入框 | ✅ | `ChatScreen._focusComposer` | 冷启动、切换/新建会话、从设置/运维/Artifact 返回时自动弹出 IME；对话路由无转场，切换会话先聚焦再加载；生成回复期间不抢焦点 |
| 本地 FIFO 排队（含附件） | ✅ | `lib/features/chat/domain/queued_prompt.dart`、`data/queued_prompt_store.dart`、`ChatController`、`QueueSummaryBar`、`NativeChatComposerView` | 按 `profileId + sessionId` 隔离；生成中入队；编辑弹窗不覆盖主草稿；两阶段出队；停止/失败/切会话/真正后台/冷启动暂停；Android 原生双按钮与队列栏。不做重排、跨设备同步与 steer |
| 块级 Markdown 缓存 | ⏳ | — | v1.0 工作流 B；当前流式增量会重建整条消息 |
| 图片内存/磁盘缓存 | ⏳ | — | 当前依赖 Flutter 默认图片缓存 |

### 1.3 会话、附件与富内容

| 能力 | 状态 | 代码位置 | 说明 |
| :--- | :--- | :--- | :--- |
| 会话列表 / 搜索 / 分组 | ✅ | `lib/features/sessions/` | 今天 / 7 天内 / 更早；本地关键词过滤 |
| 新建会话 | ✅ | `ChatController.ensureSession` | 首条消息前调用 `/chat/sessions/new` |
| 重命名 / 删除 / 批量删除 | ✅ | `SessionsController` | 单条与多选 |
| 会话列表冷启动缓存 | ✅ | `SessionCache` | 最近 60 条，弱网优先渲染 |
| 草稿本地保存 | ✅ | `DraftRepository` | 按实例 + 会话缓存；切换会话不丢失 |
| 会话消息离线缓存 | ⏳ | — | v1.0 工作流 C；目前只有列表缓存 |
| 图片 / 文件上传 | ✅ | `ChatScreen`、`AstrBotApiClient.uploadAttachment` | `POST /file`，失败回退 `/files` |
| 大文件分片上传 | ⏳ | — | OpenAPI 有 `/files/upload/*`，客户端尚未接入 |
| 图片缩略图 | ✅ | `MessageView` | 消息内展示本地/远端图片 |
| 图片全屏缩放 / 保存相册 | ⏳ | — | 当前无全屏查看与保存动作 |
| Artifact HTML/SVG/Mermaid 预览 | ✅ | `lib/features/artifact/` | WebView 沙箱、预览/源码、分享导出 |
| `inline_genui` 流式内联视图 | 🟡 | `ChatHistoryParser` | 历史消息可转为 Artifact；流式事件尚未专门映射 |

### 1.4 模型、人格与轻运维

| 能力 | 状态 | 代码位置 | 说明 |
| :--- | :--- | :--- | :--- |
| Config Profile 切换 | ✅ | `ChatConfigSheet` | 读取 `data.info_list`，发送时带 `config_id` |
| Persona 切换 | ✅ | `ChatConfigSheet` / 人格管理 | `applySelection` → success/pending/failure；无会话时本地 pending，首条消息后 flush；PATCH 失败回滚人格 |
| Persona 管理 | ✅ | `lib/features/persona_manager/` | 列表/搜索/详情/应用；创建/编辑/删除与能力门控（OpenAPI 路由探测 + `OPTIONS /personas` 回退，403/404/405 只读降级）；完整 `system_prompt`、自定义报错、成对预设对话（奇数项阻止保存并可补全）；工具/MCP 连接器与 Skills 选择（全部/部分/不使用、来源分组与成员子集、保留旧版与未列出选择）；默认人格不可删除；不修改默认模型 |
| Provider / Model 选择 | ✅ | `ChatConfigSheet`、`RegenerateSheet` | 显示 `provider · model`；两块列表均支持按名称/Provider/上下文搜索；重生成可覆盖 |
| 模型目录手动刷新 | ✅ | `lib/features/persona_model/application/model_catalog.dart`、`ChatConfigSheet`、`RegenerateSheet` | 共享响应式目录；绕过 15 分钟 TTL；source 去重与单飞；部分失败合并；`providerId + modelId` 匹配；失效模型阻止发送/队列/当前配置重生成。尚未用真实实例抓包锁定 `/provider-sources/{id}/models` |
| 配置管理入口与 AI 配置（现有 Profile） | 🟡 | `lib/features/config_manager/` | 抽屉在轻运维与设置之间进入配置管理；设置页保留 AI 配置入口。按 `ai_group` 点分 selector 编辑，runtime 切换需确认，PUT 完整 config，secret 本地遮盖。真实实例的 schema/详情/PUT/secret/2FA 响应尚未抓包 |
| 插件配置表单与热重载 | 🟡 | `lib/features/config_manager/`、`OpsController` | canonical `GET/PUT /plugins/config`；日志级别独立 API；热重载失败显示“已保存但重载失败”。真实插件配置与热重载信封尚未抓包 |
| Bot 状态与启停 | ✅ | `lib/features/ops_panel/` | 用 `/bots/stats` 的 `platforms[].status` 标记在线 |
| MCP 状态、启停与测试 | ✅ | 同上 | 兼容 `active`、`transport`、`connected` |
| 插件启停与重载 | ✅ | 同上 | 兼容 `activated`、`display_name` |
| 插件市场（P0） | ✅ | `lib/features/market/` | 会话抽屉底部独立菜单入口（位于轻运维上方）；Ops 插件 Tab 保留“发现更多插件”次级入口；市场浏览/搜索/分类/排序、详情、安装/更新/卸载、已安装关联、README；市场 JSON 按实例文件缓存并 isolate 解析；安装以刷新 `/plugins` 对账，超时显示结果未知 |
| Skill 启停 | ✅ | 同上 | 兼容 `active` |
| IM 主动消息 | ✅ | `ImMessageSheet` | `GET /im/bots` 返回 `bot_ids`；`POST /im/messages` |

### 1.5 体验、测试与发布

| 能力 | 状态 | 代码位置 | 说明 |
| :--- | :--- | :--- | :--- |
| 深浅色主题 / 跟随系统 | ✅ | `lib/app/theme/` | 暖纸浅色 + 暖炭黑暗色 |
| 卡通应用图标 | 🟡 | `tool/generate_app_icon.py`、`assets/icon/app-icon-master-1024.png`、Android mipmap/adaptive、iOS `AppIcon.appiconset` | 已按原型方案 A 生成可替换资源；前景落在 66/108 安全区；iOS 无透明通道。吉祥物方向仍待产品确认；应用内 `AppLogo` 仍保留原星芒标记 |
| 触觉反馈 / 键盘自适应 | ✅ | `ChatScreen`、`SettingsScreen` | 发送、切换、证书信任；键盘弹出保持最新回复可见 |
| 设置项 | ✅ | `SettingsScreen` | 流式输出、过程展示三态（自动折叠 / 始终展开 / 隐藏，旧开关自动迁移）、自动滚动、草稿、触感、实例、证书、退出 |
| CI | ✅ | `.github/workflows/ci.yml` | push / PR 执行 analyze + test |
| 真实契约 fixture | ✅ | `test/fixtures/` | raw 不入库；sanitized 回放；14 项真实接口契约测试 |
| 应用锁 / 凭据审计 / 诊断导出 | ⏳ | — | v1.0 工作流 D/E |
| 签名 APK / 升级说明 | ⏳ | — | 当前构建仍是 debug 签名 |
| iOS 适配 | ⏳ | `ios/` | 宿主工程已生成，未做功能适配 |

---

## 2. 真实契约验证状态

已用真实 AstrBot 实例抓取并脱敏的接口：

| 接口 | Fixture | 状态 | 真实响应要点 |
| :--- | :--- | :--- | :--- |
| `POST /auth/login` | `auth_login.json` | ✅ | `data.token` / `username` / 密码提示字段 |
| `GET /chat/sessions` | `sessions_list.json` | ✅ | `data` 直接是数组；`display_name` 可为 `null` |
| `GET /chat/sessions/{id}` | `session_detail.json` | ✅ | `data.session` + `data.history[]`；消息在 `content.type` / `content.message[]` |
| `GET /chat/sessions/new` | `chat_session_new.json` | ✅ | 返回 `data.session_id` 与 `platform_id` |
| `GET /commands` | `commands.json` | ✅ | `data.items[]` |
| `GET /config-profiles` | `config_profiles.json` | ✅ | 列表在 `data.info_list`，不是 `configs` |
| `GET /personas?scope=persona` | `personas.json` | ✅ | `data` 直接是数组；字段为 `persona_id` / `system_prompt` |
| `GET /providers` | `providers.json` | ✅ | `data.providers[]`；名称为 `provider` + `model` |
| `GET /bots` | `bots.json` | ✅ | `data.bots[]`；启用字段是 `enable`，名称需用 `type` 兜底 |
| `GET /bots/stats` | `bots_stats.json` | ✅ | `data.platforms[]` + `data.summary` |
| `GET /mcp/servers` | `mcp_servers.json` | ✅ | `data` 直接是数组；字段 `active` / `transport` / `connected` |
| `GET /plugins` | `plugins.json` | ✅ | `data` 直接是数组；字段 `activated` / `display_name` |
| `GET /skills` | `skills.json` | ✅ | `data.skills[]`；字段 `active` |
| `GET /im/bots` | `im_bots.json` | ✅ | `data.bot_ids[]` 为字符串数组 |

尚未用真实样本锁定：

- `POST /chat` 的真实 SSE 帧（当前 `chat_stream.sse` 是合成样本）
- `POST /chat/sessions/{id}/stop`、消息编辑、重新生成
- `POST /file` / `GET /files/{id}/content`
- `GET /provider-sources/{id}/models`
- `PATCH /conversations/{id}`、`POST /sessions/rules`
- 批量删除、插件重载、Bot/MCP 测试、`POST /im/messages`
- Persona `POST/PUT/DELETE`、`GET /openapi.json` / `OPTIONS /personas` 与 `GET /tools` 写/能力链路（当前按上游 dashboard API schema 实现并由单元测试锁定请求格式）
- v0.3.0 配置链路：`GET /config-profiles/schema`、`GET/PUT /config-profiles/{config_id}`、插件 `GET/PUT /plugins/config`、日志级别、热重载失败与 `totp_required`。当前 `config_profile_schema.json`、`config_profile_detail.json`、`plugin_config.json` 是源码契约样本，不是真实实例抓包
- 上述写操作的真实错误结构与权限边界

---

## 3. v1.0 工作流进度

| 工作流 | 状态 | 已完成 | 待完成 |
| :--- | :--- | :--- | :--- |
| A 契约与兼容性 | 🟡 | 只读接口 fixture、脱敏工具、解析器硬化、契约测试 | 真实 SSE 抓取、版本/能力探测、写接口样本 |
| B 性能与长会话 | ⏳ | — | 块级 Markdown、图片缓存、性能基线 |
| C 可靠性 | 🟡 | 会话列表缓存、草稿缓存、流式状态持久化与断线/杀进程恢复 | 消息离线缓存、错误分类、TOTP 过期 UX |
| D 安全与凭据 | ⏳ | 安全存储、退出清理 | 应用锁、仅 JWT 模式、凭据审计、诊断脱敏 |
| E 最小发布工程 | 🟡 | CI | 签名 APK、诊断导出、安装/升级文档、本地错误记录 |

### 3.1 v0.3.0 封板范围

| 能力 | 状态 | 验收依据 |
| :--- | :--- | :--- |
| 卡通应用图标 | 🟡 | [封板设计 §3.1](superpowers/specs/2026-12-30-v0.3.0-release-design.md)、[客户端契约 §2](superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)。资源已落地；吉祥物方向与 `AppLogo` 是否替换仍待确认 |
| 手动刷新可用模型 | ✅ | [封板设计 §3.2](superpowers/specs/2026-12-30-v0.3.0-release-design.md)、[客户端契约 §3](superpowers/specs/2026-12-30-v0.3.0-client-contracts.md) |
| AI 配置与插件配置管理 | 🟡 | [封板设计 §3.3](superpowers/specs/2026-12-30-v0.3.0-release-design.md)、[客户端契约 §4](superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)、[API 映射 §2.6](API_MAPPING.md)。客户端表单与契约测试已落地，真实实例抓包未完成 |
| 本地 FIFO 排队（含附件） | ✅ | [封板设计 §3.4](superpowers/specs/2026-12-30-v0.3.0-release-design.md)、[客户端契约 §5](superpowers/specs/2026-12-30-v0.3.0-client-contracts.md) |
| 引导（steer） | ❌ | AstrBot `4.30.5` 无公开 per-message 契约，按封板决策本版不做 |

---

## 4. 已知限制

1. 当前 Android 包使用模板默认的 debug 签名，只能内部分发，不能上架或长期外部安装。
2. 断线恢复以服务端会话历史为准；若服务端尚未保存且未返回 `is_running`，客户端最多轮询约 2 分钟，超时后需手动刷新会话。
3. 断网时只能读取会话列表缓存，不能阅读消息详情。
4. 长消息流式输出期间会重建整条消息，尚未做块级缓存。
5. 不支持 LaTeX、代码语法高亮、图片全屏缩放/保存相册、分片上传。
6. Chat Projects、Threads、cron、知识库不在 v1.0 范围。
7. iOS 仅有宿主工程，未做功能适配。
8. v0.3.0 配置与模型刷新接口尚未用当前真实 AstrBot `4.30.5` 实例抓包锁定。
9. 应用图标已按原型方案 A 导出，产品尚未书面确认该方向；应用内 `AppLogo` 未替换。
10. 既有对话配置目录仍可在 `/config-profiles` 失败时回退 `/chat/configs`；新配置管理页只调用 `/config-profiles`。

---

## 5. 验证方式

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter pub get
flutter analyze
flutter test --reporter compact
```

当前验证（2026-12-31，合并自 `fix/v0.3.0-design-review`）：

- `flutter analyze`：`No issues found!`
- `flutter test --reporter compact`：`331 All tests passed!`
- 此前构建：`flutter build apk --debug --target-platform android-arm64` 成功（本轮修复含 `NativeChatComposerView.kt` 的触控 padding，尚未重新构建 APK）
- `python3 tool/generate_app_icon.py`：主图与 iOS 1024 为 RGB；adaptive 前景 bbox `(98, 86, 333, 346)`，落在 432 画布安全 inset `84` 内

真实实例抓包与脱敏流程见 [test/fixtures/README.md](../test/fixtures/README.md)。
