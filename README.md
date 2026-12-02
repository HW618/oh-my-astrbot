# Oh My AstrBot

一个对标 Claude 移动端体验的 **AstrBot** 跨平台移动客户端，基于 AstrBot OpenAPI（v4.18.0+ `/api/v1`）与 Flutter 构建（Android 优先，后续支持 iOS）。

## 设计原型

高保真交互原型位于 [`docs/prototype/index.html`](docs/prototype/index.html)，包含连接实例、对话工作台、会话抽屉、配置切换、Artifact 预览、轻运维、设置与深浅主题。

实现映射、设计令牌与 M1–M3 落地顺序见 [`docs/prototype/README.md`](docs/prototype/README.md)。原型的设计工作区为 Open Design 项目 `Oh My AstrBot`。

## 环境准备与初始化说明

> 当前仓库已完成 Dart/Flutter 应用层目录结构与配置初始化。由于初始化环境未检测到本地 Flutter SDK，原生平台宿主目录（`android/`、`ios/`）需在安装 Flutter SDK 后执行以下命令生成：

```bash
# 1. 生成 Android 与 iOS 原生工程壳（不会覆盖已有的 lib/ 与 pubspec.yaml）
flutter create . --platforms=android,ios --project-name oh_my_astrbot

# 2. 拉取依赖
flutter pub get

# 3. 运行测试或启动调试
flutter run
```

## 目录架构（Feature-First Clean Architecture）

```text
├── docs/                           # 产品文档（PRD、OpenAPI 接口映射等）
├── lib/
│   ├── main.dart                   # 应用入口（ProviderScope）
│   ├── app/                        # 路由、应用根组件、Claude 风格主题系统
│   ├── core/                       # 基础设施层（HTTP/SSE 客户端、安全存储、Scope 模型、平台能力抽象）
│   ├── features/                   # 业务特性模块（按高内聚垂直切分）
│   │   ├── onboarding/             # 实例连接、API Key 鉴权与 Scope 体检
│   │   ├── chat/                   # 流式对话、Thinking/Tool Call 卡片、多模态输入
│   │   ├── sessions/               # 侧边栏会话列表、搜索、重命名与删除
│   │   ├── persona_model/          # Persona 人格与 Provider/Model 切换
│   │   ├── artifact/               # HTML/SVG/Mermaid 沙箱预览
│   │   ├── ops_panel/              # Bot 状态、插件/MCP 管理、IM 主动发消息
│   │   └── settings/               # 多服务器实例管理、外观设置、诊断工具
│   └── shared/                     # 跨模块通用组件与工具函数
└── test/                           # 单元测试与 Widget 测试
```
