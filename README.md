# Oh My AstrBot

一个面向 **AstrBot** 自托管实例的 AI 原生移动客户端，使用 Flutter 构建，Android 优先，交互与阅读体验对标 Claude Mobile。客户端直接连接 AstrBot OpenAPI v1（`/api/v1`），使用 Dashboard 管理员账号登录，不要求单独生成 API Key。

> **当前状态（2026-12-31）**：`dev` 分支，应用版本 `0.3.0+4`。v0.3.0 客户端已实现；真实实例抓包与图标方向确认仍待完成。实际能力与验证结果以 [实现状态](docs/IMPLEMENTATION_STATUS.md) 为准。
>
> 已实现与未实现边界以 [实现状态](docs/IMPLEMENTATION_STATUS.md) 为准；产品意图见 [PRD](docs/PRD.md)，接口契约见 [API 映射](docs/API_MAPPING.md)。

## 功能概览

| 模块 | 已实现 | 部分实现 / 边界 | 计划中 |
| :--- | :--- | :--- | :--- |
| 连接与鉴权 | 多实例 Profile、HTTP/HTTPS、自签名证书指纹确认、Dashboard 用户名/密码登录、TOTP、7 天 JWT 静默续登、安全存储 | 登录态体检只探测 `/chat/sessions`，JWT 默认拥有全部 Scope | 应用锁、“仅 JWT”模式 |
| 对话 | SSE 流式输出、Markdown/GFM 表格、代码块语言标识与复制、Thinking 折叠卡、Tool Call 卡、停止生成、消息编辑、重新生成、`/` 命令面板、进入对话自动聚焦输入框、本地 FIFO 排队（含附件） | 断线续接依赖内存中的 `run_id`；杀进程后不可恢复 | 块级 Markdown 缓存、LaTeX、代码语法高亮、图片缓存 |
| 会话 | 列表、搜索、按时间分组、新建、重命名、删除、批量删除、草稿保存、会话列表冷启动缓存 | 断网只能读会话列表，不能读消息详情 | 消息离线缓存、会话置顶/归档 |
| 附件 | 图片/文件上传、消息内图片缩略图 | 无分片上传、无全屏缩放与保存相册 | 上传进度/取消、分片上传 |
| 配置 | Config Profile、Persona、Provider·Model 切换与搜索，重生成时临时覆盖模型，手动刷新模型目录，AI 配置与插件配置表单 | 配置/插件接口尚未用真实实例抓包锁定 | Config Profile 增删改、系统配置、配置文件上传 |
| Artifact | HTML/SVG/Mermaid 沙箱预览、预览/源码切换、分享导出 | `inline_genui` 仅在历史消息解析中识别，流式事件未专门接入 | 更多 Artifact 类型 |
| 语音 | 端侧 STT 输入、端侧 TTS 朗读 | — | 服务端转写（可选） |
| 轻运维 | Bot / MCP / 插件 / Skill 状态与启停、Bot/MCP 测试、插件重载、IM 主动消息 | — | 更完整的运行指标 |
| 工程 | GitHub Actions、真实 fixture 契约测试、脱敏工具 | CI 已接入；发布工程未完成 | 签名 APK、诊断导出、安装/升级文档 |

完整代码位置与验证说明见 [docs/IMPLEMENTATION_STATUS.md](docs/IMPLEMENTATION_STATUS.md)。

## 快速开始

项目基于 **Flutter 3.50.1 / Dart 3.14**，使用 Material 3（`material_ui` / `cupertino_ui`）。

```bash
# Flutter SDK 安装在本机 ~/flutter（如尚未加入 PATH）
export PATH="$HOME/flutter/bin:$PATH"

flutter pub get
flutter analyze
flutter test
flutter run
```

连接实例时按以下顺序填写：

1. 服务器地址（例如 `http://192.168.1.10:6185`）
2. 用户名（AstrBot Dashboard 管理员账号）
3. 面板密码
4. 实例名称（可选，留空会自动生成）

若实例使用自签名 HTTPS，应用会展示证书 SHA-256 指纹，确认后仅信任该实例，不会全局关闭 TLS 校验。若账号开启 TOTP，登录时会要求输入动态验证码。

> Android 清单已声明 `INTERNET`、`RECORD_AUDIO` 权限，并允许明文 HTTP 以连接局域网自托管实例。iOS 已声明麦克风、语音识别、相册与相机用途说明，但功能尚未适配。

## 构建与分发

```bash
# 推荐：优化后的分架构 Release 包（AOT、R8 混淆压缩、资源裁剪、SO 压缩、符号分离）
./tool/build_release_apk.sh
# 等价命令：
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/app/outputs/symbols

# 产物（现代 Android 手机推荐安装 app-arm64-v8a-release.apk）
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
build/app/outputs/flutter-apk/app-x86_64-release.apk

# 仅开发调试用（约 166 MB，包含 JIT kernel_blob、三架构引擎与 Vulkan 校验层，启动和运行明显慢于 Release）
flutter build apk --debug
```

