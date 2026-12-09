# 专家 Bot 与独立工作区设计

> 日期：2026-12-08　分支：`feat/persona-studio`　状态：待确认（仅设计，未实现）

## 背景

AstrBot 的 Persona 只有 `system_prompt`、`begin_dialogs`、`tools`、`skills`、`folder_id` 等字段，没有名字、头像、简介、模型绑定，也没有独立的文件目录。客户端目前只能读取人格列表，并用 `PATCH /conversations/{id}` 或 `POST /sessions/rules` 切换人格；`applyPersona` 还缺少接口要求的 `user_id` 查询参数，切换很可能在真实实例上失败。

本设计把这些能力组合成“专家 Bot”：

- 一套更专业的系统提示词；
- 与其它 Bot 隔离的会话空间；
- 一个由 Bot 读写的独立工作区目录；
- 固定的模型与参数（Config Profile）。

产品仅供本人使用，不做分享、广场、多人协作。

## 目标

- 在移动端完成专家 Bot 的创建、查看、编辑、复制、归档与删除。
- 每个 Bot 拥有独立会话空间；切换 Bot 不会带入其它 Bot 的历史上下文。
- 每个 Bot 拥有独立的 Chat Project 工作区，可浏览、预览、下载 Bot 生成的文件。
- 每个 Bot 绑定一个 Config Profile，聊天时固定使用该模型与参数。
- 空会话首屏展示开场白与推荐问题，进入即可开始专业任务。
- 服务端 Persona 仍是人格与能力的唯一权威；客户端只保存展示层与绑定关系。

## 非目标

- Bot 分享、导入导出、公开广场、他人订阅。
- 图片头像与自定义图片上传；v1 仅 emoji + 底色。
- 移动端编辑 `tools` / `skills`；v1 只读展示。
- 移动端向工作区上传文件；当前 Project 工作区接口只提供读取，写入由 Bot 的工具完成。
- 跨实例同步 BotCard；本地元数据按实例隔离。
- 多人协作、权限分级、审计日志。

## 已确认的产品决策

| 决策 | 结论 |
| :--- | :--- |
| 分享 | 不做 |
| 使用范围 | 仅本人 |
| Bot 元数据 | 存本地可接受 |
| 固定模型 | 可接受，通过 Config Profile 绑定 |
| 开场白 | 希望 Bot 先开口，采用本地开场白卡，不自动发消息 |
| 工具/技能 | v1 只读 |
| 规模 | 总量约 20 个，常用 10 个以内 |
| 删除影响 | 既有会话回退默认人格可接受 |
| 独立目录 | 选择文件工作区，而非仅会话分组 |

## 核心概念与关系

```mermaid
flowchart LR
    Bot["Bot（客户端概念）"] --> Card["BotCard（本地展示与绑定）"]
    Bot --> Persona["Persona（服务端人格）"]
    Bot --> Project["Chat Project（服务端工作区）"]
    Bot --> Profile["Config Profile（服务端模型）"]
    Project --> Sessions["Bot 专属会话"]
```

- **Persona**：`persona_id` 同时是显示名，保存提示词、开场对话、工具/技能白名单与文件夹。
- **BotCard**：本地卡片，保存头像、定位、开场白、推荐问题、`config_id`、`project_id`、置顶与最近使用时间。
- **Chat Project**：`workspace_type=project`，为 Bot 提供独立工作区目录；会话挂到项目后由 Agent 在该目录读写文件。
- **Config Profile**：模型与参数组合。Bot 发送消息时携带 `config_id`。

关系约束：

- Bot、Persona、Project、Config Profile 在 v1 中严格一对一。
- `persona_id` 是 BotCard 的主键；本地按实例（ServerProfile）隔离存储。
- Persona 文件夹用于 Bot 分组，跨设备同步；BotCard 不重复存分组。
- `persona_id` 创建后默认不可改；需要改名时用“复制并新建”，避免会话引用失效。

