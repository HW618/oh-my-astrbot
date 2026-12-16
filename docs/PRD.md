# Oh My AstrBot — 产品需求文档（PRD）

| 文档属性 | 内容 |
| :--- | :--- |
| **产品名称** | Oh My AstrBot |
| **版本目标** | v1.0（Android 主力交付，架构预留 iOS） / v1.1（iOS 全面适配） |
| **技术架构** | Flutter + Riverpod + Dio + GoRouter（Feature-First Clean Architecture） |
| **对接底座** | AstrBot OpenAPI v1（已对齐用户实例 `AstrBot OpenAPI v1.0.0`，共 `248` 路由，详见 [API_MAPPING.md](./API_MAPPING.md)） |
| **文档状态** | v1.2（已与 `dev` 实际实现同步；未落地项已标注） |
| **更新日期** | 2026-12-07 |
| **实现状态** | 以 [IMPLEMENTATION_STATUS.md](./IMPLEMENTATION_STATUS.md) 为准；当前 `flutter test` 65 项通过 |

---

## 0. 实现状态摘要（2026-12-07）

- **已落地并验证**：多实例连接与面板登录、7 天 JWT 静默续登、SSE 流式对话、Thinking / Tool Call、会话 CRUD、草稿与会话列表缓存、附件上传、Config / Persona / Model 切换、Artifact 预览、STT/TTS、轻运维面板、`/` 命令面板、真实接口契约测试与 CI。
- **部分落地**：断线续接仅在应用进程存活时可用；`inline_genui` 仅历史消息解析；图片仅缩略图；登录态体检为单接口粗检。
- **尚未落地**：块级 Markdown 缓存、LaTeX、图片缓存、消息离线缓存、杀进程续流、错误分类、应用锁、“仅 JWT”模式、诊断导出、签名 APK、iOS 适配。
- **本期不做**：Chat Projects、Threads、cron、知识库、多用户/成员模式。

详细的代码位置、fixture 覆盖与限制见 [IMPLEMENTATION_STATUS.md](./IMPLEMENTATION_STATUS.md)。

---

## 1. 产品背景与核心定位

### 1.1 问题背景
AstrBot 具备强大的 Agent 编排、插件体系、MCP 工具调用、Chat Projects 工作区与 RAG 知识库能力，但目前用户主要通过 **IM 平台（QQ / 微信 / Telegram 等）** 或 **WebUI** 进行交互：
- **IM 端限制**：受限于聊天软件协议，缺乏原生 AI 客户端的流式输出、代码高亮、思考过程（Thinking）折叠、工具调用透明化、Artifact 预览与独立会话管理。
- **WebUI 限制**：偏重后台配置与桌面端操作，在手机端缺乏流畅的手势交互、原生附件采集、离线草稿与多实例快捷切换体验。

### 1.2 产品定位与设计原则
- **定位**：**AstrBot 的 AI 原生移动工作台**——复刻 Claude Mobile 极简、温润、低认知负担的阅读与交互质感，释放 AstrBot 自托管 Agent 的全量能力。
- **目标用户（v1.0 首期）**：**个人 / 极客管理员用户**（使用 AstrBot Dashboard 管理员账号登录，需要在移动端完成深度对话、模型/人格切换、Artifact 预览以及轻量运维）。
- **设计原则**：
  1. **阅读优先**：大篇幅输出保持清晰排版、暖纸感配色与零视觉噪音。
  2. **透明可控**：Agent 的“思考过程”与“工具/MCP 调用”可实时感知且默认可折叠，不淹没正文。
  3. **登录态全能力与优雅降级**：客户端使用面板用户名/密码登录，服务端 JWT 默认拥有全部 OpenAPI 能力；当登录过期或返回 `401/403` 时，优先静默续登，失败则引导用户重新输入密码，不阻塞已有会话阅读。

---

## 2. 分阶段交付路线图（Milestones）

为保证全量需求在 Android 端**切实可行、按期可测**，v1.0 采用**分阶段渐进式里程碑**，每个阶段均可独立打包验证：

