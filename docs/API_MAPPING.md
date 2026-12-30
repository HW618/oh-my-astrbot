# AstrBot OpenAPI v1 接口对齐与契约核对表

> 本文档基于用户提供的真实 `openapi.json`（`AstrBot OpenAPI v1.0.0`，OpenAPI `3.1.0`，共 `248` 个路由 Path）自动解析整理，并结合运行中实例的真实响应校准，作为 **Oh My AstrBot** 客户端开发的接口映射权威参考。
>
> 2026-12-30 补充：v0.3.0 以 AstrBot `4.30.5`（上游源码快照 `4a7cd5f`，最新稳定 tag `v4.30.5`）为兼容基线，新增 Config Profile 编辑与插件配置契约；该组接口目前来自上游源码核对，尚无真实实例抓包样本，已在 §2.6 明确标注。
>
> 最后更新：2026-12-30。实现状态见 [IMPLEMENTATION_STATUS.md](./IMPLEMENTATION_STATUS.md)，v0.3.0 客户端行为见 [封板设计](./superpowers/specs/2026-12-30-v0.3.0-release-design.md) 与 [客户端契约](./superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)。

---

## 0. 真实契约验证状态（2026-12-07）

> 以下结论来自运行中的 AstrBot 实例抓包；样本已脱敏并提交到 `test/fixtures/sanitized/`。除登录外，只读接口由 `test/fixtures/real_contract_test.dart` 回放；登录逻辑由 `test/core/auth_service_test.dart` 覆盖。

### 0.1 已锁定的只读接口

| 接口 | 真实响应要点 | Fixture |
| :--- | :--- | :--- |
| `POST /auth/login` | `data.token`、`data.username`、密码提示字段 | `auth_login.json` |
| `GET /chat/sessions` | `data` 直接是数组；元素含 `session_id`、`platform_id`、`display_name`（可为 `null`）、`created_at`、`updated_at` | `sessions_list.json` |
| `GET /chat/sessions/{id}` | `data.session` + `data.history[]`；历史消息在 `content.type`（`user`/`bot`）、`content.message[]`（`plain`/`think`）、`content.reasoning`；`data.is_running`（bool）与 `data.active_runs[]` 表示服务端是否仍在生成，断线恢复以该历史为准 | `session_detail.json` |
| `GET /chat/sessions/new` | `data.session_id` + `data.platform_id` | `chat_session_new.json` |
| `GET /commands` | `data.items[]`；客户端只展示 `enabled && plugin_activated` | `commands.json` |
| `GET /config-profiles` | 列表在 `data.info_list`，不是 `configs` / `profiles` | `config_profiles.json` |
| `GET /personas?scope=persona` | `data` 直接是数组；字段为 `persona_id`、`system_prompt`，不一定有 `name` | `personas.json` |
| `GET /providers` | `data.providers[]`；有 `provider`、`model`、`provider_source_id` | `providers.json` |
| `GET /bots` | `data.bots[]`；启用字段为 `enable`，名称常缺省，需要用 `type`/`id` 兜底 | `bots.json` |
| `GET /bots/stats` | `data.platforms[]` + `data.summary`（`total`/`running`/`error`/`total_errors`） | `bots_stats.json` |
| `GET /mcp/servers` | `data` 直接是数组；字段为 `active`、`transport`、`connected` | `mcp_servers.json` |
| `GET /plugins` | `data` 直接是数组；启用字段为 `activated`，展示名优先 `display_name` | `plugins.json` |
| `GET /skills` | `data.skills[]`；启用字段为 `active` | `skills.json` |
| `GET /im/bots` | `data.bot_ids[]` 为字符串数组，不是对象数组 | `im_bots.json` |

### 0.2 尚未锁定的接口

以下接口已有客户端实现，但还没有真实抓包样本，错误结构与字段差异仍可能在联调中暴露：

