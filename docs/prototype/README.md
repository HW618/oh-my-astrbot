# Oh My AstrBot · 原型实现说明

本文件是 `index.html` 高保真原型与 Flutter 实现之间的交接说明。原型用于锁定信息架构、视觉语言与关键交互，不包含真实网络请求。

> **鉴权差异**：原型连接页仍展示旧的 API Key 字段。Flutter 实现已改为 Dashboard 用户名 + 面板密码登录，并以 7 天 JWT 静默续登（见根目录 [README](../../README.md) 的“鉴权模型”）。

原型的设计工作区位于 Open Design 项目 `Oh My AstrBot`（项目 ID：`oh-my-astrbot`，本地数据目录：`~/Library/Application Support/Open Design/namespaces/release-stable/data/projects/oh-my-astrbot`）。本目录中的 `index.html` 是仓库内的实现基线，并同步到该 Open Design 项目；若继续调整视觉，请在 Open Design 与仓库之间保持同步。

## 1. 参考来源

- 产品需求：[`docs/PRD.md`](../PRD.md)：FR-06“Config Profile / Persona / 模型切换”与人格写能力门控，以及 v0.3.0 的 FR-09“应用图标与品牌资产”、FR-10“配置管理——AI 配置与插件配置”与本地 FIFO 排队条目。
- 接口映射：[`docs/API_MAPPING.md`](../API_MAPPING.md) §2.4“模型、人格与配置切换”。
- v0.3.0 封板设计：[`2026-12-30-v0.3.0-release-design.md`](../superpowers/specs/2026-12-30-v0.3.0-release-design.md)。
- v0.3.0 客户端契约：[`2026-12-30-v0.3.0-client-contracts.md`](../superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)。
- 接口映射（v0.3.0）：[`docs/API_MAPPING.md`](../API_MAPPING.md) §2.6“配置管理与模型刷新”；配置管理接口已按 AstrBot `4.30.5`（调研快照 `4a7cd5f`）的 `config_profiles.py`、`plugins.py`、`config_service.py`、`core/config/default.py` 与 Web Dashboard 配置面板核对。
- 人格管理设计：[`2026-12-15-persona-management-design.md`](../superpowers/specs/2026-12-15-persona-management-design.md)。
- 实现状态：[`docs/IMPLEMENTATION_STATUS.md`](../IMPLEMENTATION_STATUS.md)。
- Flutter 实现：
  - [`persona_list_screen.dart`](../../lib/features/persona_manager/presentation/persona_list_screen.dart)
  - [`persona_detail_screen.dart`](../../lib/features/persona_manager/presentation/persona_detail_screen.dart)
  - [`persona_editor_screen.dart`](../../lib/features/persona_manager/presentation/persona_editor_screen.dart)
  - [`persona_capabilities_editor.dart`](../../lib/features/persona_manager/presentation/persona_capabilities_editor.dart)
- 设计系统：Open Design `Claude (Anthropic)`（暖纸底、赤陶点缀、衬线标题）。
- 原型入口：[`index.html`](index.html)。

## 2. 如何查看

在 Open Design 中打开项目 `Oh My AstrBot`，预览 `index.html`；也可以直接用浏览器打开。页面为单文件，无构建步骤。左侧 Inspector 用于切换屏幕、插件市场演示、人格写权限与人格管理状态，以及 v0.3.0 演示状态。设备框固定为 390 × 844，桌面展示时按 2× 导出 780 × 1690 PNG 截图。

### 2.1 深链接

旧页面与状态深链接保持不变：

```text
index.html#connect      实例连接与 Scope 体检
index.html#chat         对话工作台
index.html#drawer       会话抽屉（底部：人格管理 / 插件市场 / 轻运维 / 配置管理 / 设置）
index.html#selector     Config / Persona / Model 切换
index.html#artifact     Artifact 预览
index.html#source       Artifact 源码 Tab
index.html#market       插件市场
index.html#ops          轻运维
index.html#settings     设置
index.html#cert         自签名证书确认
index.html#empty        空对话
index.html#stopped      已停止生成
index.html#im           发送 IM 消息
index.html#dark         深色主题对话
```

新增人格管理深链接：

```text
index.html#personas             人格列表（可写）
index.html#persona-detail       人格详情（严谨分析师）
index.html#persona-create       创建人格编辑器
index.html#persona-editor       编辑人格编辑器
index.html#persona-capabilities 编辑器 + filesystem 能力分组弹窗
index.html#persona-delete       删除人格二次确认
index.html#persona-readonly     只读门控列表
index.html#persona-unknown      未知门控列表
index.html#persona-orphan       奇数预设对话 / 孤儿消息状态
index.html#persona-empty        空人格列表
index.html#persona-no-results   无搜索结果
```

新增 v0.3.0 深链接：