| 里程碑 | 核心目标 | 交付范围 |
| :--- | :--- | :--- |
| **M1（v1.0-alpha）**<br>核心对话闭环 | 跑通自托管连接、SSE 流式对话与会话管理 | • 多服务器 Profile 管理（HTTP / 自签 HTTPS 指纹确认 / 面板账号登录与 7 天 JWT 静默续登）<br>• `POST /api/v1/chat` SSE 流式渲染 + Markdown 渲染（块级缓存与语法高亮为后续工作流）<br>• Thinking 思考过程 & Tool Call/MCP 折叠卡片<br>• 侧边栏会话管理（列表/新建/重命名/删除/批量删除）<br>• 相册/拍照/文件上传（`/api/v1/file`）与图片预览 |
| **M2（v1.0-beta）**<br>Claude 质感补完 | 补齐模型人格切换、中断续传与富内容预览 | • 显式停止生成（`POST .../stop`）、断线续接流（`GET /api/v1/chat/runs/{run_id}/stream`，限于应用进程存活时）、消息编辑与重生成（`PATCH` / `POST .../regenerate`）<br>• 会话内快捷切换 Config Profile / Persona / 模型（基于 `config_id`、`SessionRuleRequest` 与重生成 `selected_provider`/`selected_model`）<br>• 轻量 Artifact 预览（HTML/SVG/Mermaid 应用内沙箱 WebView） |
| **M3（v1.0-rc）**<br>效率与运维增强 | 补齐语音交互与 AstrBot 轻运维 | • 端侧语音转文字（STT）输入与 TTS 朗读（可选增强服务端 `/api/v1/chat/transcriptions`）<br>• 轻运维面板（Bot 状态与启停、MCP/Plugin/Skill 开关、主动向 IM UMO 发消息 `POST /api/v1/im/messages`）<br>• 暖灰纸感浅色 & 深邃暗黑双主题打磨、触觉反馈 |
| **M4（v1.1）**<br>iOS 与进阶生态 | iOS 跨端扩展 + Claude 进阶特性 | • iOS 工程生成、Keychain 适配、ATS HTTPS 策略与 Cupertino 细节<br>• 可选扩展：Chat Projects 项目工作区（`/api/v1/chat/projects*`）与划词子线程（`/api/v1/chat/threads*`） |

**当前实现状态**

| 里程碑 | 状态 | 说明 |
| :--- | :--- | :--- |
| M1 | ✅ 已实现 | 连接、SSE、会话、附件主链路可用 |
| M2 | ✅ 已实现 | 停止、编辑/重生成、配置切换、Artifact 可用；断线自动补全完整回答，杀进程后下次启动可恢复 |
| M3 | ✅ 已实现 | STT/TTS、轻运维、主题与触感可用 |
| M4 | ⏳ 未开始 | iOS 未适配；Projects / Threads 未接入 |

---

## 3. 信息架构（IA）与核心页面流转

```mermaid
flowchart LR
    Launch["启动检查本地 ServerProfile"] -->|"无实例配置"| Onboarding["实例配置页 (URL / 用户名 / 面板密码)"]
    Onboarding -->|"登录与能力体检通过"| Chat["主对话工作台 (ChatScreen)"]
    Launch -->|"已有默认实例"| Chat
    Chat <-->|"左滑 / 按钮"| Drawer["会话历史抽屉 (SessionsDrawer)"]
    Chat <-->|"顶部胶囊"| Selector["Config / Persona / 模型切换弹窗"]
    Chat -->|"点击 Artifact 卡片"| Artifact["Artifact 沙箱全屏预览"]
    Drawer -->|"底部入口"| Market["插件市场 (MarketScreen)"]
    Drawer -->|"底部入口"| Ops["AstrBot 轻运维面板 (OpsPanel)"]
    Drawer -->|"底部入口"| Settings["设置与多实例管理 (SettingsScreen)"]
```

---

## 4. 功能需求详述（Functional Requirements）

### FR-01：多服务器实例配置与安全鉴权（M1）
- **功能描述**：支持添加、编辑、删除与一键切换多个 AstrBot 服务端配置（例如“家里 NAS”、“云服务器”）。
- **核心字段**：
  - 实例名称（如 `Home AstrBot`）
  - 服务器地址（支持 `http://` 内网地址与 `https://` 域名）
  - 用户名（AstrBot Dashboard 管理员账号，同时作为 `OpenApiChatRequest` 的会话所有者标识）
  - 面板密码（持久化于 Android Keystore / iOS Keychain，不落盘到 `SharedPreferences`）
  - > **登录说明**：客户端调用 `POST /api/v1/auth/login`（`username`、`password`，可选 `code` 用于 TOTP）获取 7 天有效期的 JWT。服务端对 JWT 登录态授予 `scopes=["*"]`，无需再申请或勾选 API Key Scope。