## 可行性结论

以下基于官方 `docs.astrbot.app/openapi.json` 核对；用户实例为 `AstrBot OpenAPI v1.0.0`，部分写接口与项目接口需要实例级验证。

| 能力 | 接口 | 结论 |
| :--- | :--- | :--- |
| Persona 列表/详情 | `GET /api/v1/personas`、`GET /api/v1/personas/{persona_id}` | 已具备 |
| Persona 创建/更新/删除 | `POST /api/v1/personas`、`PUT/DELETE /api/v1/personas/{persona_id}` | 官方规范具备，需实例验证 |
| Persona 文件夹/排序/移动 | `/persona-folders`、`/personas/move`、`/personas/reorder`、`/personas/tree` | 官方规范具备，需实例验证 |
| Project 创建/更新/删除 | `POST/GET/PATCH/DELETE /api/v1/chat/projects` | 官方规范具备，需实例验证 |
| 会话挂到 Project | `POST /api/v1/chat/projects/{project_id}/sessions/{session_id}` | 官方规范具备，需实例验证 |
| 工作区浏览 | `GET /api/v1/chat/projects/{project_id}/workspace/files` | 官方规范具备；`path` 为目录，`session_id` 可选 |
| 工作区读取/下载 | `/workspace/file`、`/workspace/file/download` | 只读；无上传/写入接口 |
| 会话级绑定人格 | `PATCH /api/v1/conversations/{id}?user_id=...` | 官方规范要求 `user_id`；能否在首条消息前绑定待验证 |
| 请求级模型覆盖 | `ChatRequest` 的 `provider_id` / `model` | 官方新版规范有；仓库文档记录的 v1.0.0 没有，待验证 |
| 默认系统提示开关 | `ChatRequest.flags.enable_default_system_prompt` | 官方规范具备，行为待验证 |

### 必须先验证的假设

1. 用户实例是否存在 Persona 写接口；若缺失，整个功能降级为只读，需要升级 AstrBot。
2. `GET /api/v1/chat/sessions/new` 得到的 `session_id` 能否在首条消息前通过 `PATCH /conversations/{id}?user_id=...` 绑定 `persona_id`。
3. 会话在首条消息前挂到 Project 后，Agent 是否确实使用该项目工作区。
4. Project 工作区是否按 `project_id` 独立目录；`workspace/files` 的真实响应字段与分页行为。
5. Project 标题是否允许重复；删除 Project 是否连带删除工作区文件。

验证顺序建议：先 2、3，再 1、4、5。2 和 3 决定核心体验是否成立。

## 信息架构与页面流

```mermaid
flowchart LR
    Drawer["会话抽屉"] --> List["我的专家（Bot 列表）"]
    List --> Detail["Bot 详情"]
    Detail --> Chat["Bot 聊天"]
    Detail --> Edit["编辑 Bot"]
    Detail --> Workspace["工作区"]
    Chat --> Workspace
    Chat --> Detail
    List --> Create["创建向导"]
    Create --> Detail
```

- 入口放在会话抽屉，不新增底部 Tab，避免破坏现有“单工作台”结构。
- 聊天页顶部显示当前 Bot 的头像与名称，点击回到 Bot 详情。
- 工作区入口同时出现在 Bot 详情与聊天页顶部，避免对话中找不到文件。

## 交互设计

### 1. Bot 列表

- 顶部：标题“我的专家”、搜索框、创建按钮。
- 置顶区：横向卡片或优先排序，最多 4 个。
- 分组：按 Persona 文件夹分区；无文件夹的 Bot 归入“未分组”。
- 卡片内容：emoji 头像 + 底色、名称、一句话定位、模型徽章、最近使用时间。
- 排序：最近使用优先；可在筛选菜单切换“名称 / 创建时间”。
- 空状态：说明“专家 Bot 会在独立工作区里完成任务”，主按钮“创建第一个专家”。
- 长按菜单：置顶、移动到文件夹、复制、归档、删除。
- 规模适配：20 个以内双列网格；超过 12 个自动显示搜索框并获得焦点入口。

