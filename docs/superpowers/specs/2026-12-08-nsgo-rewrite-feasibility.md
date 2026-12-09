# NSGo 重写可行性分析：一套代码多端运行

| 文档属性 | 内容 |
| :--- | :--- |
| **评估对象** | 用 [NSGo](https://nsgo.dev/) 重写 Oh My AstrBot 客户端 |
| **代码基线** | `dev` @ `67edc98`（评估分支：`analysis/nsgo-multiplatform`） |
| **NSGo 版本** | `v0.5.0`（2026-12-04 发布，`go.mod` 要求 Go 1.27.4） |
| **评估日期** | 2026-12-08 |
| **结论** | **技术上可行，但不建议现在为"多端"而整体重写**；建议先做 3～4 天的 NSGo 试点，再决定是否迁移 |

---

## 0. 结论摘要

1. **"一套代码多端"不是 NSGo 独有的能力。** 当前客户端已是 Flutter 单代码库，Android 之外只是没有启用/适配 iOS、桌面和 Web 目标。仅以"多端"为目标，补齐 Flutter 平台目录的成本远低于换框架重写。
2. **NSGo 的能力覆盖面足以承载本客户端。** 网络/SSE、自签证书校验、JWT、安全存储、Markdown（含表格、代码复制、高亮、流式渲染）、思考/工具调用卡、`/` 命令面板、附图上传、Artifact WebView、STT/TTS、分享导出、主题，都能在 NSGo 找到对应能力；`ui/chat` 组件与本项目对话界面高度同构。
3. **真正的收益是"原生控件 + Go 技术栈 + 多端一致"**，而不是多端本身。代价是 **9.7k 行表现层 + 72 处测试的完整重写**，以及接受一个 **pre-1.0、无稳定 API** 的框架。
4. **主要风险是框架成熟度，而不是功能缺口。** NSGo 明确声明 API 不稳定、变更快；Android 列表帧节奏、iOS 部分服务的真机验收仍是其路线图未完成项。
5. **建议路径：** 先按第 7 节做 NSGo 试点（不触碰主分支），用第 8 节的验收标准判断；在试点通过前，多端诉求用 Flutter 补齐平台更稳妥。

---

## 1. 现状盘点（重写对象的真实体量）

| 维度 | 数据 | 说明 |
| :--- | :--- | :--- |
| Dart 代码 | **17,865 行**（`lib/`） | `core` 4,894；`features` 11,101；`app` 1,009；`shared` 789 |
| 表现层 | **9,707 行** | `lib/**/presentation/**`，重写的主体 |
| 测试 | 72 处 `test(...)`（README 记录 86 项通过） | `test/` 2,028 行，含真实契约 fixture |
| 平台目录 | 仅 `android/`、`ios/`（iOS 未适配功能） | 无 `web/`、`macos/`、`linux/`、`windows/` |
| 直接依赖 | 21 个 | `dio`、`flutter_riverpod`、`go_router`、`webview_flutter`、`speech_to_text`、`flutter_tts`、`flutter_secure_storage` 等 |
| 特性面 | 连接/鉴权、SSE 对话、会话、附件、Config/Persona/Model、Artifact、语音、轻运维 | 见 [IMPLEMENTATION_STATUS](../IMPLEMENTATION_STATUS.md) |

**关键事实：** 表现层占整个代码库的 54%，且大量是本项目特有的交互细节（Claude 风排版、IME 自动聚焦、流式增量、思考/工具卡、Artifact 沙箱）。这些必须逐屏重写，无法从 Dart 直接复用。

---

## 2. NSGo 是什么（与本次评估相关的部分）

- Go 负责逻辑、响应式图和布局，各平台用自己的原生控件绘制；目标包括 **Android、iOS、macOS、Windows、Linux、Web、tvOS、watchOS**，HarmonyOS 与小程序的实验性支持。（[NSGo 总览](https://nsgo.dev/llms.txt)）
- 版本 **v0.5.0**，官方描述为 "early，无稳定 API，变更快"，要求 **Go 1.27.4+**，在 Mac 上可构建全部目标（Apple 目标需要 Xcode）。
- 生态提供可直接拷贝进项目的组件：`ui/chat`、`code-editor`、`file-picker` 等；`base/textview` 支持 Markdown/HTML、表格、代码块复制与高亮、流式渲染，并可挂 `nsgo-formula`（TeX）与 `nsgo-diagram`（Mermaid）插件。

---

## 3. 能力映射（Flutter → NSGo）

| 现有模块 | 现有实现 | NSGo 对应能力 | 判断 |
| :--- | :--- | :--- | :--- |
| HTTP / 超时 / 拦截器 | `dio` | Go `net/http`；`core.NewResource` 管理加载/取消 | ✅ 直接替代 |
| SSE 流式对话 | `dio` + 自写 SSE 解析 | `net/http` 读 `text/event-stream`，结果经 `cx.Post` 回写信号 | ✅ 可行（Web 目标需另测） |
| 自签证书指纹信任 | `HttpClient.badCertificateCallback` + SHA-256 | `crypto/tls` 的 `InsecureSkipVerify` + `VerifyPeerCertificate` 做同等指纹校验 | ✅ 等价，作用域仍限单实例 |
| JWT 解析/续登 | `dart` 手写 + 拦截器 | Go JWT 库；过期检查与 401 重试逻辑照搬 | ✅ |
| 密码/JWT 安全存储 | `flutter_secure_storage` | `cx.Secrets()`（Keystore/Keychain/凭据管理器/Secret Service） | ✅ 平台覆盖一致 |
| Profile/草稿/会话缓存 | `shared_preferences` + 文件 | `cx.Storage()`、`cx.DataDir()` | ✅ |
| Markdown / GFM 表格 / 代码块复制 | `flutter_markdown` + 自写 `code_block` | `base/textview`（表格、代码块、`CopyAction`、`Highlighter`、`Streaming`） | ✅ 且多出语法高亮 |
| LaTeX / Mermaid | ❌ 未实现（路线图项） | `nsgo-formula` / `nsgo-diagram` 插件 | ✅ 净收益 |
| 思考过程卡 | 自写 `thinking_card` | `ui/chat` 的 `Reasoning` | ✅ 同构 |
| Tool Call / MCP 卡 | 自写 | `ui/chat` 的 `Activity` / `Step` | ✅ 同构 |
| 输入框 + 发送/停止 + IME 自动聚焦 | 自写 `composer` + `FocusNode` | `ui/chat.Composer`（`AutoFocus`、`Ref.Focus`、附件、`Triggers`） | ✅ 且 `/` 命令面板可直接映射为 `Triggers` |
| 会话列表/搜索/批量删除 | 自写列表 + `showModalBottomSheet` | `core.List` / `ui` 列表 + `menu` / `dialog` | ✅ |
| Artifact HTML/SVG 预览 | `webview_flutter` + 本地文件 | `core.WebView`（支持内联 HTML、`Subresources` 限制、`OnDownload`） | ✅ |
| 分享/导出 | `share_plus` | `cx.Share`（文件/文本），或 `cx.SaveFile` | ✅ |
| 图片/文件/拍照上传 | `image_picker`、`file_picker` | `cx.PickImages`、`cx.PickFiles`、`cx.TakePhoto` | ✅ |
| 语音输入 / 朗读 | `speech_to_text` / `flutter_tts` | `cx.StartSpeech` / `cx.Speak` | ✅（平台差异见 §5） |
| 主题（暖纸感/衬线标题） | 自写 `ThemeData` + 字体回退 | `core.Style` + 主题 YAML；`GlassEffect` 可做更接近原生的质感 | ✅ 需重调视觉 |
| 路由/抽屉/页面转场 | `go_router` | `base.NavPage` / 导航栈 / 抽屉 | ✅ |
| 多语言 | 硬编码中文 | `locales/` YAML + ICU（`dev/build/test` 强制检查） | ⚠️ 新增工作量，但可控 |
| 单测/Widget 测试 | `flutter test` 72 处 | `nsgotest` 按文案/角色/TestID 驱动 | ⚠️ 全部重写 |
| CI | GitHub Actions `flutter analyze/test` | `go tool nsgo check/test/build` | ✅ 需重配 |

**结论：** 没有发现"NSGo 做不到"的硬缺口；缺口集中在工程量、视觉还原和生态成熟度。

---

## 4. 平台矩阵与真实收益

| 目标 | 现在（Flutter） | 换 NSGo 后 | 收益 |
| :--- | :--- | :--- | :--- |
| Android | ✅ 主力交付 | ✅ 原生控件 | 观感/性能更像原生 |
| iOS | 🟡 仅有宿主工程 | ✅ 支持（部分服务真机验收待补） | **实打实的新增能力** |
| macOS / Windows / Linux | ❌ 未启用 | ✅ 直接支持 | 桌面端可用 |
| Web | ❌ 未启用 | ✅ 支持，但见 §5 的 CORS/证书限制 | 价值取决于部署场景 |
| HarmonyOS / 小程序 | ❌ | 🧪 实验性 | 暂不作为依据 |

注意：Flutter 同样能覆盖 Android/iOS/桌面/Web。**换 NSGo 的收益是"原生控件 + Go"，不是"多端"本身。**

---

## 5. 需要提前验证的差异点（容易踩坑）

1. **Web 目标对接自托管实例存在现实障碍**
   - 浏览器直连 `http://192.168.x.x:6185` 会受 CORS、混合内容（HTTPS 页面禁止 HTTP 请求）、自签证书三重限制；证书指纹信任在浏览器里也无法实现。
   - 若 AstrBot 未开放 CORS，Web 端需要外加反代/中继。**建议把 Web 视为"可选项"，不作为重写理由。**
2. **Web 目标没有安全存储**：`cx.Secrets()` 在 Web 返回不可用，JWT/密码只能走服务端 Cookie 或降级方案。
3. **鉴权图片需要手动取字节**：`core.Image` 不支持自定义请求头，聊天图片需带 JWT 拉取后以 bytes 交给 `Image`。
4. **iOS/Android 网络策略需真机验收**：Go 走自有 socket 栈，明文 HTTP、自签证书、局域网访问的行为与 Flutter 的 `HttpClient` 不完全一致，必须在目标机验证。
5. **Android 列表帧节奏是 NSGo 未完成项**（其路线图明确列出）。本项目是长列表 + 流式 Markdown，重写后需实测滚动与流式重绘。
6. **工具链门槛**：本机 `go1.25.14`，NSGo 要求 `go 1.27.4+`；`nsgo` 命令未安装。CI 与本地都要升级。
7. **i18n 是强制项**：NSGo 要求所有用户可见文案进入 `locales/`，当前硬编码中文需要一次性抽出。
8. **框架 API 不稳定**：`ui/chat` 等组件以"拷贝进项目"的方式引入，需随版本用 `nsgo add ...@version` 升级并处理冲突。

---

## 6. 工作量与成本（粗估，非承诺）

以"1 名熟悉 Go、初次使用 NSGo 的开发者"为假设：

| 阶段 | 内容 | 估算 |
| :--- | :--- | :--- |
| 试点 | 登录/证书/SSE 对话/Artifact 四屏 | 3～4 天 |
| 核心逻辑移植 | 网络、鉴权、模型、SSE、存储（4.9k 行 Dart → Go） | 1.5～2 周 |
| 表现层重写 | 对话、会话、设置、运维、Artifact（9.7k 行） | 3～4 周 |
| 测试与 CI | `nsgotest` 重写 + fixture 回放 + 构建流水线 | 1～1.5 周 |
| iOS/桌面适配 | 布局、权限、分享、语音、真机验收 | 1～2 周 |
| **合计（Android 功能对齐 + iOS/桌面可用）** | | **约 7～10 周（≈2 人月）** |

对照：Flutter 补齐多端（生成平台目录、iOS 适配、桌面/Web 验证）通常在 **1～2 周**量级，且不破坏现有测试与交互。

---

## 7. 三条路径对比

| 路径 | 做法 | 成本 | 风险 | 适用前提 |
| :--- | :--- | :--- | :--- | :--- |
| **A. 保持 Flutter，补齐多端**（推荐先做） | `flutter create --platforms=ios,web,macos,windows,linux .`，按端适配 | 低 | 低（`webview_flutter` 不支持 Web，需降级方案） | 目标是"尽快多端可用" |
| **B. NSGo 试点（并行、隔离）** | 新仓库/新目录做 4 屏原型，验证 §5 与 §8 | 低（3～4 天） | 极低（不影响主分支） | 想验证"原生 + Go"是否值得 |
| **C. NSGo 全量重写** | 照 §6 执行，替换现有客户端 | 高（≈2 人月） | 高（pre-1.0 API、生态、回归） | 明确要把技术栈换成 Go，并接受长期跟进框架演进 |

**建议：A + B 并行。** 用 A 满足近期多端诉求，用 B 拿到真实数据后再决定 C。

---

## 8. 如果做试点：验收标准

试点只做四屏，但每屏都要能"杀死方案"：

1. **连接页**：HTTP/HTTPS、自签证书 SH-256 指纹确认、Dashboard 登录、TOTP。
   - 通过标准：Android 与 iOS 真机都能连上自签 HTTPS 实例；错误证书被拒。
2. **对话页**：SSE 流式输出、Markdown/表格/代码复制、思考折叠、工具调用卡、停止生成。
   - 通过标准：1,000 字以上流式回复不掉帧、不闪半截 Markdown；停止后状态正确。
   - 记录：流式期间帧耗时（对照现有 Flutter 版本）。
3. **Artifact 页**：HTML/SVG 内联渲染、预览/源码切换、分享。
   - 通过标准：脚本被沙箱限制、外链不外跳、分享文件可打开。
4. **会话列表**：100+ 会话滚动、搜索、重命名、批量删除。
   - 通过标准：滚动无明显掉帧（记录帧耗时），删除后列表与缓存一致。

附加检查：`nsgo check -target android,ios`、`nsgo test`、Release 包体积、冷启动时间。

---

## 9. 风险清单

| 风险 | 等级 | 缓解 |
| :--- | :--- | :--- |
| NSGo pre-1.0，API/组件频繁变更 | 高 | 锁版本；组件用 `nsgo add @version` 管理；预留升级预算 |
| 表现层重写引入回归 | 高 | 保留 fixture 契约测试；逐屏对照验收 |
| Android 长列表/流式性能 | 中 | 试点先测；必要时用 `core.List` 分片 + 块级 Markdown |
| Web 端 CORS/证书/存储限制 | 中 | 不承诺 Web；确需时加中继或仅在 HTTPS 同源部署 |
| iOS/桌面服务差异（语音、分享、权限） | 中 | 按平台能力开关（`Env().Can*`）做优雅降级 |
| 团队 Go/NSGo 经验不足 | 中 | 试点即培训；先读 `examples/gallery` 与 `ui/chat` 源码 |
| 工具链升级（Go 1.27.4+、Xcode） | 低 | 先在独立环境验证，再改 CI |

---

## 10. 验证来源

- NSGo 官方文档与版本：<https://nsgo.dev/llms.txt>、<https://nsgo.dev/docs/roadmap>（`v0.5.0`，`go 1.27.4`）
- 网络与证书：<https://nsgo.dev/docs/networking.md>
- 语音与音频：<https://nsgo.dev/docs/media.md>
- 文本/Markdown/流式：<https://nsgo.dev/docs/text.md>
- WebView：<https://nsgo.dev/docs/web-views.md>
- 文件、照片与安全存储：<https://nsgo.dev/docs/files.md>
- 可拷贝组件（`chat`）：<https://nsgo.dev/docs/copying-components.md>、`ui/chat` 源码
- 本仓库：`README.md`、`docs/IMPLEMENTATION_STATUS.md`、`lib/**` 统计（2026-12-08）