- **自签证书与内网安全策略**：
  - 默认遵循系统证书校验。
  - 当检测到自签 HTTPS 证书或域名不匹配时，弹出包含**服务器域名与证书 SHA-256 指纹**的确认弹窗；仅在用户明确勾选“信任此自签名证书”后放行该实例指纹，禁止全局跳过 SSL 校验。
- **登录态维护与能力自检**：
  - 登录成功后同时保存 JWT、过期时间与面板密码；启动时解析 JWT `exp`，未过期直接复用，过期或接口返回 `401` 时使用已保存的密码静默重新登录并重试一次。
  - 保存前探测 `GET /api/v1/chat/sessions`：`200` 表示登录态有效并展示“管理员全权限”，`401` 提示登录失效，网络/TLS 错误单独区分。
  - 若实例开启 TOTP，连接页弹出动态验证码输入框；静默续登无法提供验证码时提示用户重新登录。
  - 退出登录仅清除本地 JWT 与密码，不影响服务端会话。

### FR-02：Claude 风格流式对话引擎与断点续传（M1 + M2）
- **对话发送与流式渲染**：
  - 调用 `POST /api/v1/chat`（`OpenApiChatRequest`：传入 `message`、`username`、必填 `session_id`、可选 `config_id` / `config_name`、`enable_streaming: true`，以及 `flags`: `enable_reasoning: true`, `enable_inline_genui: true`），实时解析 SSE 流。
  - `/chat` 不接受空会话：未持有 `session_id` 时先调用 `GET /api/v1/chat/sessions/new` 取得 `session_id`（返回 `{session_id, platform_id}`），再携带该 ID 发送；直接省略会收到 `Missing key: session_id or conversation_id`。新建会话同步插入侧边栏列表。
- **Markdown 渲染（当前实现）**：
  - 支持 GFM Markdown、表格、代码块语言标识、横向滚动与一键复制。
  - **未实现**：LaTeX 公式、代码语法高亮、表格独立横向滑动容器。
  - **块级渲染缓存（计划中，v1.0 工作流 B）**：将消息拆分为“已闭合块”和“活跃尾部”，只重建末尾活跃块；当前流式增量仍会重建整条消息。
- **智能滚动、显式停止与切后台续传（M1/M2）**：
  - 流式输出期间自动跟随底部；用户主动上滑阅读历史时立即停止自动滚屏，右下角弹出“回到底部”按钮。
  - **输入法自适应**：输入框获得焦点、键盘弹出或 `/` 命令面板展开导致视口收缩时，若用户仍在底部则保持最新一条回复可见；发送成功后自动清空输入并收起键盘。
  - **显式停止**：点击停止按钮调用 `POST /api/v1/chat/sessions/{session_id}/stop` 中止服务端生成，并同步取消客户端 SSE 监听。
  - **断点续传**：SSE 断开后先用 `GET /api/v1/chat/runs/{run_id}/stream` 自动续流，继续接收服务端的思考与工具事件；续流失败（如服务端已完成并丢弃 run）再拉取 `GET /api/v1/chat/sessions/{session_id}`，以服务端已保存的历史补全回答；若 `data.is_running` 为 true，则每 2 秒轮询直至回答落盘。未完成的生成状态（profile/session/run/助手消息 id/已接收内容）会持久化，**杀进程后下次启动仍能恢复并收到完整回答**。
  - **内联恢复状态**：断流 5 秒内不展示任何连接相关文案；超过 5 秒才在助手消息的思考位显示“仍在生成，正在恢复…”，不再占用顶部 banner。只有鉴权失效或恢复最终失败才升级为显式错误。