```text
index.html#app-icon               应用图标概念板
index.html#config-manager         配置管理入口页（抽屉：轻运维与设置之间）
index.html#configs                AI 配置（配置管理 / 设置子页 · Config Profile）
index.html#config-runtime         Agent 执行器切换确认（agent.runtime / runtime_defaults）
index.html#config-plugins         插件配置列表（配置管理 / 轻运维 / 设置快捷入口）
index.html#config-plugins-empty   插件列表空态（没有已安装插件）
index.html#config-2fa             受保护 TOTP 路径 2FA step-up（示例；AI 保存不触发）
index.html#config-2fa-error       2FA 验证码错误
index.html#config-discard         未保存修改离开确认（1 项未保存）
index.html#config-forbidden       配置无权限（403 只读）
index.html#config-unsupported     配置接口不支持（404 / 405）
index.html#config-unknown         配置能力未知
index.html#config-empty           Config Profile 空态
index.html#plugin-config          插件配置 Schema 表单（canonical PUT /plugins/config）
index.html#plugin-empty           插件无可配置项
index.html#plugin-error           插件保存后热重载失败（已保存但重载失败）
index.html#model-refresh          模型刷新（部分失败）
index.html#model-refresh-success  模型刷新成功
index.html#model-refresh-failed   模型刷新失败
index.html#model-stale            当前模型失效
index.html#regen                  重新生成弹窗
index.html#regen-stale            重新生成 · 当前模型失效
index.html#queue                  运行中 + FIFO 队列
index.html#queue-paused           停止后队列暂停
index.html#queue-coldstart        冷启动恢复暂停
index.html#queue-edit             编辑队列项
index.html#queue-uploading        附件上传中
index.html#more                   对话更多菜单（新建 / 会话列表 / 轻运维 / 设置）
```

### 2.2 截图

静态评审图位于 `screenshots/`，均为 780 × 1690 PNG：

- 连接实例：`screenshots/connect.png`
- 对话工作台：`screenshots/chat.png`
- 会话抽屉（底部：人格管理 / 插件市场 / 轻运维 / 配置管理 / 设置）：`screenshots/sessions.png`
- 配置切换：`screenshots/config.png`
- Artifact 预览：`screenshots/artifact.png`
- 插件市场：`screenshots/market.png`
- 轻运维：`screenshots/ops.png`
- 轻运维 · 插件页签（插件配置入口）：`screenshots/ops-plugin.png`
- 设置（配置管理分组：AI 配置 / 插件配置 / 系统与安全排除）：`screenshots/settings.png`
- 深色主题：`screenshots/dark.png`
- 证书确认：`screenshots/certificate.png`
- 空对话：`screenshots/empty.png`
- 人格列表：`screenshots/persona-list.png`
- 人格详情：`screenshots/persona-detail.png`
- 创建人格：`screenshots/persona-create.png`
- 能力分组弹窗：`screenshots/persona-capabilities.png`
- 只读门控：`screenshots/persona-readonly.png`
- 删除确认：`screenshots/persona-delete.png`

v0.3.0 增量界面截图（780 × 1690 PNG）：

- 应用图标概念板：`screenshots/app-icon.png`
- 配置管理入口页：`screenshots/config-manager.png`
- AI 配置：`screenshots/config-ai.png`
- Agent 执行器切换确认：`screenshots/config-runtime.png`
- 受保护 TOTP 路径 2FA 示例：`screenshots/config-2fa.png`
- 2FA 验证码错误：`screenshots/config-2fa-error.png`
- 放弃未保存修改确认：`screenshots/config-discard.png`
- 无权限只读：`screenshots/config-forbidden.png`
- 版本不支持：`screenshots/config-unsupported.png`
- 插件配置列表：`screenshots/config-plugins.png`
- 插件列表空态：`screenshots/config-plugins-empty.png`
- 插件 Schema 表单（canonical API + 独立日志级别）：`screenshots/plugin-config.png`
- 插件热重载失败（已保存但重载失败）：`screenshots/plugin-error.png`
- 模型刷新（部分失败）：`screenshots/model-refresh.png`
- 当前模型失效：`screenshots/model-stale.png`
- 重新生成 · 模型失效：`screenshots/regen-stale.png`
- 本地排队：`screenshots/queue.png`
- 队列暂停：`screenshots/queue-paused.png`
- 冷启动恢复：`screenshots/queue-coldstart.png`
- 编辑队列项：`screenshots/queue-edit.png`
- 附件上传中：`screenshots/queue-uploading.png`
- 对话更多菜单：`screenshots/more.png`

插件市场在 `index.html` 中是独立页面（`#market`），入口位于会话抽屉底部菜单“插件市场”，排在“轻运维”上方；完整设计板为 `plugin-market.html`，覆盖市场列表、搜索、详情、安装确认 / 进行中 / 成功、会话菜单入口与深色已安装详情，截图前缀为 `screenshots/market-*.png`。

## 3. 设计令牌