当前 `android/app/build.gradle.kts` 仍使用模板默认的 **debug 签名**，因此构建出的包只适合本人/朋友内部分发，不能上架或长期对外安装。正式分发前需要配置 keystore 与 `key.properties`（均不应入库）。

## 鉴权模型

1. 连接实例时调用 `POST /api/v1/auth/login`（`username` + 面板密码，可选 `code`），服务端返回 **7 天有效期的 HS256 JWT**。
2. 面板密码与 JWT 写入系统安全存储（Android Keystore / iOS Keychain），Dio 拦截器自动附加 `Authorization: Bearer <jwt>`。
3. 启动与请求前检查 JWT 过期时间；有效则复用，过期或收到 `401` 时用已保存的密码**静默重新登录并重试一次**。
4. JWT 登录态在服务端拥有 `scopes=["*"]`，人格、配置、运维等 OpenAPI 能力可用；客户端不再要求 API Key Scope 勾选。
5. 退出登录只清除本地 JWT 与密码，不影响服务端会话。

## 测试与 CI

```bash
flutter analyze
flutter test --reporter compact
```

- CI 配置：`.github/workflows/ci.yml`，在 push 与 pull request 时执行 `flutter analyze` 与 `flutter test`。
- 真实契约测试：`test/fixtures/real_contract_test.dart` 使用脱敏后的真实 AstrBot 响应，覆盖会话、命令、配置、人格、模型、Bot、MCP、插件、Skill、IM 等只读接口；登录样本已抓取，认证逻辑由 `test/core/auth_service_test.dart` 覆盖。
- Fixture 分为两层：
  - `test/fixtures/raw/`：本地抓包，可能含真实凭据与消息，**永不提交**。
  - `test/fixtures/sanitized/`：脱敏后提交，供 CI 与本地回放。
- 抓包与脱敏流程见 [test/fixtures/README.md](test/fixtures/README.md)。

## 目录结构

```text
├── docs/                           # 产品、接口、实现状态与设计文档
├── lib/
│   ├── main.dart                   # 应用入口（ProviderScope）
│   ├── app/                        # 路由、应用根组件、主题
│   ├── core/                       # 鉴权、HTTP/SSE、模型、存储、语音等基础设施
│   ├── features/
│   │   ├── onboarding/             # 实例连接、面板登录与证书确认
│   │   ├── chat/                   # 流式对话、命令面板、消息与输入组件
│   │   ├── sessions/               # 会话列表、搜索、重命名与删除
│   │   ├── persona_model/          # Config / Persona / Provider·Model 切换
│   │   ├── artifact/               # HTML/SVG/Mermaid 沙箱预览
│   │   ├── ops_panel/              # Bot / MCP / 插件 / Skill / IM 运维
│   │   └── settings/               # 实例、主题、偏好与证书信任管理
│   └── shared/                     # 跨模块组件与工具
├── test/                           # 单元测试、Widget 测试与真实契约 fixture
├── tool/                           # 抓包与脱敏脚本
└── .github/workflows/              # CI
```

## 文档

- [实现状态](docs/IMPLEMENTATION_STATUS.md)：当前代码到底实现了什么、哪些只是计划
- [产品需求文档（PRD）](docs/PRD.md)：定位、用户、功能需求与里程碑
- [OpenAPI 接口映射](docs/API_MAPPING.md)：鉴权、Scope、接口路径与真实响应要点
- [v0.3.0 封板设计](docs/superpowers/specs/2026-12-30-v0.3.0-release-design.md)：图标、模型刷新、配置管理与本地排队的范围、信息架构和交互
- [v0.3.0 客户端契约](docs/superpowers/specs/2026-12-30-v0.3.0-client-contracts.md)：状态机、数据归属、持久化与验收不变量
- [原型说明](docs/prototype/README.md)：高保真原型与 Flutter 实现的映射
- [v1.0 稳定发布设计](docs/superpowers/specs/2026-12-07-v1-stability-release-design.md)：契约、性能、可靠性、安全与发布工作流
- [Fixture 抓包与脱敏](test/fixtures/README.md)

## 已知限制

1. 当前为 debug 签名包，仅适合内部分发。
2. 杀进程后无法恢复未完成的流式生成；`run_id` 只保存在内存。
3. 断网时只能读取会话列表缓存，不能阅读消息详情。
4. 流式输出期间会重建整条消息，尚未做块级 Markdown 缓存。
5. 不支持 LaTeX、代码语法高亮、图片全屏缩放/保存相册、分片上传。
6. Chat Projects、Threads、cron、知识库不在 v1.0 范围。
7. iOS 仅有宿主工程，未做功能适配。

## License

[MIT](LICENSE)
