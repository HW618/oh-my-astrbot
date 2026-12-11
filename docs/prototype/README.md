# Oh My AstrBot · 原型实现说明

本文件是 `index.html` 高保真原型与 Flutter 实现之间的交接说明。原型用于锁定信息架构、视觉语言与关键交互，不包含真实网络请求。

> **鉴权差异**：原型连接页仍展示旧的 API Key 字段。Flutter 实现已改为 Dashboard 用户名 + 面板密码登录，并以 7 天 JWT 静默续登（见根目录 [README](../../README.md) 的“鉴权模型”）。

原型的设计工作区位于 Open Design 项目 `Oh My AstrBot`（`/Users/user/Documents/openlist-client/design/opendesign/oh-my-astrbot`）。本目录中的 `index.html` 是从该工作区导出的实现基线；若继续调整视觉，请在 Open Design 中修改后重新导出。

## 1. 参考来源

- 产品需求：[`docs/PRD.md`](../PRD.md)
- 接口映射：[`docs/API_MAPPING.md`](../API_MAPPING.md)
- 设计系统：Open Design `Claude (Anthropic)`（暖纸底、赤陶点缀、衬线标题）
- 原型入口：`index.html`

## 2. 如何查看

在 Open Design 中打开项目 `Oh My AstrBot`，预览 `index.html`。也可以直接打开文件。

原型内置以下深链接，便于评审单个状态：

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

静态评审图位于 `screenshots/`：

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

插件市场在 `index.html` 中是独立页面（`#market`），入口位于会话抽屉底部菜单的“插件市场”，排在“轻运维”上方。完整设计板仍是 `plugin-market.html`，覆盖市场列表、搜索、详情、安装确认/进行中/成功、会话菜单入口与深色已安装详情，截图前缀为 `screenshots/market-*.png`。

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

圆角：卡片 16–19px，输入胶囊 23px，底部 Sheet 26px，设备屏幕 44px。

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

## 5. 关键交互状态

- 连接页：`测试连接` 进入 `正在检查…`；当前实现只探测 `GET /chat/sessions`，JWT 登录态默认拥有全部 Scope，因此 UI 统一展示已授权，而不是逐个 Scope 实测。
- 自签证书：默认拒绝；展示域名与 SHA-256 指纹，勾选信任后才允许保存该实例。
- 对话流：默认显示思考卡折叠摘要、工具调用卡、代码块与 Artifact 卡；工具卡可展开参数与结果。
- 生成中：输入区右侧为停止按钮；停止后显示“已停止生成 · 继续生成”。
- 会话抽屉：支持本地搜索、分组、多选删除；底部菜单依次为“插件市场 / 轻运维 / 设置”，选中态与批量操作栏是独立状态。
- 配置切换：Config Profile、Persona、Model 分层展示；应用后更新对话顶部状态胶囊。
- 轻运维：只读权限下保留状态查看与测试；写操作入口以锁/提示表达，不阻塞主对话。
- 主题：浅色 / 深色 / 跟随系统；深色使用暖炭黑，不采用纯黑。

## 6. 建议的 Flutter 目录落点

```text
lib/features/onboarding/presentation/connect_page.dart
lib/features/chat/presentation/chat_screen.dart
lib/features/chat/presentation/widgets/message_view.dart
lib/features/chat/presentation/widgets/thinking_card.dart
lib/features/chat/presentation/widgets/composer.dart
lib/features/chat/presentation/widgets/command_palette.dart
lib/features/sessions/presentation/sessions_drawer.dart
lib/features/persona_model/presentation/chat_config_sheet.dart
lib/features/artifact/presentation/artifact_screen.dart
lib/features/ops_panel/presentation/ops_panel_screen.dart
lib/features/settings/presentation/settings_screen.dart
lib/app/theme/app_theme.dart
lib/app/theme/app_colors.dart
```

视觉令牌建议落在 `lib/app/theme/` 的 `ThemeExtension`，不要在 Widget 内散落十六进制颜色。

## 7. 实现状态

- **M1（已完成）**：连接页 + 多实例安全存储 + 登录/能力粗检；`POST /api/v1/chat` SSE；消息列表虚拟化；Thinking / Tool Call 卡；会话抽屉 CRUD；附件上传。
- **M2（已完成）**：停止生成与进程内 `run_id` 续流；消息编辑 / 重生成；Config / Persona / Model 切换；Artifact 沙箱。
- **M3（已完成）**：端侧 STT / TTS；Bot / MCP / 插件 / Skill 运维；IM 主动消息；深浅主题与触觉反馈。
- **尚未实现**：块级 Markdown 缓存、LaTeX、图片缓存、消息离线缓存、杀进程续流、应用锁、签名 APK、iOS 适配。

真实契约测试与限制详见 [`docs/IMPLEMENTATION_STATUS.md`](../IMPLEMENTATION_STATUS.md)。

## 8. 原型边界

- 所有消息、Scope、插件与运行指标均为演示数据，不代表真实实例响应。
- 原型的 SSE、上传、证书校验与 Scope 探测为交互模拟；Flutter 实现已按 `docs/API_MAPPING.md` 与真实 `openapi.json` 对接，真实契约覆盖情况见 `docs/IMPLEMENTATION_STATUS.md`。
- 原型使用 390 × 844 设备框；Android 真机需适配状态栏、导航栏与安全区。
- 原型未包含键盘弹出、系统分享、相册权限与后台续传等原生行为；Flutter 层已实现键盘自适应、分享导出与相册/相机选择，后台续传目前仅限应用进程存活时。