| 角色 | 浅色 | 深色 |
| :--- | :--- | :--- |
| 页面底色 | `#FAF9F5` | `#1A1917` |
| 深层底色 | `#F5F4ED` | `#141413` |
| 卡片 | `#FFFFFF` | `#242320` |
| 柔和表面 | `#F3F1EA` | `#2B2A27` |
| 正文 | `#141413` | `#F7F4EC` |
| 次级正文 | `#3D3D3A` | `#D8D4C9` |
| 弱化文字 | `#6E6C66` | `#A8A49A` |
| 分割线 | `#E8E6DC` | `#34322E` |
| 品牌 / 主操作 | `#C96442` | `#D97757` |
| 成功 | `#3F7A5A` | `#8BB99F` |
| 警告 | `#96652B` | `#D8AC6D` |
| 危险 | `#B53333` | `#E0857E` |

字体角色：

- 标题：`Iowan Old Style / Charter / Songti SC / Georgia` 衬线，字重 500。
- 正文与 UI：`SF Pro Text / PingFang SC / Noto Sans SC / system-ui`。
- 数字、路径、工具名：`SF Mono / JetBrains Mono / Menlo`。

圆角：卡片 16–19px，输入胶囊 23px，底部 Sheet 26px，设备屏幕 44px；人格头像为 38px 圆形，人格卡片延续暖纸卡片层级。强调色仅用于主操作、选中态与关键提示；不使用冷灰作为页面主色。

v0.3.0 不新增视觉令牌；应用图标概念与新增界面均复用上表角色，深色场景只通过 Android monochrome / themed icon 表达轮廓。

## 4. 屏幕与 Flutter 映射

| 原型 | 实际路由 | Flutter 主要组件 | 关键接口 |
| :--- | :--- | :--- | :--- |
| 连接实例 | `/connect` | `ConnectPage`、证书信任弹窗 | 连接探测 `GET /api/v1/chat/sessions`；登录 `POST /api/v1/auth/login` |
| 对话工作台 | `/chat`、`/chat/:sessionId` | `ChatScreen`、`MessageListView`、`MessageView`、`ThinkingCard`、`ToolCallCard`、`Composer`、`CommandPalette` | `POST /api/v1/chat`、`GET /api/v1/chat/runs/{run_id}/stream`、`POST /api/v1/chat/sessions/{session_id}/stop`、`GET /api/v1/commands` |
| 会话抽屉 | Drawer / 页面内抽屉 | `SessionsDrawer` | `GET /api/v1/chat/sessions`、`PATCH/DELETE /api/v1/chat/sessions/{session_id}`、`POST /api/v1/chat/sessions/batch-delete` |
| 配置切换 | BottomSheet | `ChatConfigSheet`、`RegenerateSheet` | `GET /api/v1/config-profiles`、`GET /api/v1/personas`、`GET /api/v1/providers`、`POST /api/v1/sessions/rules` |
| Artifact 预览 | `/artifact` | `ArtifactScreen`、`ArtifactCard` | 消息内代码块 / 历史 `inline_genui` 识别；本地预渲染，无独立文件接口 |
| 插件市场 | `/market` | `PluginMarketScreen`、`PluginDetailScreen` | `GET /api/v1/plugins/market`、`POST /api/v1/plugins/install/github`；入口在会话抽屉，位于轻运维上方 |
| 轻运维 | `/ops` | `OpsPanelScreen`、`ImMessageSheet` | `GET /api/v1/bots`、`/mcp/servers`、`/plugins`、`/skills`、`POST /api/v1/im/messages` |
| 配置管理 | `/config-manager` | `ConfigManagerScreen` | 提供 AI 配置与插件配置入口；无独立接口，按子页加载能力状态 |
| 设置 | `/settings` | `SettingsScreen` | 本地安全存储；实例切换、证书信任、偏好设置 |

### 4.1 插件市场原型

| 原型画面 | 建议的 Flutter 落点 | 关键接口 |
| :--- | :--- | :--- |
| 市场列表 / 搜索 | `lib/features/market/presentation/market_screen.dart` | `GET /api/v1/plugins/market` |
| 插件详情 / 安装确认 | `market_detail_screen.dart`、`install_confirm_sheet.dart` | `POST /api/v1/plugins/install/github` |
| 安装进行中 / 结果 | `install_progress_sheet.dart` | 同一安装请求；成功后 `GET /api/v1/plugins` 对账 |
| 已安装详情 / 更新 / 卸载 | `lib/features/ops_panel/`（扩展现有插件详情） | `POST /plugins/{id}/update`、`DELETE /plugins/{id}`、`GET /plugins/{id}/readme` |

### 4.2 人格管理屏幕映射

