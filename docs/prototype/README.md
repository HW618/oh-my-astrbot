# Oh My AstrBot · 原型实现说明

本文件是 `index.html` 高保真原型与 Flutter 实现之间的交接说明。原型用于锁定信息架构、视觉语言与关键交互，不包含真实网络请求。

> **鉴权差异**：原型连接页仍展示旧的 API Key 字段。Flutter 实现已改为 Dashboard 用户名 + 面板密码登录，并以 7 天 JWT 静默续登（见根目录 [README](../../README.md) 的“鉴权模型”）。

原型的设计工作区位于 Open Design 项目 `Oh My AstrBot`（`/Users/user/Documents/openlist-client/design/opendesign/oh-my-astrbot`）。本目录中的 `index.html` 是从该工作区导出的实现基线；若继续调整视觉，请在 Open Design 中修改后重新导出。

## 1. 参考来源

- 产品需求：[`docs/PRD.md`](../PRD.md)，重点为 FR-06“Config Profile / Persona / 模型切换”与人格写能力门控。
- 接口映射：[`docs/API_MAPPING.md`](../API_MAPPING.md) §2.4“模型、人格与配置切换”。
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

在 Open Design 中打开项目 `Oh My AstrBot`，预览 `index.html`；也可以直接用浏览器打开。页面为单文件，无构建步骤。左侧 Inspector 用于切换屏幕、插件市场演示、人格写权限与人格管理状态。设备框固定为 390 × 844，桌面展示时按 2× 导出 780 × 1690 PNG 截图。

### 2.1 深链接

旧页面与状态深链接保持不变：

```text
index.html#connect      实例连接与 Scope 体检
index.html#chat         对话工作台
index.html#drawer       会话抽屉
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

### 2.2 截图

静态评审图位于 `screenshots/`，均为 780 × 1690 PNG：

- 连接实例：`screenshots/connect.png`
- 对话工作台：`screenshots/chat.png`
- 会话抽屉：`screenshots/sessions.png`
- 配置切换：`screenshots/config.png`
- Artifact 预览：`screenshots/artifact.png`
- 插件市场：`screenshots/market.png`
- 轻运维：`screenshots/ops.png`
- 设置：`screenshots/settings.png`
- 深色主题：`screenshots/dark.png`
- 证书确认：`screenshots/certificate.png`
- 空对话：`screenshots/empty.png`
- 人格列表：`screenshots/persona-list.png`
- 人格详情：`screenshots/persona-detail.png`
- 创建人格：`screenshots/persona-create.png`
- 能力分组弹窗：`screenshots/persona-capabilities.png`
- 只读门控：`screenshots/persona-readonly.png`
- 删除确认：`screenshots/persona-delete.png`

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

## 6. 全局关键交互状态

- 连接页：`测试连接` 进入 `正在检查…`；当前实现只探测 `GET /chat/sessions`，JWT 登录态默认拥有全部 Scope，因此 UI 统一展示已授权，而不是逐个 Scope 实测。
- 自签证书：默认拒绝；展示域名与 SHA-256 指纹，勾选信任后才允许保存该实例。
- 对话流：默认显示思考卡折叠摘要、工具调用卡、代码块与 Artifact 卡；工具卡可展开参数与结果。
- 生成中：输入区右侧为停止按钮；停止后显示“已停止生成 · 继续生成”。
- 会话抽屉：支持本地搜索、分组、多选删除；底部菜单依次为“人格管理 / 插件市场 / 轻运维 / 设置”，选中态与批量操作栏是独立状态。
- 配置切换：Config Profile、Persona、Model 分层展示；人格标题右侧“管理”进入完整管理；应用后更新对话顶部状态胶囊。
- 轻运维：只读权限下保留状态查看与测试；写操作入口以锁 / 提示表达，不阻塞主对话。
- 主题：浅色 / 深色 / 跟随系统；深色使用暖炭黑，不采用纯黑。

## 7. 建议的 Flutter 目录落点

```text
lib/features/onboarding/presentation/connect_page.dart
lib/features/chat/presentation/chat_screen.dart
lib/features/chat/presentation/widgets/message_view.dart
lib/features/chat/presentation/widgets/thinking_card.dart
lib/features/chat/presentation/widgets/composer.dart
lib/features/chat/presentation/widgets/command_palette.dart
lib/features/sessions/presentation/sessions_drawer.dart
lib/features/persona_manager/presentation/persona_list_screen.dart
lib/features/persona_manager/presentation/persona_detail_screen.dart
lib/features/persona_manager/presentation/persona_editor_screen.dart
lib/features/persona_manager/presentation/persona_capabilities_editor.dart
lib/features/persona_model/presentation/chat_config_sheet.dart
lib/features/market/presentation/market_screen.dart
lib/features/artifact/presentation/artifact_screen.dart
lib/features/ops_panel/presentation/ops_panel_screen.dart
lib/features/settings/presentation/settings_screen.dart
lib/app/theme/app_theme.dart
lib/app/theme/app_colors.dart
```

视觉令牌应落在 `lib/app/theme/` 的 `ThemeExtension` 中，不要在 Widget 内散落十六进制颜色。

## 8. 实现状态

- **M1（已完成）**：连接页 + 多实例安全存储 + 登录 / 能力粗检；`POST /api/v1/chat` SSE；消息列表虚拟化；Thinking / Tool Call 卡；会话抽屉 CRUD；附件上传。
- **M2（已完成）**：停止生成与进程内 `run_id` 续流；消息编辑 / 重生成；Config / Persona / Model 切换；Artifact 沙箱。
- **M3（已完成）**：端侧 STT / TTS；Bot / MCP / 插件 / Skill 运维；IM 主动消息；深浅主题与触觉反馈。
- **人格管理**：仓库已提供 `persona_manager` 的列表、详情、创建 / 编辑、能力选择与写能力门控实现；具体路由与真实契约验证以 [`docs/API_MAPPING.md`](../API_MAPPING.md) §2.4 和 [`docs/IMPLEMENTATION_STATUS.md`](../IMPLEMENTATION_STATUS.md) 为准。
- **尚未实现**：块级 Markdown 缓存、LaTeX、图片缓存、消息离线缓存、杀进程续流、应用锁、签名 APK、iOS 适配。

## 9. 原型边界

- 所有消息、Scope、插件、人格、工具、技能与运行指标均为演示数据，不代表真实实例响应。
- 原型的 SSE、上传、证书校验、Scope 探测与人格写能力门控为交互模拟；Flutter 实现按 `docs/API_MAPPING.md` 与真实 `openapi.json` 对接，真实契约覆盖情况见 `docs/IMPLEMENTATION_STATUS.md`。
- 原型使用 390 × 844 设备框；Android 真机需适配状态栏、导航栏与安全区。
- 原型未包含键盘弹出、系统分享、相册权限与后台续传等原生行为；Flutter 层已实现键盘自适应、分享导出与相册 / 相机选择，后台续传目前仅限应用进程存活时。
- 原型不会读写平台安全存储、令牌、密码或真实人格数据；`#persona-*` 深链接只重置本地演示状态。

## 10. 最近同步

- 2026-12-16：通过 Open Design 更新 `index.html`，以仓库原型为基线保留插件市场、鉴权差异说明与全部旧页面；补齐人格管理入口、列表、详情、创建 / 编辑、能力分组弹窗、删除确认、只读 / 未知门控、孤儿对话状态及对应深链接与截图。