### 2. Bot 详情

- 头部：大头像、名称、定位、模型徽章、工作区状态徽章。
- 主 CTA：“开始对话”；次 CTA：“工作区”。
- 信息区：
  - 开场白与推荐问题；
  - 能力：工具/技能数量与只读列表；
  - 工作区：文件数量、最近修改的 3 个文件、进入入口；
  - 人格：系统提示词摘要，展开可查看全文；
  - 绑定：Config Profile、Project、Persona ID。
- 底部操作：编辑、复制、移动到文件夹、归档、删除。
- 异常态：Persona 不存在时显示“待修复”，提供“重新关联 / 删除卡片”；Project 丢失时显示“重新初始化工作区”。

### 3. 创建向导

三步，可跳过，底部固定“创建”按钮。

**Step 1 身份**

- 名称（必填，2–24 字，同时作为 `persona_id`）。
- 头像：24 个 emoji 预设 + 6 个底色；不做图片上传。
- 一句话定位（必填，≤ 40 字），用于列表与详情。
- 名称冲突时就地提示，建议追加领域后缀。

**Step 2 专业**

- 领域模板：通用专家、代码、写作、研究、翻译、数据分析、自定义。
- 结构化字段：
  - 擅长什么；
  - 不处理什么；
  - 工作方法（步骤）；
  - 输出契约（格式、长度、必须包含的段落）；
  - 不确定时的处理方式。
- 实时生成 `system_prompt` 预览，可切换到纯文本编辑。
- 提示词体检：过短、含占位符、缺少输出契约、同时要求互相冲突的风格时给出警告，不阻断创建。

**Step 3 配置**

- 模型：选择 Config Profile，显示 `profile · provider · model`。
- 工作区：默认开启；说明“由 Bot 读写，手机端只读浏览”。
- 开场白：默认根据定位生成一句，可编辑。
- 推荐问题：最多 3 条，可留空。
- 上下文隔离：默认开启，说明“只使用该 Bot 自己的会话”。
- 严格纯净模式：默认关闭；开启后请求携带 `enable_default_system_prompt=false`，并在 UI 标注“可能影响工具调用，需实测”。

创建顺序：

1. `POST /personas` 创建人格；
2. 写入本地 BotCard；
3. 不立即创建 Project；首次“开始对话”或首次打开工作区时惰性创建，避免 20 个未使用的 Bot 污染 AstrBot 项目列表。

### 4. 编辑

- 身份区：头像、定位、开场白、推荐问题、置顶可改；名称只读，提供“复制并改名”。
- 专业区：编辑 `system_prompt` 与 `begin_dialogs`，保存走 `PUT /personas/{persona_id}`。
- 配置区：可换 Config Profile；切换后仅影响后续消息，历史消息不重写。
- 工作区：可“初始化 / 重新关联”，不提供删除工作区入口，避免误删文件。
- 未保存离开时拦截；保存失败保留草稿并提供重试。

### 5. 从 Bot 开聊（关键时序）

```mermaid
sequenceDiagram
    participant U as 用户
    participant A as App
    participant S as AstrBot
    U->>A: 点击“开始对话”
    A->>A: 读取 BotCard
    alt 无 project_id
        A->>S: POST /chat/projects（标题 Bot · persona_id）
        S-->>A: project_id
        A->>A: 立即持久化 project_id
    end
    A->>S: GET /chat/sessions/new?platform_id=webchat
    S-->>A: session_id
    A->>S: POST /chat/projects/{project_id}/sessions/{session_id}
    A->>S: PATCH /conversations/{session_id}?user_id=...
    Note right of A: body: persona_id
    A->>A: 写入 session→bot 映射
    A-->>U: 进入聊天，展示开场白卡
```