- `POST /chat` 的真实 SSE 帧（当前 `chat_stream.sse` 为合成样本）
- `GET /chat/runs/{run_id}/stream`、`POST /chat/sessions/{id}/stop`
- `PATCH /chat/sessions/{id}/messages/{mid}`、`POST .../regenerate`
- `POST /file` / `POST /files`、`GET /files/{id}/content`
- `GET /provider-sources/{id}/models`
- `PATCH /conversations/{id}`、`POST /sessions/rules`
- `POST /chat/sessions/batch-delete`、插件重载、Bot/MCP 测试、`POST /im/messages`
- `GET /config-profiles/schema`、`GET/PUT /config-profiles/{config_id}`（含 2FA step-up）
- `GET/PUT /plugins/{plugin_id}/config`、`GET /plugins/{plugin_id}/config/schema`（v0.3.0 新增，来自 AstrBot 4.30.5 上游源码）

---

## 1. 鉴权与权限 Scope 模型

### 1.0 客户端实际鉴权方式：Dashboard 登录 + JWT
Oh My AstrBot 已统一使用 **AstrBot Dashboard 管理员账号**登录，不再要求用户创建 API Key：

| 步骤 | 接口 / 行为 | 说明 |
| :--- | :--- | :--- |
| 登录 | `POST /api/v1/auth/login` | 请求体 `{"username": "...", "password": "..."}`；若开启 TOTP 再传入 `code` |
| 取 token | 响应 `data.token` | 7 天有效期的 HS256 JWT；响应同时可能包含 `change_pwd_hint`、`password_upgrade_required` |
| 调用接口 | `Authorization: Bearer <jwt>` | 与 API Key 使用同一个请求头，服务端以 JWT 分支校验 |
| 续登 | 解析 JWT `exp` | 过期或收到 `401` 时，用安全存储中的密码重新登录并重试一次；无 refresh token |
| 登出 | 清除本地凭据即可 | 服务端 `/auth/logout` 只清 HttpOnly Cookie，对 Bearer JWT 无实际作用 |

> **JWT 权限**：`require_scope` 对 JWT 登录态返回 `scopes=["*"]`，因此无需在客户端做 API Key Scope 勾选或降级。计划任务等标记为 `system`、官方明确不支持 API Key 的接口，现在可以随登录态访问。

### 1.1（服务端参考）API Key 作用域分布（`x-astrbot-scope`）
以下表格保留用于理解服务端权限模型，客户端运行时不再使用 API Key：

| Scope | 覆盖核心模块 | 典型接口示例 |
| :--- | :--- | :--- |
| `chat` | 对话、SSE 续传、停止、重生成、Projects、Threads | `POST /api/v1/chat`, `GET /api/v1/chat/sessions`, `GET /api/v1/chat/runs/{run_id}/stream` |
| `chat:admin` | 敏感子权限（以管理员 ID 作为 `username` 对话时必须显式勾选） | `POST /api/v1/chat` |
| `file` | 附件上传、分片上传、文件读取与删除 | `POST /api/v1/file`, `GET /api/v1/file`, `/api/v1/files/*` |
| `persona` | Persona 人格与分组管理 | `GET /api/v1/personas`, `GET /api/v1/personas/tree` |
| `provider` | 模型服务商与模型列表查询、启停与测试 | `GET /api/v1/providers`, `GET /api/v1/provider-sources/{source_id}/models` |
| `config` | 配置文件（Config Profiles）与 UMO 路由绑定 | `GET /api/v1/config-profiles`, `PUT /api/v1/config-routes/{umo}` |
| `config:edit_admin` | 敏感子权限（修改管理员相关配置） | `PUT /api/v1/config-profiles/{config_id}`, `PUT /api/v1/system-config` |
| `data` | 会话规则（Session Rules）、Overrides 与底层会话管理 | `GET /api/v1/sessions/overrides`, `POST /api/v1/sessions/rules`, `PATCH /api/v1/conversations/{conversation_id}` |
| `bot` | IM 机器人实例列表、状态统计与启停 | `GET /api/v1/bots`, `GET /api/v1/bots/stats`, `PATCH /api/v1/bots/{bot_id}/enabled` |
| `mcp` | MCP Server 列表、启停与连通测试 | `GET /api/v1/mcp/servers`, `PATCH /api/v1/mcp/servers/{server_name}/enabled` |
| `plugin` | 插件列表、启停、配置读写与重载 | `GET /api/v1/plugins`, `PATCH /api/v1/plugins/{plugin_id}/enabled` |
| `skill` | Skill 列表、启停与文件管理 | `GET /api/v1/skills`, `PATCH /api/v1/skills/{skill_name}` |
| `im` | IM Bot 查询与主动发送 IM 消息 | `GET /api/v1/im/bots`, `POST /api/v1/im/messages` |

