# Oh My AstrBot

一个对标 Claude 移动端体验的 **AstrBot** 跨平台移动客户端，基于 AstrBot OpenAPI（v4.18.0+ `/api/v1`）与 Flutter 构建（Android 优先，后续支持 iOS）。

## 设计原型

高保真交互原型位于 [`docs/prototype/index.html`](docs/prototype/index.html)，包含连接实例、对话工作台、会话抽屉、配置切换、Artifact 预览、轻运维、设置与深浅主题。

实现映射、设计令牌与 M1–M3 落地顺序见 [`docs/prototype/README.md`](docs/prototype/README.md)。原型的设计工作区为 Open Design 项目 `Oh My AstrBot`。

## 环境准备与运行

项目已包含 `android/`、`ios/` 原生宿主工程，基于 **Flutter 3.50.1 / Dart 3.14**（Material 3，使用新的 `material_ui` / `cupertino_ui` 包）。

```bash
# Flutter SDK 安装在本机 ~/flutter（如尚未加入 PATH）
export PATH="$HOME/flutter/bin:$PATH"

# 1. 拉取依赖
flutter pub get

# 2. 静态检查与测试
flutter analyze
flutter test

# 3. 运行（连接 Android 设备或启动模拟器）
flutter run

# 4. 构建调试包
flutter build apk --debug
```

> Android 清单已声明 `INTERNET`、`RECORD_AUDIO` 权限并允许明文 HTTP，用于连接局域网自托管实例；HTTPS 自签名证书按实例 SHA-256 指纹信任，不会全局关闭 TLS 校验。iOS 已声明麦克风、语音识别、相册与相机用途说明。

## 鉴权模型

客户端不再要求用户生成 API Key，而是直接使用 **AstrBot Dashboard 管理员账号**登录：

1. 连接实例时调用 `POST /api/v1/auth/login`（`username` + 面板密码），服务端返回 **7 天有效期的 HS256 JWT**。
2. 面板密码与 JWT 均写入系统安全存储（Android Keystore / iOS Keychain），登录成功后由 Dio 拦截器自动附加 `Authorization: Bearer <jwt>`。
3. 应用启动与每次请求前检查 JWT 过期时间；有效则直接复用，过期或收到 `401` 时用已保存的密码**静默重新登录并重试一次**。
4. 服务端对 JWT 登录态返回 `scopes=["*"]`，因此人格管理、自建配置等 OpenAPI 能力全部可用，同时解锁此前仅 WebUI 可用的 **计划任务（cron）** 等接口。
5. 若账号开启 TOTP，连接页会弹出动态验证码输入框；静默登录失败时提示重新登录。

## 已实现能力（M1–M3）

- **连接与安全（M1）**：HTTP/HTTPS 实例连接、面板账号密码登录、7 天 JWT 静默续登、凭据使用系统安全存储（Android Keystore / iOS Keychain）、登录态能力体检、自签名证书指纹确认、多实例切换。
- **流式对话（M1）**：`POST /api/v1/chat` SSE 流式输出、Markdown/代码块、Thinking 折叠卡片、Tool Call 状态与参数/结果、停止生成、断线续传。
- **会话与附件（M1）**：会话抽屉搜索/分组/重命名/删除/批量删除、草稿本地保存、图片与文件上传、图片预览。
- **对话控制（M2）**：重新生成、编辑用户消息、Config Profile / Persona / Provider·Model 切换、Artifact 沙箱预览与导出。
- **语音与轻运维（M3）**：语音输入（STT）、回复朗读（TTS）、Bot / MCP / 插件 / Skill 状态与启停、IM 主动消息、深浅色主题与触感反馈。

## 目录架构（Feature-First Clean Architecture）

```text
├── docs/                           # 产品文档（PRD、OpenAPI 接口映射等）
├── lib/
│   ├── main.dart                   # 应用入口（ProviderScope）
│   ├── app/                        # 路由、应用根组件、Claude 风格主题系统
│   ├── core/                       # 基础设施层（HTTP/SSE 客户端、登录服务、安全存储、平台能力抽象）
│   ├── features/                   # 业务特性模块（按高内聚垂直切分）
│   │   ├── onboarding/             # 实例连接、面板登录与登录态能力体检
│   │   ├── chat/                   # 流式对话、Thinking/Tool Call 卡片、多模态输入
│   │   ├── sessions/               # 侧边栏会话列表、搜索、重命名与删除
│   │   ├── persona_model/          # Persona 人格与 Provider/Model 切换
│   │   ├── artifact/               # HTML/SVG/Mermaid 沙箱预览
│   │   ├── ops_panel/              # Bot 状态、插件/MCP 管理、IM 主动发消息
│   │   └── settings/               # 多服务器实例管理、外观设置、诊断工具
│   └── shared/                     # 跨模块通用组件与工具函数
└── test/                           # 单元测试与 Widget 测试
```