| 原型画面 / 状态 | 建议的 Flutter 落点 | 关键接口与数据 |
| :--- | :--- | :--- |
| 人格列表、搜索与空状态 | `lib/features/persona_manager/presentation/persona_list_screen.dart` | `GET /api/v1/personas`；需要目录结构时使用 `GET /api/v1/personas/tree`；列表来自唯一 `PersonaCatalog` |
| 人格详情、应用与删除入口 | `lib/features/persona_manager/presentation/persona_detail_screen.dart` | 直接读取目录中的完整人格字段；应用使用 `PATCH /api/v1/conversations/{conversation_id}`（`persona_id`）或 `POST /api/v1/sessions/rules` |
| 创建 / 编辑人格 | `lib/features/persona_manager/presentation/persona_editor_screen.dart` | 创建 `POST /api/v1/personas`；更新 `PUT /api/v1/personas/by-id`，404/405 时回退 `PUT /api/v1/personas/{persona_id}` |
| 能力选择与分组弹窗 | `lib/features/persona_manager/presentation/persona_capabilities_editor.dart` | `GET /api/v1/tools`、`GET /api/v1/skills`；工具筛选 `origin` 为 `plugin` / `mcp`，技能筛选 `source` 为 `local` / `plugin` |
| 删除确认 | `persona_detail_screen.dart` 的确认弹窗 | `DELETE /api/v1/personas/by-id?persona_id=...`，404/405 时回退 `DELETE /api/v1/personas/{persona_id}`；默认人格不提供删除 |
| 写能力探测 | 人格目录或独立 capability 状态 | 优先读取 `GET /api/v1/openapi.json`；回退 `OPTIONS /api/v1/personas`。写操作返回 403/404/405 时降级为只读 |

人格管理入口有两个：

- 会话抽屉底部菜单在“插件市场”上方提供“人格管理”主入口。
- 配置切换 BottomSheet 的“人格 / Persona”标题右侧提供“管理”文字按钮；点击后先关闭 Sheet，再进入人格列表。

### 4.3 v0.3.0 增量屏幕映射

| 原型画面 / 状态 | 建议的 Flutter / 原生落点 | 关键接口与数据 |
| :--- | :--- | :--- |
| 应用图标概念板 `app-icon` | Android `res/mipmap-anydpi-v26/` 与 legacy mipmap；iOS `Assets.xcassets/AppIcon.appiconset/`；`lib/shared/widgets/common.dart` 的 `AppLogo` 待定 | 仅品牌资源与平台切图；不改变现有页面配色体系；`AppLogo` 是否替换在概念定稿时确认 |
| 配置管理入口页 `config-manager` | `lib/features/config_manager/presentation/config_manager_screen.dart` | 仅承载导航与能力说明；进入 AI 配置或插件配置时记录来源，返回时回到原入口页 |
| AI 配置 `configs`（配置管理 / 设置子页） | `lib/features/config_manager/presentation/config_ai_screen.dart` 与完整配置草稿控制器 | `GET /config-profiles`（仅 `id / name / path`）、`GET /config-profiles/schema`（默认模板）、`GET /config-profiles/{config_id}`（完整 config）、`PUT /config-profiles/{config_id}`（请求体为完整 config 对象本身）；仅编辑 `metadata.ai_group` 点分 selector；`agent.runtime` 切换先确认并按 `runtime_defaults` 重置 `agent.config`；普通 `secret` 本地遮盖、未改保留原值；2FA 仅受保护 `dashboard.totp.*` 路径触发，普通 AI 保存不触发 |
| 插件配置列表 / 表单 `config-plugins`、`plugin-config`（配置管理 / 轻运维 / 设置快捷入口） | 同一 `config_manager` 功能下的列表与表单页；复用 `OpsController` 的已安装插件数据并记录 `loadedProfileId` | `GET /plugins`、`GET /plugins/config?plugin_id=<apiHandle>`、`GET /plugins/config/schema?plugin_id=<apiHandle>`、`PUT /plugins/config`（`{"plugin_id": "<apiHandle>", "config": {...}}`）；日志级别独立 `PUT /plugins/{plugin_id}/log-level`（`{"level": "DEBUG"|"INFO"|"WARNING"|"ERROR"|"CRITICAL"|null}`）；热重载失败显示“已保存但重载失败”；`/plugins/config-files*` API 存在但 v0.3.0 主动排除 |
| 设置页配置管理入口 `settings` | `lib/features/settings/presentation/settings_screen.dart` | “配置管理”分组提供 AI 配置、插件配置快捷入口与系统配置排除说明；系统配置 `/system-config` API 存在但 v0.3.0 主动排除 |
| 轻运维插件页签配置入口 `ops` | `lib/features/ops_panel/presentation/ops_panel_screen.dart` | `GET /plugins` 列表按需进入插件配置列表；不批量拉取插件配置正文 |
| 模型刷新 / 失效 `model-refresh`、`model-stale` | `ChatConfigSheet`、`RegenerateSheet` 共用模型目录 Provider；扩展现有 `chat_config_catalog_v1` 缓存 | `GET /providers`、`GET /provider-sources/{source_id}/models`；手动刷新绕过 15 分钟 TTL；部分失败合并、当前模型失效门控 |
| 本地排队 `queue` | `Composer`、本地 `QueuedPromptStore`；将 `PendingRunStore` 升级为 `profileId + sessionId` 键控；Android `NativeChatComposerView.kt` 与 `ComposerVisualMirror` | 纯本地队列，无服务端队列接口；`POST /chat` 提交点后才出队；停止 / 失败 / 冷启动暂停；附件使用已上传服务端引用 |
| 会话抽屉底部入口 `drawer` | `SessionsDrawer` 底部菜单 | 顺序固定：人格管理 / 插件市场 / 轻运维 / 配置管理 / 设置 |
| 对话更多菜单 `more` | `ChatScreen` 更多菜单 | 保持：新建对话 / 会话列表 / 轻运维 / 设置；不新增配置管理 |