失败处理：

| 失败点 | 处理 |
| :--- | :--- |
| Project 创建失败 | 仍允许聊天，工作区标记“未初始化”，详情页可重试 |
| 会话创建失败 | 阻断进入，提示重试；不创建空 Bot 会话 |
| 挂载 Project 失败 | 仍进入聊天，顶部提示“本次未使用工作区” |
| 绑定 Persona 失败 | 仍进入聊天，但首屏提示“本次可能使用默认人格”，并提供重试 |
| Config Profile 不存在 | 发送时不带 `config_id`，提示“模型已回退默认” |

幂等要求：

- `project_id` 一旦拿到立即落盘；重试不得重复创建项目。
- 启动时若 `project_id` 失效，按标题 `Bot · <persona_id>` 查找唯一项目并重新关联；匹配到多个时取最近创建并提示。
- `session_id` 与 Bot 的映射在进入聊天前写入，确保会话列表能归组。

### 6. Bot 聊天

- 顶部：Bot 头像、名称、模型徽章、工作区图标；点击进入详情或工作区。
- 空会话首屏：
  - 本地开场白卡（BOT 样式，但不是服务端历史消息）；
  - 最多 3 个推荐问题，点击填入输入框，不自动发送；
  - 提示“这是 {name} 的独立空间”。
- 会话内切换：顶部“新对话”创建同一 Bot 的新会话；切换 Bot 必须新建会话，禁止复用其它 Bot 的会话。
- 历史消息：只展示当前 Bot 的会话；其它会话仍可在总会话抽屉查看，并标注所属 Bot。
- 发送：携带 `config_id`；若实例支持请求级 `provider_id`/`model`，作为 Config Profile 失效时的回退。
- 生成结束：若检测到工具调用且工作区已启用，顶部工作区图标显示“可能已更新”，用户点击时刷新。

### 7. 开场白

- 开场白保存在 BotCard；创建时可选同步写入 `begin_dialogs`，让模型知道这段对话已经发生。
- 渲染规则：
  - 仅当服务端历史为空时展示；
  - 若历史首条助手消息与开场白完全相同，隐藏本地卡，避免重复；
  - 不自动向服务端发送消息，不消耗 token，不污染历史。
- 推荐问题只填入输入框，不自动发送，避免误触产生费用。
- v1.1 可增加“重新生成开场白”，仍为本地预览后保存。

### 8. 工作区

- 入口：Bot 详情“工作区”、聊天页顶部文件夹图标。
- 顶部：Bot 名称、返回、刷新、面包屑路径。
- 列表：文件夹优先，其次文件；展示名称、大小、修改时间；文件夹可进入，支持下拉刷新。
- 文件操作：
  - 文本 / Markdown / 代码：应用内预览，支持复制与分享；
  - 图片：应用内预览；
  - 其它类型：下载并通过系统分享打开。
- 只读说明：固定提示“工作区由 Bot 创建和修改，手机端只读”。
- 空状态：展示示例指令“帮我在工作区创建一份 notes.md，整理这次讨论”。
- 错误态：
  - 404：工作区未初始化，提供“初始化工作区”；
  - 403：提示当前账号无权访问；
  - 路径错误：回到根目录，不拼接任意用户输入路径。
- 安全：只使用服务端返回的相对路径；拒绝包含 `..` 的路径；下载文件名做净化。

### 9. 归档与删除

- “归档”：仅移除 Bot 列表可见性，保留 Persona、Project 与文件；可从“已归档”恢复。
- “删除”弹出三选一：
  1. 仅移除卡片（保留人格与工作区）；
  2. 删除人格（工作区保留，会话回退默认人格）；
  3. 彻底删除（人格 + 项目 + 卡片，明确警告工作区文件可能一并删除）。
- 默认选中“仅移除卡片”，破坏性操作需要二次确认。
- 删除后本地卡片保留 tombstone 30 天，避免同名 `persona_id` 复用时旧元数据复活。