- **消息编辑与重新生成（M2）**：
  - 长按助手消息支持：复制纯文本、复制 Markdown 原文、自由划词复制、**重新生成**（调用 `POST /api/v1/chat/sessions/{session_id}/messages/{message_id}/regenerate`，支持临时覆盖 `selected_provider` / `selected_model`）。
  - 长按用户消息支持编辑重发（`PATCH /api/v1/chat/sessions/{session_id}/messages/{message_id}`）。
- **`/` 命令面板（对齐 WebUI）**：
  - 输入框以 `/` 开头且尚未输入参数时，调用 `GET /api/v1/commands` 拉取核心与插件注册的命令，展示 `/命令`、描述、所属插件，并对 `permission=admin` 的命令标注 ADMIN；继续输入按命令名、别名、描述或插件名过滤，点选后插入 `/命令 ` 并保持焦点。
  - 同一面板附带 `GET /api/v1/skills` 的技能清单，标注“由模型自动调用”，只作参考展示，不插入输入框。

### FR-03：Agent 透明化卡片——Thinking 与 Tool Call（M1）
- **思考与工具活动组（两级折叠）**：
  - 请求时开启 `flags.enable_reasoning = true`，对结构化消息中的推理内容块（`reasoning` / `think`）单独渲染；设置为“隐藏”时不再请求 reasoning，避免无谓的 token 消耗。
  - 连续出现的思考段与工具调用归为一个活动组。流式中组头显示实时状态（`思考中…` / `正在执行 X…`），仅当前步骤展示内容；轮次结束后整组自动收成一行摘要（`思考与工具 · N 步 · 耗时 · 失败数`）。
  - 点击摘要行展开步骤列表（每步一行），点击步骤行展开思考全文或工具的输入参数（Arguments）与返回结果摘要（Result）；长 JSON 自动格式化与折叠。
  - 失败步骤自动展开并在摘要中计数；用户手动展开后本轮不再自动折叠。
  - 设置项“过程展示”提供三态：自动折叠（默认）/ 始终展开 / 隐藏；旧版“展示思考过程”开关自动迁移。

### FR-04：会话全生命周期管理（M1）
- **侧边栏抽屉（SessionsDrawer）**：
  - 调用 `GET /api/v1/chat/sessions` 加载历史会话，按“今天 / 7 天内 / 更早”分组展示。
  - 支持本地列表缓存，冷启动或弱网下秒开最近会话标题列表，后台静默刷新。
- **会话操作**：
  - 新建空白对话（可调用 `GET /api/v1/chat/sessions/new` 或清空当前会话状态由首条消息创建）。
  - 点击会话拉取 `GET /api/v1/chat/sessions/{session_id}`（支持 `page` / `page_size` 分页）恢复历史消息。
  - 重命名（`PATCH /api/v1/chat/sessions/{session_id}`，字段 `display_name`）、单个删除（`DELETE /api/v1/chat/sessions/{session_id}`）与多选批量删除（`POST /api/v1/chat/sessions/batch-delete`）。
  - 抽屉顶部提供本地关键词过滤搜索。

### FR-05：多模态附件收发（M1）
- **输入栏能力**：支持相册多选图片、相机拍照、选择本地文档/代码文件。
- **上传与下载流程**：
  - 当前实现：常规附件通过 `POST /api/v1/file` 上传，失败时回退 `POST /api/v1/files`；消息内图片以缩略图展示。
  - **未实现**：`/api/v1/files/upload/{init,chunk,complete,status,abort}` 分片上传、上传进度/取消、图片全屏双指缩放、保存到本地相册。

### FR-06：Config Profile / Persona / 模型切换（M2）
> 依据 `openapi.json` 核实：`OpenApiChatRequest` 支持 `config_id` / `config_name`，而不直接接受 `selected_model`；`selected_provider` / `selected_model` 支持在“重新生成”与“子线程”中指定；会话级人格/规则可通过 `data` scope 接口调整。