## 5. 人格管理关键交互状态

### 5.1 列表

- 顶栏：返回、标题“人格管理”、副标题“N 个人格”、刷新。
- 搜索框占位文案“搜索人格”，按名称、ID、提示词和描述实时过滤；有查询时显示清除按钮。
- 人格卡片展示 38px 圆形 emoji / 首字图标、名称、默认人格的“默认”pill、两行提示词摘要与右箭头。
- 可写状态显示右下角“创建人格”悬浮按钮；只读 / 未知状态隐藏写入口并显示对应提示条。
- 空列表标题“还没有人格”，说明“当前实例没有返回可用人格。”；无搜索结果标题“没有匹配的人格”，说明“试试其他关键词。”；加载错误保留重试入口。

### 5.2 详情

- 顶栏：返回、标题（人格名称）、副标题（人格 ID）；可写时显示编辑与删除图标，默认人格只显示编辑。
- 内容依次为：衬线大字名称、等宽 ID、可选描述、默认人格 pill、系统提示词卡片、自定义报错消息卡片、开场对话（用户 / 助手成对）、工具与连接器、Skills。
- 工具与连接器、Skills 右侧显示“全部 / 不使用 / N 项”摘要，并使用来源标签 pill 表达已选能力。
- 底部固定主按钮为“应用到当前对话”。
- 删除确认标题“删除人格”，内容为“确定删除人格「名称」吗？此操作不可撤销。”，操作为“取消”与危险色“删除”。

### 5.3 创建与编辑

- 顶栏标题分别为“创建人格”与“编辑人格”；创建态人格 ID 可编辑，编辑态 ID 禁用。
- 基础信息：
  - 人格 ID：创建后不可修改，helper 为“创建后不可修改，将作为人格的唯一标识。”
  - 系统提示词：必填且至少 10 个字符，保存时校验。
  - 自定义报错消息：可选。
- 预设对话：
  - 成对卡片包含“第 N 组对话”、用户消息、助手消息、删除与“添加一组预设对话”。
  - 奇数项时显示孤儿提示“这条用户消息缺少对应的助手回复。请补全或移除后再保存。”并提供“补全助手回复”；保存前必须修复。
- 人格能力：
  - 工具与连接器、Skills 两块均支持“全部 / 部分 / 不使用”三态 chip。
  - 按来源分组展示复选行，如 filesystem / 插件、websearch / 插件、browser / MCP、web-research / 本地技能、code-review / 本地技能、plugin 技能。
  - 分组行显示已选计数并支持半选 / 全选 / 未选；右侧齿轮打开能力分组选择弹窗。
  - 未启用项带“未启用”并禁用选择；已选但当前不可用的条目单独显示，可移除并在保存前撤销。
  - 底部固定按钮为“创建人格”或“保存修改”，成功后 toast 并返回列表。

### 5.4 能力分组选择弹窗

- 标题为分组名，例如 `filesystem`。
- 提供全部 / 部分 / 不使用三态 chips。
- 展示成员复选列表：已选成员可勾选；未启用成员带“未启用”并禁用。
- 底部操作为“取消”与“保存”。

### 5.5 人格写能力门控

原型通过 Inspector 的“人格写权限”提供 `可写 / 只读 / 未知` 三态演示，行为与 Flutter 契约一致：

- **可写**：展示创建、编辑、删除入口与能力编辑。
- **只读**：列表和详情显示“当前实例未开放创建、编辑或删除人格的接口。”并隐藏全部写入口。
- **未知**：显示“尚未确认当前实例是否开放人格写入能力，暂时不能创建或编辑人格。”并隐藏全部写入口。
- 编辑器在非可写状态展示锁图标锁定页与“返回列表”。
- 契约探测：优先读取 OpenAPI，确认集合 `POST` 与更新 / 删除方法齐全才开放写；无法确认时保持未知；写请求 403/404/405 立即降级只读。
- 默认人格 `default` 不提供删除；应用人格前必须存在合法会话或规则落点，不能在没有落点时伪造成功。

## 6. v0.3.0 增量交互状态