### 10. 异常与降级

| 场景 | 行为 |
| :--- | :--- |
| 实例不支持 Persona 写接口 | 列表/详情可用，创建/编辑按钮禁用并提示升级 AstrBot |
| 实例不支持 Project 接口 | 工作区入口隐藏，Bot 退化为“人格 + 模型” |
| Project 被 WebUI 删除 | 详情显示“工作区丢失”，可重新初始化；不自动重建 |
| Persona 被 WebUI 删除 | 卡片进入“待修复”，会话回退默认人格 |
| Config Profile 被删除 | 模型徽章显示“已失效”，发送回退默认模型 |
| 离线 | 列表读缓存；创建/编辑/工作区显示离线提示，不排队写入 |
| 401 | 走现有静默续登；失败则引导重新登录，不丢失本地卡片 |

## 功能需求

### FR-B01 Bot 列表

- 展示 Persona 对应的 BotCard；没有卡片的 Persona 自动生成默认卡片（✨ + 定位取提示词首句）。
- 支持搜索名称与定位；支持文件夹筛选、置顶、最近使用排序。
- 验收：20 个 Bot、5 个文件夹时首屏可滚动流畅；搜索 200ms 内出结果；无网络时展示缓存并标注离线。

### FR-B02 创建 Bot

- 三步向导，必填项校验；名称冲突、提示词过短、无输出契约有明确提示。
- 创建成功后进入详情，列表立即可见。
- 验收：弱网下保存失败保留输入；重试不重复创建 Persona；返回键拦截未保存修改。

### FR-B03 编辑 Bot

- 可编辑提示词、开场白、推荐问题、头像、定位、模型绑定。
- 名称只读；“复制并改名”创建新 Persona 与新卡片，不复制工作区文件。
- 验收：保存后详情与聊天页同步更新；服务端失败时回滚 UI 并提示。

### FR-B04 归档与删除

- 三种删除范围清晰可选；破坏性操作二次确认。
- 验收：仅移除卡片不调用服务端删除；彻底删除后列表、详情、会话映射均清理；tombstone 不复活。

### FR-B05 文件夹与排序

- 使用 Persona 文件夹；支持新建、重命名、删除、移动 Bot、排序。
- 验收：WebUI 修改文件夹后，客户端刷新可见；空文件夹可删除。

### FR-B06 模型绑定

- Bot 绑定 Config Profile；聊天请求携带 `config_id`。
- 详情显示 `profile · provider · model`；失效时显示降级状态。
- 验收：切换 Bot 后请求使用对应 `config_id`；Profile 缺失时不发送无效 ID。

### FR-B07 开聊与人格绑定

- 首次开聊惰性创建 Project，创建会话、挂载项目、绑定人格，再进入聊天。
- 任一步失败按第 5 节降级，不阻断阅读与发送。
- 验收：连续点击“开始对话”不产生重复 Project；绑定失败有可见提示与重试入口；首条消息尽量使用 Bot 人格。

### FR-B08 开场白与推荐问题

- 空会话展示本地开场白；推荐问题只填入输入框。
- 验收：重新进入空会话不重复叠加；有历史时不展示；离线可用。

### FR-B09 工作区浏览

- 列出目录与文件，支持进入子目录、返回上级、刷新。
- 验收：空目录、加载失败、404 均有明确状态；路径不可越界。

### FR-B10 工作区文件预览与下载

- 文本/Markdown/代码/图片应用内预览；其它类型下载分享。
- 验收：大文件有大小上限与提示；下载失败可重试；文件名安全净化。

### FR-B11 对账与修复

- 启动或下拉刷新时合并服务端 Persona 与本地卡片。
- 验收：服务端新增 Persona 自动出现；删除的进入待修复；`project_id` 失效可按标题找回唯一项目。

### FR-B12 能力探测与只读降级