> ⚠️ **关键提醒：`x-astrbot-scope` 为空（无 Scope 标记）的接口**
> 以下接口在 `openapi.json` 中**未标注 `x-astrbot-scope`**：
> - `POST /api/v1/chat/transcriptions`（语音转写）
> - `GET /api/v1/tools`、`PATCH /api/v1/tools/{tool_id}/enabled`（扩展工具开关）
> - `GET /api/v1/stats*`、`GET /api/v1/logs/*`、`GET /api/v1/knowledge-bases*`、`GET /api/v1/api-keys*`
>
> **工程策略**：这些接口在 API Key 模式下可能不可用，但 JWT 登录态拥有 `scopes=["*"]`，客户端可直接调用。语音转写仍优先采用端侧 STT，避免上传音频。

---

## 2. 功能模块与 OpenAPI 精确映射

### 2.1 对话与流式引擎（M1 + M2）

| 客户端能力 | HTTP 方法与路径 | Scope | 关键请求参数 / Schema 约束（已从 `openapi.json` 核实） |
| :--- | :--- | :--- | :--- |
| 发送对话消息（SSE） | `POST /api/v1/chat` | `chat` (+ `chat:admin`) | Body (`OpenApiChatRequest`): `message`, `username`, `session_id?`, `conversation_id?`, `config_id?`, `config_name?`, `platform_id?`, `locale?`, `enable_streaming?`, `flags?` (`ChatFlags`: `enable_inline_genui`, `enable_default_system_prompt`, `enable_streaming`, `enable_reasoning`) |
| 断线续接流式生成 | `GET /api/v1/chat/runs/{run_id}/stream` | `chat` | Path: `run_id` |
| 停止当前会话生成 | `POST /api/v1/chat/sessions/{session_id}/stop` | `chat` | Path: `session_id` |
| 编辑单条历史消息 | `PATCH /api/v1/chat/sessions/{session_id}/messages/{message_id}` | `chat` | Body (`ChatMessagePatchRequest`): `content` (object, required) |
| 重新生成指定消息 | `POST /api/v1/chat/sessions/{session_id}/messages/{message_id}/regenerate` | `chat` | Body (`ChatMessageRegenerateRequest?`): `locale?`, `selected_provider?`, `selected_model?`, `enable_streaming?`, `flags?` |
| 读取聊天可用配置 | `GET /api/v1/chat/configs` | `chat` | 无必填参数 |
| `/` 命令补全 | `GET /api/v1/commands` | `chat` | 返回 `data.items[]`：`effective_command`、`aliases[]`、`description`、`plugin`、`plugin_display_name`、`permission`、`enabled`、`plugin_activated`；客户端只展示 `enabled && plugin_activated` 的项 |

### 2.2 会话管理与 Claude 式进阶能力（M1 + M2/P2）