本版在既有原型上增量扩展四项封板能力，不重做旧页面，也不实现 steer。规范细节以 [封板设计](../superpowers/specs/2026-12-30-v0.3.0-release-design.md) 与 [客户端契约](../superpowers/specs/2026-12-30-v0.3.0-client-contracts.md) 为准，原型只演示关键界面与状态。

### 6.1 应用图标

- 概念板提供 A“对话小机器人”（推荐）、B“星芒天线”、C“深色气泡脸”三个独立吉祥物方向，延续暖米色与陶土橙，不复用 AstrBot 商标。
- 预览区展示 24 / 48 / 80 px 最小尺寸效果，并标注 Android adaptive、iOS AppIcon 与 Android monochrome 的平台约束。
- 当前仅为概念评审稿；定稿后再导出 `mipmap-anydpi-v26/ic_launcher.xml`、legacy mipmap 与 iOS `AppIcon.appiconset` 切图。应用内 `AppLogo` 暂保留现有星芒标记。

### 6.2 模型刷新

- 对话配置 BottomSheet 与重新生成 BottomSheet 共用同一模型目录状态；任一入口刷新会同步两处提示，刷新中禁用按钮并保留旧列表。
- 展示成功、部分源失败、全部失败三种结果；部分 / 全部失败均保留旧列表与缓存，不使用空列表覆盖。
- 当前模型被移除时标为“不可用”，阻止发送、队列自动发送与重新生成“当前配置”；用户必须显式重选有效模型或走“默认模型 / 跟随 Config Profile”清空覆盖。

### 6.3 配置管理

- 入口：会话抽屉在“轻运维”和“设置”之间提供独立“配置管理”入口，打开配置管理页（`config-manager`）；该页提供 AI 配置与插件配置两个子入口。设置页“配置管理”分组保留 AI 配置与插件配置快捷入口，轻运维 → 插件页签保留插件配置上下文入口；对话“更多”菜单不新增配置入口。
- 从配置管理页进入 AI 配置或插件配置时，返回路径回到配置管理页；从设置页或轻运维插件页签进入时，分别返回设置页与轻运维插件页签。
- AI 配置只读 `GET /config-profiles` 返回的 `id / name / path`（`default` 为 `data/cmd_config.json`，自定义 Profile 为 UUID 与 `abconf_<uuid>.json`），不提供 Profile 创建、重命名、复制或删除；进入后按 `GET /config-profiles/{config_id}` 读取完整 config，schema 中的 config 只是默认模板。
- 表单只编辑 `metadata.ai_group` 可达的点分 selector：`provider_settings.enable`、`agent.runtime`、`agent.config.model.*`、`agent.config.persona.persona_id`、`provider_settings.web_search`、`provider_settings.websearch_provider`、`provider_settings.websearch_tavily_key`、`provider_settings.streaming_response`、`agent.config.misc.max_steps` / `tool_call_timeout` 等；不再出现“温度 / 系统提示词 / Provider API Key / 自定义扩展项”等虚构字段。
- 切换 `agent.runtime` 会弹出确认并明确提示新执行器会按 `runtime_defaults` 重置 `agent.config`；取消不改草稿，确认后才更新并提示重置含义。
- 普通 `secret: true` 字段（如 Tavily API Key）由客户端本地遮盖并提供查看 / 编辑；未修改时保留原值，绝不把脱敏占位符回写服务端。
- 保存提交完整 config 对象本身（不是 `{"config": ...}` 包装）；`default` Profile 保存时服务端会覆盖 `provider_sources` / `provider` / `platform`；接口无 ETag，页面提示与 Web Dashboard 并发编辑时先重新加载的风险。
- 普通 AI 配置只编辑 `ai_group`，保存不会弹出 2FA；`#config-2fa` 仅作为受保护 `dashboard.totp.enable / secret / recovery_code_hash` 路径的 step-up 示例，验证码只接受 TOTP code，错误保留草稿，成功后用 `X-2FA-Code` 重试且不触发静默登录。
- 有未保存修改时，离开 AI 配置页或切换 Profile 都会先弹出确认（留在当前页 / 放弃并继续）；确认放弃会恢复最近一次读取的配置并清空 `dirtyPaths`，不会静默丢弃草稿。
- 插件配置列表复用已安装插件列表并按当前实例按需加载；打开插件后使用 `PluginInfo.apiHandle` 读取 `GET /plugins/config?plugin_id=<apiHandle>` 与 `/plugins/config/schema`；完整配置以 canonical `PUT /plugins/config` 的 `{"plugin_id": "<apiHandle>", "config": {...}}` 提交，服务端校验并自动热重载，客户端不额外调用重载接口。
- 插件日志级别使用独立 `PUT /plugins/{plugin_id}/log-level`，`null` 表示跟随全局，立即生效且不随配置保存提交；热重载失败时显示“已保存但重载失败”，保存栏不得显示“未保存”，保留表单供调整或再次保存。
- 文件字段与 `/plugins/config-files*` API 在 AstrBot 4.30.5 中存在但 v0.3.0 主动排除，只读并提示去 Web Dashboard，文案不写成“AstrBot 不支持”。
- 403 降级为只读且不退出登录，404 / 405 提示升级 AstrBot 4.30.5，网络 / 超时 / 5xx 保持“能力未知”，空列表 / 无可配置项 / 热重载失败分别显示独立状态。