- 首次进入“我的专家”探测写接口；404/405 时切换只读模式并缓存结果。
- 验收：只读模式下不出现可点击的创建/编辑入口；升级服务端后可手动重新探测。

## 数据模型

```json
{
  "schemaVersion": 1,
  "personaId": "代码评审专家",
  "avatarEmoji": "🧑‍💻",
  "avatarColor": "#3B6E5A",
  "tagline": "只做代码审查，不给泛泛建议",
  "greeting": "把 diff 或文件发我，我会按风险等级给出审查结论。",
  "starterPrompts": ["审查这段 diff", "找出潜在的空指针", "评估这次重构的风险"],
  "configId": "profile_xxx",
  "configName": "Claude 代码专用",
  "projectId": "project_xxx",
  "projectTitle": "Bot · 代码评审专家",
  "workspaceEnabled": true,
  "pureMode": false,
  "pinned": true,
  "lastUsedAt": "2026-12-08T10:00:00Z",
  "createdAt": "2026-12-08T09:00:00Z",
  "status": "active"
}
```

- 存储：按 ServerProfile 隔离的本地 JSON，复用现有 `SessionCache` / `DraftRepository` 的仓储模式；写入采用整体替换，避免半写。
- `status`：`active` / `archived` / `orphaned` / `tombstone`。
- 会话映射单独存 `sessionId → personaId`，用于会话抽屉标注与 Bot 会话过滤。
- 不缓存 `system_prompt` 全文作为权威；仅缓存摘要与 `updated_at` 用于展示。

## API 映射

| 用途 | 方法与路径 | 备注 |
| :--- | :--- | :--- |
| 人格列表 | `GET /api/v1/personas?scope=persona` | 现有实现；真实字段可能只有 `persona_id` / `system_prompt` |
| 人格详情 | `GET /api/v1/personas/{persona_id}` | 编辑器加载全文 |
| 创建人格 | `POST /api/v1/personas` | Body: `PersonaRequest` |
| 更新人格 | `PUT /api/v1/personas/{persona_id}` | 名称变更需实测 |
| 删除人格 | `DELETE /api/v1/personas/{persona_id}` | 会话回退默认人格 |
| 文件夹树 | `GET /api/v1/personas/tree` | 列表分组 |
| 文件夹 CRUD | `/api/v1/persona-folders` | 新建/重命名/删除 |
| 移动/排序 | `POST /api/v1/personas/move`、`/personas/reorder` | 可选 |
| 项目列表/创建 | `GET/POST /api/v1/chat/projects` | 标题 `Bot · <persona_id>` |
| 项目更新/删除 | `PATCH/DELETE /api/v1/chat/projects/{project_id}` | 删除前警告 |
| 项目会话 | `GET /api/v1/chat/projects/{project_id}/sessions` | 反查归属 |
| 挂载会话 | `POST /api/v1/chat/projects/{project_id}/sessions/{session_id}` | 首条消息前 |
| 工作区列表 | `GET .../workspace/files?path=&session_id=` | 只读 |
| 工作区读取 | `GET .../workspace/file?path=` | 预览 |
| 工作区下载 | `GET .../workspace/file/download?path=` | 分享 |
| 新建会话 | `GET /api/v1/chat/sessions/new?platform_id=webchat` | 现有实现 |
| 绑定人格 | `PATCH /api/v1/conversations/{id}?user_id={username}` | **现有实现缺 `user_id`** |
| 发送消息 | `POST /api/v1/chat` | `config_id`；可选 `provider_id`/`model` |
| 请求标记 | `flags.enable_default_system_prompt` | 严格纯净模式使用 |
| 模型列表 | `GET /api/v1/config-profiles` | 真实列表在 `data.info_list` |

## 状态与一致性