| 客户端能力 | HTTP 方法与路径 | Scope | 关键参数 / Schema 约束 |
| :--- | :--- | :--- | :--- |
| 获取会话列表 | `GET /api/v1/chat/sessions` | `chat` | 注：OpenAPI schema 未列出显式 query 参数，联调时需结合 `username` 等实际参数验证 |
| 预创建新会话 | `GET /api/v1/chat/sessions/new` | `chat` | 返回 `data.session_id` 与 `data.platform_id`（`webchat`）。`POST /api/v1/chat` 不接受空会话，首条消息前必须先取到 `session_id`，否则返回 `Missing key: session_id or conversation_id` |
| 获取会话详情与消息 | `GET /api/v1/chat/sessions/{session_id}` | `chat` | Path: `session_id`; Query: `page` (default `1`), `page_size` (default `1000`, max `1000`) |
| 重命名会话 | `PATCH /api/v1/chat/sessions/{session_id}` | `chat` | Body (`ChatSessionPatchRequest`): `display_name` |
| 删除单个会话 | `DELETE /api/v1/chat/sessions/{session_id}` | `chat` | Path: `session_id` |
| 批量删除会话 | `POST /api/v1/chat/sessions/batch-delete` | `chat` | Body (`ChatSessionBatchDeleteRequest`): `session_ids: string[]` |
| **Chat Projects（项目空间）** | `GET/POST /api/v1/chat/projects`<br>`GET/PATCH/DELETE /api/v1/chat/projects/{project_id}`<br>`GET /api/v1/chat/projects/{project_id}/workspace/files` | `chat` | Body (`ChatProjectRequest`): `title`, `emoji`, `description`, `workspace_type` (`session` 或 `project`) |
| **划词子线程（Threads）** | `POST /api/v1/chat/threads`<br>`GET/DELETE /api/v1/chat/threads/{thread_id}`<br>`POST /api/v1/chat/threads/{thread_id}/messages` | `chat` | `ChatThreadCreateRequest`: `session_id`, `parent_message_id`, `selected_text`<br>`ChatThreadMessageRequest`: 支持 `selected_provider`, `selected_model`, `flags` |

### 2.3 文件与多模态附件（M1）

| 客户端能力 | HTTP 方法与路径 | Scope | 关键参数 / Schema 约束 |
| :--- | :--- | :--- | :--- |
| 简单上传附件 | `POST /api/v1/file` 或 `POST /api/v1/files` | `file` | `multipart/form-data`，字段名 `file` (required) |
| 下载附件 | `GET /api/v1/file?attachment_id=...` 或 `GET /api/v1/files/{attachment_id}/content` | `file` | 返回二进制流或错误信封 |
| 分片上传（大文件） | `POST /api/v1/files/upload/{init,chunk,complete,status,abort}` | `file` | `init` 传 `filename`, `total_size`, `content_type`；其余传 `upload_id` |

### 2.4 模型、人格与配置切换（M2 — ⚠️ 架构重点注意）

> **核对结论（2026-12-16 校准）**：`OpenApiChatRequest` schema 属性列表未声明 `selected_provider` / `selected_model` / `persona_id`，但 schema 为 `additionalProperties: true`。AstrBot `open_api_service` 与 WebChat 一样会读取并转发请求体中的 `selected_provider` / `selected_model`。客户端常规对话发送应携带这两项以对齐网页端换模型。`persona_id` 仍不走 `/chat`，继续用 conversation PATCH / sessions rules。

因此，常规对话中切换模型与人格在服务端有以下合法实现路径：
1. **获取可用列表**：
   - Persona：`GET /api/v1/personas` / `GET /api/v1/personas/tree`（`scope=persona`）
   - Provider & Models：`GET /api/v1/providers`、`GET /api/v1/provider-sources/{source_id}/models`（`scope=provider`）
   - Config Profiles：`GET /api/v1/config-profiles`（真实响应列表在 `data.info_list`）或 `GET /api/v1/chat/configs`（回退）
2. **执行切换动作**：
   - **请求级换模型（对齐网页端）**：在 `POST /api/v1/chat` 请求体中传入 `selected_provider` 与 `selected_model`。
   - **通过 Config Profile 切换**：在 `POST /api/v1/chat` 请求体中传入 `config_id` 或 `config_name`（`scope=chat`）。
   - **会话级规则覆盖**：调用 `POST /api/v1/sessions/rules`（`scope=data`，`SessionRuleRequest`: `umo`, `rule_key`, `rule_value`, `profile_id`）或 `PATCH /api/v1/conversations/{conversation_id}`（`scope=data`，`ConversationPatchRequest` 含 `persona_id`、`title`）。
   - **重生成/子线程临时换模型**：同样传 `selected_provider` 与 `selected_model`（`scope=chat`）。