### 6.4 本地 FIFO 排队

- 不新增独立页面；生成中队列摘要条位于输入区上方，展示数量、文本摘要与附件摘要，支持编辑与删除。
- 输入区同时显示“加入队列”与“停止生成”；空内容只保留停止；附件上传完成前禁止加入队列。
- 编辑队列项使用独立 BottomSheet，不覆盖主输入框草稿与附件；保存保持原位置，不提供拖拽或重排。
- 点击停止、请求失败、断线或冷启动恢复后队列进入暂停态并保留队首；仅用户点击“继续队列”后才推进，继续前需重新检查模型与附件。
- 队列按“实例 + 会话”隔离，删除队列项不删除服务端附件；原型不演示后台发送与跨设备同步。

## 7. 全局关键交互状态

- 连接页：`测试连接` 进入 `正在检查…`；当前实现只探测 `GET /chat/sessions`，JWT 登录态默认拥有全部 Scope，因此 UI 统一展示已授权，而不是逐个 Scope 实测。
- 自签证书：默认拒绝；展示域名与 SHA-256 指纹，勾选信任后才允许保存该实例。
- 对话流：默认显示思考卡折叠摘要、工具调用卡、代码块与 Artifact 卡；工具卡可展开参数与结果。
- 生成中：输入区右侧为停止按钮；停止后显示“已停止生成 · 继续生成”。
- 会话抽屉：支持本地搜索、分组、多选删除；底部菜单依次为“人格管理 / 插件市场 / 轻运维 / 配置管理 / 设置”，选中态与批量操作栏是独立状态。
- 配置切换：Config Profile、Persona、Model 分层展示；人格标题右侧“管理”进入完整管理；应用后更新对话顶部状态胶囊。
- 轻运维：只读权限下保留状态查看与测试；插件页签提供“插件配置”入口；写操作入口以锁 / 提示表达，不阻塞主对话。
- 配置管理：作为抽屉入口页，展示 AI 配置、插件配置与系统/安全配置排除说明；子页按来源保留返回路径。
- 设置：实例管理、配置管理（AI 配置 / 插件配置快捷入口 / 系统与安全排除说明）、外观、对话与安全偏好。
- 主题：浅色 / 深色 / 跟随系统；深色使用暖炭黑，不采用纯黑。

## 8. 建议的 Flutter 目录落点

```text
lib/features/onboarding/presentation/connect_page.dart
lib/features/chat/presentation/chat_screen.dart
lib/features/chat/presentation/widgets/message_view.dart
lib/features/chat/presentation/widgets/thinking_card.dart
lib/features/chat/presentation/widgets/composer.dart
lib/features/chat/presentation/widgets/queue_summary_bar.dart
lib/features/chat/presentation/widgets/command_palette.dart
lib/features/chat/domain/queued_prompt.dart
lib/features/chat/data/queued_prompt_store.dart
lib/features/sessions/presentation/sessions_drawer.dart
lib/features/persona_manager/presentation/persona_list_screen.dart
lib/features/persona_manager/presentation/persona_detail_screen.dart
lib/features/persona_manager/presentation/persona_editor_screen.dart
lib/features/persona_manager/presentation/persona_capabilities_editor.dart
lib/features/persona_model/presentation/chat_config_sheet.dart
lib/features/config_manager/presentation/config_ai_screen.dart
lib/features/config_manager/presentation/plugin_config_list_screen.dart
lib/features/config_manager/presentation/plugin_config_form_screen.dart
lib/features/market/presentation/market_screen.dart
lib/features/artifact/presentation/artifact_screen.dart
lib/features/ops_panel/presentation/ops_panel_screen.dart
lib/features/settings/presentation/settings_screen.dart
lib/app/theme/app_theme.dart
lib/app/theme/app_colors.dart
```

视觉令牌应落在 `lib/app/theme/` 的 `ThemeExtension` 中，不要在 Widget 内散落十六进制颜色。

Android 原生输入栏扩展现有 `NativeChatComposerView.kt`，并与 `ComposerVisualMirror` 保持双按钮与队列摘要同步；应用图标资源落在 Android / iOS 平台目录。

## 9. 实现状态