- **顶部状态胶囊**：显示当前生效的 Config Profile / Persona / 模型状态，点击弹出 BottomSheet。
- **多层级切换能力**：
  - **Config Profile 切换**（`GET /api/v1/config-profiles` / `GET /api/v1/chat/configs`）：发送对话时通过 `config_id` / `config_name` 切换整套配置组合（最原生、零副作用）。
  - **Persona 浏览与应用**：拉取 `GET /api/v1/personas`（`scope=persona`），在人格管理中查看详情（完整 `system_prompt`，不以截断写入 description），通过 `PATCH /api/v1/conversations/{conversation_id}`（`persona_id`）或 `POST /api/v1/sessions/rules`（`scope=data`）应用到当前会话。无会话时须显式失败或标记 pending，不得伪造成功。
  - **Persona 创建 / 编辑 / 删除（能力门控）**：列表页提供创建入口，详情页提供编辑与删除（`default` 人格不提供删除）；编辑器字段对齐网页端：`persona_id`（仅创建可填且唯一）、`system_prompt`（必填，至少 10 个字符）、`custom_error_message`（可选）、`begin_dialogs` 成对预设对话，以及工具/连接器（插件工具、MCP 工具）与 Skills 选择（全部 / 部分 / 不使用；按来源分组并支持成员子集，保留旧版名称选择与未列出的已保存项）。`tools`/`skills` 保留 `null`、`[]`、旧版字符串与 `SourceSelectionGroup` 线格式；更新时保留 `folder_id` 等隐藏字段。写入口仅在 OpenAPI 路由声明完整写方法（集合 `POST` 与更新/删除 `PUT`/`DELETE`），或 OpenAPI 不可用而 `OPTIONS /api/v1/personas` 的 `Allow` 明确含 `POST` 时开放；无法确认时视为未知并保持只读；写操作收到 403/404/405 时降级只读。删除需二次确认；写失败不得本地伪造成功。默认模型不属于 Persona 字段（由 Config Profile 管理），本期不修改。
  - **单次重生成换模型**：在“重新生成”菜单中拉取 `GET /api/v1/providers` 与 `GET /api/v1/provider-sources/{source_id}/models`（`scope=provider`），直接传入 `selected_provider` 与 `selected_model` 对比不同模型回答。

### FR-07：轻量 Artifact 沙箱预览（M2）
- **识别规则**：自动识别助手消息中的完整 HTML、SVG、Mermaid 流程图或单页前端代码片段，在消息内生成独立的 **Artifact 卡片**（含标题、类型图标与“预览”按钮）。历史消息中的 `inline_genui` 片段也会转为 Artifact；**流式事件中的内联视图尚未专门映射**。
- **沙箱预览页**：
  - 使用 `webview_flutter` 在隔离容器中全屏渲染，支持“预览 / 源码”双 Tab 切换、全屏旋转与一键导出/分享代码文件。
  - **安全限制**：禁用不必要的敏感原生桥接，拦截未知外部 App Scheme 跳转。

### FR-08：语音交互与 AstrBot 轻运维面板（M3）
- **语音输入（STT）与朗读（TTS）**：
  - 输入栏右侧无文字时显示麦克风按钮，**默认集成端侧系统语音识别（STT）与端侧 TTS**，识别文本填入输入框供确认/直接发送。
  - *注：服务端 `POST /api/v1/chat/transcriptions` 在 OpenAPI 中无 `x-astrbot-scope` 标记（可能受限于 WebUI JWT 鉴权），仅作为可选增强项，不阻塞端侧 STT 闭环。*
- **AstrBot 轻运维面板（`OpsPanel`）**：
  - **Bot 状态管理**（`scope=bot`）：`GET /api/v1/bots`、`GET /api/v1/bots/stats`、`PATCH /api/v1/bots/{bot_id}/enabled`、`POST /api/v1/bots/{bot_id}/test`。
  - **MCP Server 管理**（`scope=mcp`）：`GET /api/v1/mcp/servers`、`PATCH /api/v1/mcp/servers/{server_name}/enabled`、`POST /api/v1/mcp/servers/{server_name}/test`。
  - **Plugin 插件管理**（`scope=plugin`）：`GET /api/v1/plugins`、`GET /api/v1/plugins/failed`、`PATCH /api/v1/plugins/{plugin_id}/enabled`、`POST /api/v1/plugins/{plugin_id}/reload`。
  - **插件市场（P0）**：会话抽屉底部独立菜单“插件市场”（位于“轻运维”上方）；`GET /api/v1/plugins/market` 浏览、搜索、分类与排序，详情展示作者、下载量、仓库与兼容性；`POST /api/v1/plugins/install/github` 安装，成功后刷新 `/plugins` 对账（`market_plugin_id` → `repo` → `root_dir_name`，最多重试 2 次，禁止用展示名匹配）；已安装条目支持单插件更新、启停、README 与卸载（默认保留配置/数据）。市场 JSON 按实例落盘缓存并在 isolate 解析；安装为同步长请求，超时只显示“结果未知”，不本地标记成功。Ops 插件 Tab 保留“发现更多插件”作为次级入口。
  - **Skill 管理**（`scope=skill`）：`GET /api/v1/skills`、`PATCH /api/v1/skills/{skill_name}`。
  - **主动 IM 消息推送**（`scope=im`）：调用 `GET /api/v1/im/bots` 选择机器人、填写目标 `umo` 与内容，通过 `POST /api/v1/im/messages` 主动发送 IM 消息。

