# AstrBot OpenAPI v1 接口对齐与契约核对表

> 本文档基于用户提供的真实 `openapi.json`（`AstrBot OpenAPI v1.0.0`，OpenAPI `3.1.0`，共 `248` 个路由 Path）自动解析整理，作为 **Oh My AstrBot** 客户端开发的接口映射权威参考。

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

> **重要核对结论**：`OpenApiChatRequest`（`POST /api/v1/chat`）中**不包含** `selected_provider`、`selected_model` 或 `persona_id` 字段（这两个字段仅存在于 `ChatMessageRegenerateRequest` 和 `ChatThreadMessageRequest` 中）。

因此，常规对话中切换模型与人格在服务端有以下合法实现路径：
1. **获取可用列表**：
   - Persona：`GET /api/v1/personas` / `GET /api/v1/personas/tree`（`scope=persona`）
   - Provider & Models：`GET /api/v1/providers`、`GET /api/v1/provider-sources/{source_id}/models`（`scope=provider`）
   - Config Profiles：`GET /api/v1/config-profiles`（`scope=config`）
2. **执行切换动作**：
   - **通过 Config Profile 切换**：在 `POST /api/v1/chat` 请求体中直接传入 `config_id` 或 `config_name`（`scope=chat`）。
   - **会话级规则覆盖**：调用 `POST /api/v1/sessions/rules`（`scope=data`，`SessionRuleRequest`: `umo`, `rule_key`, `rule_value`, `profile_id`）或 `PATCH /api/v1/conversations/{conversation_id}`（`scope=data`，`ConversationPatchRequest` 含 `persona_id`、`title`）。
   - **重生成/子线程临时换模型**：直接传 `selected_provider` 与 `selected_model`（`scope=chat`）。

### 2.5 轻运维面板（M3）

| 客户端能力 | HTTP 方法与路径 | Scope | 关键参数 / Schema 约束 |
| :--- | :--- | :--- | :--- |
| 查看与启停 Bot | `GET /api/v1/bots`, `GET /api/v1/bots/stats`<br>`PATCH /api/v1/bots/{bot_id}/enabled`<br>`POST /api/v1/bots/{bot_id}/test` | `bot` | `EnabledPatch` / `BotConfigRequest` |
| 查看、启停与测试 MCP | `GET /api/v1/mcp/servers`<br>`PATCH /api/v1/mcp/servers/{server_name}/enabled`<br>`POST /api/v1/mcp/servers/{server_name}/test` | `mcp` | 支持 path 参数或 `/by-name`、`/enabled` 等路由 |
| 查看、启停与重载插件 | `GET /api/v1/plugins`, `GET /api/v1/plugins/failed`<br>`PATCH /api/v1/plugins/{plugin_id}/enabled`<br>`POST /api/v1/plugins/{plugin_id}/reload` | `plugin` | 支持 path 参数与 `/by-id`、`/enabled` |
| 查看与启停 Skills | `GET /api/v1/skills`<br>`PATCH /api/v1/skills/{skill_name}` | `skill` | `SkillUpdateRequest`: `enabled`, `active` |
| 查询 IM Bot 与主动推消息 | `GET /api/v1/im/bots`<br>`POST /api/v1/im/messages` | `im` | **注意路径为复数 `/im/messages`**；Body (`ImMessageRequest`): `umo`, `message`, `type` |

---

## 3. M1 联调前仅剩的 2 项实机抓包验证项

由于 `openapi.json` 中大多数 `200` 响应未标注 Pydantic `response_model`（均显示 `schema: {}`），M1 编码前只需对运行中的 AstrBot 实例执行一次实际请求抓包，即可补齐 Dart DTO：
1. **`POST /api/v1/chat`（`enable_streaming: true`）真实 SSE 帧样本**：确认 `event` 名称、`run_id` / `session_id` / `message_id` 返回时机，以及 `reasoning`、`tool_call`、`plain`、`inline_genui`、`done` 的准确 JSON 字段名。
2. **`GET /api/v1/chat/sessions` 与 `GET /api/v1/chat/sessions/{session_id}` 真实响应体**：确认分页包装字段（如 `status` / `data` / `sessions` / `total`）、`username` 参数传递方式，以及历史消息 `parts` 的反序列化结构。