- **M1（已完成）**：连接页 + 多实例安全存储 + 登录 / 能力粗检；`POST /api/v1/chat` SSE；消息列表虚拟化；Thinking / Tool Call 卡；会话抽屉 CRUD；附件上传。
- **M2（已完成）**：停止生成与进程内 `run_id` 续流；消息编辑 / 重生成；Config / Persona / Model 切换；Artifact 沙箱。
- **M3（已完成）**：端侧 STT / TTS；Bot / MCP / 插件 / Skill 运维；IM 主动消息；深浅主题与触觉反馈。
- **人格管理**：仓库已提供 `persona_manager` 的列表、详情、创建 / 编辑、能力选择与写能力门控实现；具体路由与真实契约验证以 [`docs/API_MAPPING.md`](../API_MAPPING.md) §2.4 和 [`docs/IMPLEMENTATION_STATUS.md`](../IMPLEMENTATION_STATUS.md) 为准。
- **v0.3.0（设计中）**：四项封板范围已在原型中覆盖；Flutter、Android 原生输入栏与平台图标资源尚未开始实现，真实状态以 [`docs/IMPLEMENTATION_STATUS.md`](../IMPLEMENTATION_STATUS.md) 为准。
- **尚未实现**：块级 Markdown 缓存、LaTeX、图片缓存、消息离线缓存、杀进程续流、应用锁、签名 APK、iOS 适配。

## 10. 原型边界

- 所有消息、Scope、插件、人格、工具、技能与运行指标均为演示数据，不代表真实实例响应。
- 原型的 SSE、上传、证书校验、Scope 探测与人格写能力门控为交互模拟；Flutter 实现按 `docs/API_MAPPING.md` 与真实 `openapi.json` 对接，真实契约覆盖情况见 `docs/IMPLEMENTATION_STATUS.md`。
- 原型使用 390 × 844 设备框；Android 真机需适配状态栏、导航栏与安全区。
- 原型未包含键盘弹出、系统分享、相册权限与后台续传等原生行为；Flutter 层已实现键盘自适应、分享导出与相册 / 相机选择，后台续传目前仅限应用进程存活时。
- 原型不会读写平台安全存储、令牌、密码或真实人格数据；`#persona-*` 深链接只重置本地演示状态。
- v0.3.0 应用图标页是三个概念方向的评审稿，不导出最终 Android / iOS 切图；`AppLogo` 暂保留现有星芒。
- 配置管理、模型刷新与本地排队为交互模拟：不发起真实请求、不写入真实配置、不校验真实 2FA、不上传真实附件、不写入本地队列持久化；实现边界以客户端契约为准。2FA 页面只演示受保护 TOTP 路径的 step-up，不代表普通 AI 保存会触发 2FA。
- 插件配置以“长期记忆”和“联网搜索”展示示例 Schema 表单（字段名仅为原型示例，不是 AstrBot 通用结构），以“天气查询”展示无可配置项空态；日志级别选择只模拟独立 API 的立即生效语义。
- 不实现 steer（引导）、队列重排、跨设备同步或后台无人值守发送。

## 11. 最近同步

- 2026-12-16：通过 Open Design 更新 `index.html`，以仓库原型为基线保留插件市场、鉴权差异说明与全部旧页面；补齐人格管理入口、列表、详情、创建 / 编辑、能力分组弹窗、删除确认、只读 / 未知门控、孤儿对话状态及对应深链接与截图。
- 2026-12-30：在现有 `index.html` 基础上增量设计 v0.3.0 原型并同步到 Open Design 项目 `Oh My AstrBot`（`oh-my-astrbot`）。新增应用图标概念板、配置管理、模型刷新与失效态、本地 FIFO 队列与独立编辑弹窗；保留全部旧页面与深链接；`docs/prototype/index.html` 通过 HTML 解析、脚本语法检查与 Puppeteer 全量状态 / 交互回归。
- 2026-12-30（配置管理 API 修订）：按 AstrBot `4.30.5`（调研快照 `4a7cd5f`）源码重核对配置管理 API，修正原型与文档：AI 配置挂设置页、插件配置挂轻运维插件页签（设置页保留快捷入口）；AI 表单改为真实 `CONFIG_METADATA_3.ai_group` selector（含 `agent.runtime` 切换确认与 `runtime_defaults` 重置提示、普通 `secret` 本地遮盖、完整 config PUT、`default` 规范化、无 ETag 并发提示），普通 AI 保存不触发 2FA；插件改为 canonical `GET /plugins/config` + `PUT /plugins/config` 与独立 `PUT /plugins/{plugin_id}/log-level`，热重载失败显示“已保存但重载失败”；同步 `docs/API_MAPPING.md` §2.6、客户端契约、封板设计、PRD、实现状态、`index.html`、`README.md` 与截图；新增 `#config-runtime`，v0.3.0 深链接共 27 个。该次入口安排由下一条调整取代。
- 2026-12-30（配置管理入口调整）：在会话抽屉“轻运维”与“设置”之间新增“配置管理”入口与 `#config-manager` 入口页，保留设置页与轻运维插件页签的上下文入口；从配置管理页进入 AI/插件配置后返回配置管理页，从设置/轻运维进入时返回对应来源；同步契约、封板设计、PRD、实现状态、原型与截图；v0.3.0 深链接共 28 个。