3. **客户端 `applyPersona` / `applySelection` 合同（2026-12-16 已对 live 验证）**：
   - 有 `conversationId`（或会话 `session.id`）时：先分页遍历 `GET /conversations`（`page` 从 1 起、`page_size=100`，遇空页或重复页停止），将传入 id 解析为真实 `cid`（优先 `cid == id`，否则 `user_id` 含 `!{session_id}`），再 `PATCH /conversations/{cid}?user_id={matched.user_id|profile.username}`，body `{persona_id}`。`user_id` 查询参数为 OpenAPI 必填；聊天 `session_id` ≠ 对话 `cid`，不可直接 PATCH。
   - 列表无匹配（品牌新会话尚无对话行）：抛出含「尚未建立」的 `ApiException`。`applySelection` 将其视为 **pending**（本地保留人格）；`_flushPendingPersona` 不阻断发送，并在首条消息流 `done` 后重试绑定。
   - 仅有 `umo`、无 `conversationId` 时（legacy）：`POST /sessions/rules`。live 上该路径对 persona 返回业务错误「Use config_overrides…」，有 `conversationId` 时不走此路径。
   - 两者皆无：`applySelection` 返回 **pending**（本地保留人格），**不**调用网络。
   - 有会话但 PATCH 因其他原因失败：回滚本地 persona，返回 **failure**。不得只 snack「配置已应用」。
   - `ChatController.applySelection` 返回 `ApplySelectionResult`：`success` / `pending` / `failure`。
4. **Persona 创建 / 编辑 / 删除与能力选择合同（2026-12-16）**：
   - 依据 AstrBot 上游 dashboard 路由与 schema（`dashboard/api/personas.py`、`dashboard/services/persona_service.py`、`dashboard/schemas.py`）以及 Web `PersonaForm.vue` / `PersonaCapabilitiesEditor.vue` 实现；写请求尚未在真实实例抓包，当前由 `test/core/persona_api_client_test.dart` 等单元测试锁定格式。
   - `GET /api/v1/tools`（`scope` 未标记，JWT 可用）：`data[]`；客户端仅把 `origin` 为 `plugin`/`mcp` 且带 `resource{source,source_id,name,key}` 的工具作为人格可选工具，展示名优先 `origin_display_name` / `origin_name`。
   - `GET /api/v1/skills`：`data.skills[]`；人格技能选择仅纳入 `resource.source` 为 `local`/`plugin` 的技能；`active = active != false && plugin_active != false`；展示名优先 `plugin_display_name` / `plugin_name`。
   - 创建 `POST /api/v1/personas`：Body `PersonaRequest`：`persona_id`、`system_prompt`、`begin_dialogs`（偶数长度）、`tools`/`skills`、`custom_error_message`、`folder_id`、`sort_order`。客户端创建后刷新列表时使用本地草稿归一化结果，不信任创建响应里 `empty_lists_for_tools=True` 的 `tools/skills` 空列表。
   - 更新 `PUT /api/v1/personas/by-id`：Body 包含 `persona_id` 与完整可编辑字段（`PersonaByIdRequest` 允许 extra）；路由返回 404/405 时回退 `PUT /api/v1/personas/{persona_id}`（`PersonaRequest`）。更新保留加载到的 `folder_id`，不改展示名等非表单字段。
   - 删除 `DELETE /api/v1/personas/by-id?persona_id=...`；404/405 时回退 `DELETE /api/v1/personas/{persona_id}`。`default` 人格不显示删除入口。
   - 能力探测：优先读取 `GET /api/v1/openapi.json`（客户端基于 `/api/v1` 请求 `/openapi.json`），确认集合路径（`/api/v1/personas` 或 `/personas`）含 `post` 且更新/删除路径（`.../by-id` 或 `.../{persona_id}`）含 `put` 与 `delete` 才开放写入口；集合路径存在但缺少任一写方法判为 `readOnly`。schema 不可用时回退 `OPTIONS /api/v1/personas`：`Allow` 含 `POST` 判为可写，403/404 判为 `readOnly`，其余（包括 FastAPI 对未注册 OPTIONS 返回 405 且只列首个路由方法 `Allow: GET`）判为 `unknown`。`unknown` 与空 `Allow` 均隐藏写入口；写操作收到 403/404/405 时立即降级只读。
   - `tools` / `skills` 线格式：`null` = 使用全部可用项，`[]` = 不使用；数组元素可为旧版名称字符串，或 `SourceSelectionGroup`：`{kind, source, source_id, items}`，其中 `kind` 为 `tool` 或 `skill`，`items: null` 表示该来源全部成员，`items: [名称...]` 表示部分成员；`tool` 来源限定 `plugin`/`mcp`，`skill` 来源限定 `local`/`plugin`（`plugin` 组必须带 `source_id`）。客户端保留混合数组原样，编辑时支持全部 / 部分 / 不使用与分组成员勾选，并保留/移除未列出的已保存项。
   - **默认模型不在 Persona 字段中**：网页端人格表单没有模型字段，默认模型由 Config Profile 的 `agent.config.model.provider_id` 决定；本期按用户确认仅对齐人格字段，不修改默认模型。