---

## 5. 视觉与交互规范（对标 Claude Mobile）

- **配色系统**：
  - **浅色模式（默认推荐）**：暖纸米白背景（`#FAF9F5`）、浅米灰卡片底色（`#F3F1EA`）、赤陶橙品牌点缀色（`#D97757`）、高可读深炭黑正文。
  - **深色模式**：深暖炭黑背景（`#1A1917`）、柔和灰阶表面（`#242320`），避免纯黑刺眼。
- **输入体验**：底部悬浮圆角输入胶囊，随换行自适应增高（最高 5 行后内部滚动）；发送/停止状态平滑动画切换，关键交互节点搭配轻触觉反馈（HapticFeedback）。
- **未发送草稿持久化**：每个 `session_id`（含新建草稿）的未发送输入文本自动本地缓存，切换会话或误杀进程不丢失。

---

## 6. 非功能性需求（NFR）

| 维度 | 指标与约束 |
| :--- | :--- |
| **性能** | • 目标：冷启动到可交互页面 `< 1.5s`（会话列表缓存优先渲染）。<br>• 目标：流式输出期间帧率稳定；长对话（100+ 轮）使用 `ListView.builder` 虚拟化，块级 Markdown 缓存仍在计划中，尚未完成真机基线验证。 |
| **网络容错** | • 支持配置连接超时、SSE 心跳保活、断网离线提示 Banner（计划中）。<br>• 当前：SSE 断开后自动拉取会话详情补全；服务端 `is_running` 时轮询至回答落盘；未完成生成状态持久化，杀进程后下次启动恢复。 |
| **安全性** | • 面板密码与 JWT 严禁明文存入 `SharedPreferences`，必须使用 `flutter_secure_storage`（Android Keystore / iOS Keychain）。<br>• 日志脱敏：调试日志不输出密码、JWT 与 `Authorization` 头。 |
| **跨端架构** | • 所有平台相关能力（文件选择、存储、证书弹窗、WebView、语音）通过抽象接口隔离在 `core/` 与 Service 层，确保后续 `flutter build ios` 无业务层重构成本。 |

---

## 7. 联调与验证现状

接口路径、Scope 与请求体已通过 `openapi.json` 核实，详见 [API_MAPPING.md](./API_MAPPING.md)。

**已完成**

1. 使用真实 AstrBot 实例抓取并脱敏 14 类只读接口，落盘到 `test/fixtures/sanitized/`。
2. 新增 `test/fixtures/real_contract_test.dart`，覆盖会话列表/详情、新建会话、命令、配置、人格、模型、Bot、MCP、插件、Skill、IM；登录样本已抓取，认证逻辑由 `test/core/auth_service_test.dart` 覆盖。
3. 根据真实响应修正 `info_list`、`enable`/`active`/`activated`、`bot_ids`、`content.type`/`content.message`、`bots/stats.summary` 等解析差异。
4. CI 在 push / PR 执行 `flutter analyze` 与 `flutter test`。

**仍待验证**

1. `POST /api/v1/chat` 的真实 SSE 帧（当前 `chat_stream.sse` 为合成样本，需显式允许向实例发送测试消息）。
2. 停止、消息编辑、重新生成、附件上传/下载、Provider Models、会话规则与运维写操作的真实请求/错误结构。
3. 自签名 HTTPS、TOTP、401 静默续登在真机网络环境下的端到端验收。