- 创建顺序：先 Persona，后本地卡片；本地写失败时，下次进入列表把无卡片的 Persona 自动补卡。
- 项目创建：先服务端，后本地；拿到 `project_id` 立即落盘，失败不留半成品。
- 项目找回：标题 `Bot · <persona_id>` 精确匹配；多个匹配取最新并提示“存在重复工作区”。
- 并发编辑：以最后一次保存为准；服务端 `updated_at` 与本地摘要不一致时提示“WebUI 已修改，是否覆盖”。
- 删除人格：先删服务端，成功后清理卡片与会话映射；失败不改本地。

## 非功能要求

- 性能：20 个 Bot 的列表首屏不等待网络；Persona 与文件夹并行请求；工作区按需加载。
- 安全：沿用 JWT，不新增密钥；工作区路径只接受服务端返回值；拒绝 `..` 与绝对路径；破坏性操作二次确认。
- 离线：列表、详情、开场白可读；写操作明确失败，不静默排队。
- 可访问性：头像 emoji 有语义标签；模型徽章与工作区状态不只靠颜色区分；点击区域不小于 44dp。
- 一致性：所有 Bot 入口共享同一本地仓储，避免列表、详情、聊天三处状态漂移。

## 里程碑

### v1（本期）

- Bot 列表、详情、创建、编辑、复制、归档、删除。
- Persona 文件夹、搜索、置顶、最近使用。
- Config Profile 绑定与失效降级。
- 惰性创建 Project、会话挂载、人格绑定与失败降级。
- 本地开场白与推荐问题。
- 工作区浏览、文本/图片预览、下载分享。
- 能力探测与只读降级。

### v1.1

- 工作区“聊天结束自动刷新”与工具写入提示。
- 提示词模板扩充、提示词体检报告。
- Bot 导入/导出（仅本人迁移用，不做分享链接）。
- 每 Bot 使用统计与最近文件聚合。

### 不做

- 公开 Bot 广场、分享链接、他人安装。
- 图片头像、语音人格、主动推送。
- 移动端编辑 tools/skills、上传工作区文件。

## 风险与待验证

| 风险 | 影响 | 应对 |
| :--- | :--- | :--- |
| 实例缺少 Persona 写接口 | 功能不可用 | 启动探测；只读降级；提示升级 AstrBot |
| 首条消息前无法绑定人格 | 首条回复不是专家人格 | 优先验证；准备“发送后立即绑定”降级并明确提示 |
| Project 工作区行为与规范不一致 | 工作区为空或串目录 | 真实实例验证；失败隐藏工作区入口 |
| 20 个 Project 污染 WebUI | 管理负担 | 惰性创建；归档时保留项目但不新建 |
| 删除 Project 连带删除文件 | 数据丢失 | 默认不删项目；彻底删除需二次确认 |
| `persona_id` 命名限制未知 | 创建失败 | 客户端校验长度与字符；错误就地提示 |
| 严格纯净模式破坏工具调用 | Bot 变“笨” | 默认关闭；开启前提示并可一键恢复 |
| 当前 `applyPersona` 缺 `user_id` | 人格切换失败 | 作为本功能的前置修复项 |

## 验收清单

- [ ] 创建 20 个 Bot 后，列表搜索、文件夹筛选、置顶与最近使用均正确。
- [ ] 创建 Bot 后重启应用，卡片、头像、定位、模型绑定完整保留。
- [ ] 从 Bot 开聊连续点击两次，只产生一个 Project 与一个会话。
- [ ] 首条消息使用绑定的人格；绑定失败时首屏有明确提示与重试。
- [ ] 切换 Bot 不会带入其它 Bot 的会话或工作区。
- [ ] 空会话展示开场白且不重复；有历史后不再展示。
- [ ] Bot 在工作区创建文件后，手机端可看到并预览/下载。
- [ ] 工作区路径包含 `..` 时被拒绝，不发起请求。
- [ ] 删除人格后，相关会话回退默认人格，Bot 进入待修复。
- [ ] 只读实例下所有写入口禁用，且不会误报成功。