### 2.5 轻运维面板（M3）

| 客户端能力 | HTTP 方法与路径 | Scope | 关键参数 / Schema 约束 |
| :--- | :--- | :--- | :--- |
| 查看与启停 Bot | `GET /api/v1/bots`, `GET /api/v1/bots/stats`<br>`PATCH /api/v1/bots/{bot_id}/enabled`<br>`POST /api/v1/bots/{bot_id}/test` | `bot` | `EnabledPatch` / `BotConfigRequest` |
| 查看、启停与测试 MCP | `GET /api/v1/mcp/servers`<br>`PATCH /api/v1/mcp/servers/{server_name}/enabled`<br>`POST /api/v1/mcp/servers/{server_name}/test` | `mcp` | 支持 path 参数或 `/by-name`、`/enabled` 等路由 |
| 查看、启停与重载插件 | `GET /api/v1/plugins`, `GET /api/v1/plugins/failed`<br>`PATCH /api/v1/plugins/{plugin_id}/enabled`<br>`POST /api/v1/plugins/{plugin_id}/reload` | `plugin` | 支持 path 参数与 `/by-id`、`/enabled` |
| **插件市场浏览** | `GET /api/v1/plugins/market?force_refresh=&custom_registry=` | `plugin` | `data` 为对象：`$meta.categories[]` + `author/name` 条目；条目含 `display_name`/`version`/`repo`/`download_url`/`logo`/`tags`/`category`/`astrbot_version`/`astrbot_version_supported`/`astrbot_support_message`/`stars`/`download_count`/`updated_at`/`changelog_url` |
| **插件市场安装** | `POST /api/v1/plugins/install/github` | `plugin` | Body: `repository`, `download_url`, `market_plugin_id`, `install_method: "market"`, 可选 `registry_url`；同步长请求，客户端单独使用 120s 超时 |
| **插件更新** | `POST /api/v1/plugins/{name}/update` | `plugin` | `{name}` 用已安装插件的服务端 `name`（不是市场 key 或展示名） |
| **插件卸载** | `DELETE /api/v1/plugins/{name}` | `plugin` | Body: `delete_config`, `delete_data`；客户端默认两者为 `false`（保留配置与数据） |
| **已安装 README / 更新日志** | `GET /api/v1/plugins/{name}/readme`<br>`GET /api/v1/plugins/{name}/changelog` | `plugin` | 仅已安装插件；返回 `data.content` Markdown；市场条目只有 `changelog_url` 外链 |
| 查看与启停 Skills | `GET /api/v1/skills`<br>`PATCH /api/v1/skills/{skill_name}` | `skill` | `SkillUpdateRequest`: `enabled`, `active` |
| 查询 IM Bot 与主动推消息 | `GET /api/v1/im/bots`<br>`POST /api/v1/im/messages` | `im` | **注意路径为复数 `/im/messages`**；Body (`ImMessageRequest`): `umo`, `message`, `type` |

> **真实响应字段提醒**：`/bots` 用 `enable`；`/mcp/servers` 用 `active` + `transport` + `connected`；`/plugins` 用 `activated` + `display_name`；`/skills` 用 `active`；`/im/bots` 返回 `data.bot_ids` 字符串数组；`/bots/stats` 返回 `platforms[]` 与 `summary`。客户端已按这些字段做兼容。

**插件市场错误语义（2026-12-11）**：

- `GET /plugins/market` 返回 `404` 时优先解释为“当前 AstrBot 版本不支持插件市场”，而不是插件不存在；客户端展示升级提示并保留缓存。
- 业务失败可能以 HTTP 200 + `{"status":"error","message":...}` 返回；客户端只展示服务端 `message`，不自行推断安装结果。
- 安装结果以安装成功后重新请求 `GET /plugins` 为准：`install_source.market_plugin_id` → 归一化 `repo` → `root_dir_name`（同名不唯一时不用）三级匹配，最多重试 2 次（800ms / 1.6s）；超时或断网显示“尚未收到服务器结果”，不本地标记成功。
- `/plugins` 已安装条目用于关联的字段：`name`（API handle）、`display_name`（仅展示）、`repo`、`author`、`root_dir_name`、`marketplace_name`、`install_source.{market_plugin_id,install_method}`、`updates_enabled`、`update_disabled_reason`、`installed_at`。

### 2.6 配置管理与模型刷新（v0.3.0）

> **证据边界**：本节 Config Profile 与插件配置路径来自 AstrBot `4.30.5` 上游源码（`astrbot/dashboard/api/config_profiles.py`、`astrbot/dashboard/api/plugins.py`、`astrbot/dashboard/services/config_service.py`）及 Dashboard 调用代码；尚未在当前仓库的真实实例 fixture 中锁定响应。实现时须补脱敏 fixture 或在验证记录中说明未完成真实抓包。

#### 配置管理接口

| 客户端能力 | HTTP 方法与路径 | Scope | 契约约束 |
| :--- | :--- | :--- | :--- |
| 读取 Config Profile Schema | `GET /api/v1/config-profiles/schema` | `config` | `data` 为 `{config, metadata}`；`metadata` 包含按分组组织的配置定义，v0.3.0 客户端只编辑 `metadata.ai_group` 可达字段。 |
| 读取单个 Config Profile | `GET /api/v1/config-profiles/{config_id}` | `config` | `data` 为 `{config, metadata}`；`config` 是完整配置对象，客户端保存前必须保留其中所有未编辑字段。 |
| 更新 Config Profile | `PUT /api/v1/config-profiles/{config_id}` | `config`（敏感字段另见 `config:edit_admin`） | **请求体是完整 config 对象本身，不是 `{config: ...}` 包装**；成功返回 `{status: "ok", message: ...}`。服务端校验配置并重载管线。支持 `X-2FA-Code` 头。无 ETag/版本字段，与 Web Dashboard 并发编辑时存在后写覆盖前写风险。 |
| 2FA 挑战 | `PUT /api/v1/config-profiles/{config_id}` 的 401 响应 | — | HTTP `401` 且 `data.totp_required == true`：必须在通用 401 静默续登之前识别（兼容 `String`/`Map`/嵌套 `data`），并携带 `X-2FA-Code` 重试。带 `X-2FA-Code` 重试后若仍返回 `401`（验证码错误，可能不含 `totp_required`），也不得触发静默重新登录。该契约来自 `ConfigProfileService.update_profile`。 |
| 读取配置列表 | `GET /api/v1/config-profiles` | `config` | 既有契约；`data.info_list` 仅返回 `id` / `name` / `path` 等元数据，完整配置需再调用详情接口。注意：当前客户端 `fetchConfigProfiles()` 仍保留 `/chat/configs` 回退，v0.3.0 实现时需核对是否清理。 |
| 读取可用模型（手动刷新） | `GET /api/v1/providers`<br>`GET /api/v1/provider-sources/{source_id}/models` | `provider` | 接口本身无变化。客户端手动刷新时强制绕过 15 分钟缓存，按 `provider_source_id` 去重请求；Provider 自带非空 `models` 时优先使用内联列表。 |

- 不纳入 v0.3.0 的配置接口：`POST/PATCH/DELETE /config-profiles*`、`/system-config*`、`/config-routes*`、`/plugins/config-files*` 与旧版 `/api/config/abconf*`。
- 真实响应待补抓包项：Config Profile Schema/详情/PUT 成功与校验失败、`metadata.ai_group` 与 `config` JSON 的确切路径映射、`secret: true` 字段在 GET 中返回明文还是脱敏占位符（避免全量 PUT 把占位符写回覆盖真实密钥）、`totp_required` 及错误验证码 401 响应、403/404/405 错误结构。

#### 插件配置接口

| 客户端能力 | HTTP 方法与路径 | Scope | 契约约束 |
| :--- | :--- | :--- | :--- |
| 读取插件配置 | `GET /api/v1/plugins/{plugin_id}/config` | `plugin` | `plugin_id` 使用 `/plugins` 条目中的 `name`，不是 `display_name` 或市场 key。`data` 包含 `plugin_name`、`log_level`、`metadata`、`config`、`i18n`；没有注册配置的插件其 `config`/`metadata` 为空。 |
| 读取插件配置 Schema | `GET /api/v1/plugins/{plugin_id}/config/schema` | `plugin` | 返回与配置读取相同的 `metadata` + `config` 结构；客户端应使用该结构渲染表单。 |
| 保存插件配置 | `PUT /api/v1/plugins/{plugin_id}/config` | `plugin` | 请求体必须为 `{"config": <完整插件配置对象>}`。服务端校验配置、写入并自动热重载插件；成功返回服务端 `message`，校验或热重载失败会以错误信封/`status: error` 返回可读原因。客户端不得在保存后再额外触发一次重载。 |

- 插件配置列表复用既有 `GET /api/v1/plugins`（`name` 为 API handle，客户端代码须使用 `PluginInfo.apiHandle` 并做 `Uri.encodeComponent`；`display_name` 仅展示）。插件配置文件读写与上传/删除接口不在 v0.3.0 范围。
- 真实响应待补抓包项：插件配置读取、Schema、PUT 成功、校验失败、热重载失败及无配置插件空态。

#### 聊天排队与 steer 边界

- `OpenApiChatRequest` 现有字段（`message`、`session_id`、`config_id`、`config_name`、`selected_provider`、`selected_model` 等）不包含 per-message 的 queue/steer 模式，也没有公开的 steer 路由。
- AstrBot 上游没有发送前的独立附件引用校验接口；队列项中的附件引用是否被服务端拒绝，只能在 `POST /chat` 的 HTTP 错误响应或 SSE `error` 帧中得知。
- AstrBot 上游的 `agent.config.misc.follow_up_mode` 是配置级行为（可选 `steer` / `queue`，默认 `steer`），不是客户端可对单个请求选择的模式；v0.3.0 的排队是纯客户端本地 FIFO，不读写该配置。
- 只有后续 AstrBot 公开 per-message steer/queue 契约并完成真实实例验证后，客户端才可重新评估“引导”能力。

---

## 3. 真实样本与待验证项

真实只读接口的样本已落盘到 `test/fixtures/sanitized/`，由 `real_contract_test.dart` 在 CI 中回放。当前解析层已按真实字段修正：

- `config-profiles` → `data.info_list`
- `personas` → `data[]` + `persona_id` / `system_prompt`
- `providers` → `data.providers[]` + `provider` / `model`
- `bots` → `data.bots[]` + `enable` / `type`
- `bots/stats` → `data.platforms[]` + `data.summary`
- `mcp/servers` → `data[]` + `active` / `transport`
- `plugins` → `data[]` + `activated` / `display_name`
- `skills` → `data.skills[]` + `active`
- `im/bots` → `data.bot_ids[]`
- 会话详情 → `data.session` + `data.history[]` + `content.type` / `content.message[]` / `content.reasoning`

仍需在真实实例上补抓：

1. `POST /api/v1/chat`（`enable_streaming: true`）的真实 SSE 帧：确认 `run_id`、`session_id`、`message_id`、`reasoning`、`tool_call`、`plain`、`inline_genui`、`end`/`error` 的准确字段。
2. 写接口与附件链路：停止、编辑、重生成、上传/下载、Provider Models、会话规则、批量删除、插件重载、Bot/MCP 测试、IM 发送；Persona `POST/PUT/DELETE` 与 `GET /tools` 的真实响应/错误边界。
3. v0.3.0 配置链路：`GET /config-profiles/schema`、`GET/PUT /config-profiles/{config_id}`（含 `totp_required` 与 403/404/405）、`GET/PUT /plugins/{plugin_id}/config` 与 `/config/schema` 的真实响应、校验失败和热重载失败语义。
4. 自签名 HTTPS、TOTP、401 静默续登在真机网络下的端到端行为。
