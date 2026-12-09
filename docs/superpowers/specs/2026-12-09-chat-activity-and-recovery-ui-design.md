# 聊天过程展示与断线续接交互设计

> 日期：2026-12-09　分支：`dev`　状态：已实现

## 背景

当前聊天页存在两个相互关联的问题：

1. **断流后状态上移、语义错误。** 流式连接中断时，`chat_screen.dart` 在页面顶部展示全局 banner（`连接中断，正在从服务端同步完整回答…` / `可继续接续本次生成`）。但断流发生在某一轮回答内部，服务端往往仍在生成；顶部提示既脱离上下文，又用“继续生成”暗示任务已停止，与实际状态矛盾。
2. **过程信息占用过多纵向空间。** 每段思考是一张带边框的 `ThinkingCard`（结束后才折叠），每个工具调用是一张 56–70px、带阴影和状态胶囊的 `ToolCallCard`。一轮 2 段思考 + 3 个工具约占 300px 以上，且各块视觉权重相同，正文被推得很远。

设计目标是把界面从“展示传输状态”转为“展示任务状态”：连接问题内联、可自愈、尽量无感；思考与工具按 T3 Code 式的渐进披露折叠，默认只占一行。

## 目标

- 断流后若任务未结束，界面继续呈现服务端的思考 / 工具过程，不弹全局“重连”提示。
- 恢复超过 5 秒才出现轻量状态提示，且位置在“模型思考”处，而不是页面顶部。
- 思考与工具默认折叠：一轮结束收成一行摘要；点击摘要展开步骤列表，点击步骤展开参数 / 结果。
- 增加“过程展示”三态设置：自动折叠 / 始终展开 / 隐藏。
- 失败步骤、错误信息不得被折叠掩盖。
- 历史消息、冷启动恢复、进程被杀后续接均适用同一套展示规则。

## 非目标

- 不新增服务端接口，不改变 SSE 协议。
- 不做桌面端 / 平板专属布局。
- 不做按步骤的虚拟滚动或逐条 diff。
- 不改动正文 Markdown 的渲染方式。
- 不引入新的全局 toast / 弹窗体系。

## 已确认的产品决策

| 决策 | 结论 |
| :--- | :--- |
| 重连提示阈值 | 5 秒。5 秒内完全静默，超过 5 秒才显示“仍在生成，正在恢复…” |
| 活动分组 | 采用“整轮摘要行”+“每步一行”两级折叠 |
| 设置项 | 由 `showReasoning` 布尔值升级为三态：自动折叠 / 始终展开 / 隐藏 |

---

## 一、内联连接状态机

### 1.1 状态定义

连接状态不再是页面级状态，而是挂在**当前正在生成的助手消息**上的派生状态：

| 状态 | 触发条件 | 展示 |
| :--- | :--- | :--- |
| `streaming` | 流正常，持续收到事件 | 现有思考 / 工具行，`思考中…` 或工具 `执行中` |
| `silentRecovering` | 检测到流异常结束，开始自动恢复，且未超过 5 秒 | **不增加任何提示**，保留最后状态与已收到内容 |
| `visibleRecovering` | 自动恢复持续超过 5 秒 | 状态行切换为呼吸点 + `仍在生成，正在恢复…`（服务端仍 running）或 `正在恢复连接…`（running 未知） |
| `recovered` | 重新接上流，或服务端历史已给出完整回答 | 静默续接，状态行消失；不弹“已恢复”提示 |
| `terminalError` | 恢复流程放弃（60 次 / 约 2 分钟），或非网络类错误 | 内联错误行 + `重试`；有 `runId` 时给 `继续生成` |
| `authError` | 401 / 403 等鉴权失败 | 保留全局 banner（唯一保留场景） |

### 1.2 阈值与技术超时的关系

- **5 秒**是“用户感知阈值”，只控制 UI 是否出现恢复提示。
- **8 秒**是前台恢复时判断 socket 假死、主动取消并重建连接的技术阈值（现有 `handleAppResumed` watchdog）。
- 两者独立：5 秒到了只改文案，不重建连接；8 秒到了才做连接层动作。

### 1.3 文案表

| 场景 | 文案 |
| :--- | :--- |
| 正常思考 | `思考中…` |
| 工具执行中 | `正在执行 {tool_name}…` / 步骤行内 `执行中` |
| 恢复中且服务端仍在跑（>5s） | `仍在生成，正在恢复…` |
| 恢复中且 running 未知（>5s） | `正在恢复连接…` |
| 冷启动恢复未完成轮次 | `正在恢复完整回答…`（立即显示，不等 5 秒） |
| 恢复失败，可重试 | `暂时无法获取完整回答` + `重试` |
| 恢复失败，run 仍可续 | `连接中断` + `继续生成` |
| 鉴权失效 | 沿用现有全局 banner 文案 |

文案原则：

- 不出现“重连”“SSE”“连接已断开”等技术词；
- 5 秒内用户不应看到任何与连接有关的文字；
- 只有需要用户决策（重试 / 重新登录）时才升级为显式错误。

### 1.4 动画规格

- 恢复态复用“思考位”，不新造全屏 spinner。
- 助手头像外圈做 1.6s 循环呼吸光晕（`accent` 12% → 24% → 12%），透明度动画。
- 状态行文字使用 shimmer 扫光（周期 1.2s），恢复后 200ms 渐变回普通文字。
- 恢复成功后动画直接消失，不播放“完成”动画，避免吸引注意力。
- 冷启动恢复同样使用呼吸光晕，文案为 `正在恢复完整回答…`。

### 1.5 与现有实现的关系

- `interrupted` / `resumable` 保留为内部状态，不再直接驱动 banner。
- 新增控制器派生字段：`recovering`、`recoverySlow`（5 秒后置 true）、`recoveryFailed`。
- 顶部 banner 的显示条件改为：`authError` 或 `recoveryFailed`；传输层抖动不再显示 banner。
- 自动恢复继续以服务端 `GET /chat/sessions/{id}` 为权威；恢复成功后必须把后续事件 append 到**同一个 assistant 消息**，不能新建“重连后”的消息。
- 恢复事件若从 run 起点重放，按现有分段规则去重，避免正文重复。

---

## 二、思考与工具：两级渐进披露

### 2.1 信息架构

把连续的 `ReasoningPart` / `ToolCallPart` 归为一个 **ActivityGroup**（正文 `TextPart` 会打断分组）。每个助手消息可包含多个 ActivityGroup，通常只有一个。

```
折叠态（轮次结束后）
┌────────────────────────────────────────┐
│ ✦ 思考与工具 · 6 步 · 21s · 1 个失败  ⌄ │  34px
└────────────────────────────────────────┘

展开第一级（点击摘要行）
┌────────────────────────────────────────┐
│ ✦ 思考与工具 · 6 步 · 21s · 1 个失败  ⌃ │
│   ✨ 思考 · 4s                       ⌄ │  30px/步
│   🛠 web_search · 1.2s · 成功        ⌄ │
│   🛠 fetch_page · 0.6s · 失败 ⚠      ⌃ │  失败默认展开
│   ✨ 思考 · 2s                       ⌄ │
└────────────────────────────────────────┘

展开第二级（点击单个步骤）
│   参数 · ARGUMENTS                      │
│   { "query": "..." }                    │
│   结果 · RESULT                         │
│   ...                                   │
```

### 2.2 折叠规则

| 时机 | 行为 |
| :--- | :--- |
| 流式中 | 组头保持可见并显示实时状态（`思考中…` / `正在执行 X…`）；组内只展示**当前步骤**的内容，已完成步骤压成一行，不累计高度 |
| 轮次完成 | 若用户本轮未手动操作过该组，自动收成摘要行；若用户手动展开过，保持展开（锁定） |
| 用户点击组头 | 展开 / 收起步骤列表；任意手动操作即锁定该组，本轮不再自动折叠 |
| 用户点击步骤行 | 展开 / 收起该步骤详情（思考全文 / 工具参数与结果） |
| 步骤失败 | 该步骤自动展开，组头追加 `· N 个失败`，组本身若已折叠则自动展开一次 |
| 用户已上滑离开底部 | 不自动折叠，避免阅读位置跳动；用户回到底部后再按规则处理 |
| 切换会话 / 重建列表 | 展开状态按 `message.id` 记忆，不因重建丢失 |

### 2.3 数据与识别

- 分组基于 `message.parts` 的相邻关系，纯前端派生，不新增持久化结构。
- 步骤稳定 key：
  - 工具：`ToolCallInfo.id`（缺失时用 `message.id + index`）；
  - 思考：`message.id + partIndex`（parts 只追加，索引稳定）。
- 组耗时优先使用各步骤 `durationMs` 之和；缺失时降级为“不显示耗时”，不估算。
- 组头步数 = 组内 reasoning + tool 数量；失败数 = `ToolCallStatus.error` 数量。
- 历史消息无工具段时按思考段正常分组；两者都没有则不渲染组。

### 2.4 视觉规格

| 元素 | 规格 |
| :--- | :--- |
| 组头 | 高 34px，左侧 15px `auto_awesome` 图标，文案 12.5px / w500，右侧 16px chevron |
| 步骤行 | 视觉高 30px，图标 14px，标题 12.5px，耗时 / 状态 10.5px `subtle` |
| 点击区域 | 通过上下 6–7px padding 保证 ≥44px 命中区 |
| 容器 | 组头使用 `accentFaint` 背景 + 13px 圆角；步骤区无独立卡片、无阴影、无状态胶囊 |
| 展开动画 | `AnimatedSize` 180ms `easeOutCubic`；chevron 160ms 旋转 |
| 颜色 | 全部复用现有 token：`accent` / `muted` / `subtle` / `success` / `warning` / `danger` |
| 长内容 | 工具结果 `maxHeight: 240`，参数 `maxHeight: 200`，沿用 `CodeBlock` |

删除现有 `ToolCallCard` 的卡片式外观；`ThinkingCard` 的流式展开能力迁移到 ActivityGroup 的“当前步骤”逻辑。

---

## 三、三态设置

### 3.1 取值

```dart
enum ActivityDisplay { autoCollapse, alwaysExpand, hidden }
```

| 取值 | 行为 | 是否向模型请求 reasoning |
| :--- | :--- | :--- |
| `autoCollapse`（默认） | 流式中展开当前步骤，完成后收起为摘要行 | 是 |
| `alwaysExpand` | 组与步骤详情默认全部展开，用户仍可手动收起 | 是 |
| `hidden` | 不渲染思考和工具，仅保留正文；错误仍以内联错误行显示 | 否 |

### 3.2 存储与迁移

- 新键：`chat_activity_display_v1`，值为枚举 name。
- 旧键 `showReasoning`（默认 `true`）只读一次做迁移：
  - `true` → `autoCollapse`
  - `false` → `hidden`
- 迁移后写入新键；旧键保留但不再读取，避免回滚版本丢设置。
- 设置页把开关换成三选一（推荐用分段控件或 RadioListTile），并给出单行说明：
  - 自动折叠：过程收起为一行，点击展开
  - 始终展开：完整展示思考与工具
  - 隐藏：只显示回答正文

> 注意：`chat_controller.dart` 中 `enableReasoning` 目前直接取 `showReasoning`，需改为 `activityDisplay != hidden`，否则“隐藏”仍会消耗模型的 reasoning token。

---

## 四、组件结构

```
message_view.dart
└── _AssistantMessage
    ├── _buildBlocks(parts) -> List<Block>
    │     ActivityGroupBlock / TextBlock / ArtifactBlock / ImageBlock / ErrorBlock
    ├── ChatActivityGroup        // 新增，替代逐 part 渲染 ThinkingCard/ToolCallCard
    │     ├── _ActivityHeader    // 摘要行 / 实时状态
    │     ├── _ActivityStepRow   // 单步一行（reasoning / tool 共用）
    │     └── _StepDetail        // 思考全文 / 参数 / 结果 / 错误
    └── _TurnStatusFooter        // 新增：思考中 / 恢复中 / 已停止 / 错误
```

行为说明：

- `ChatActivityGroup` 为 StatefulWidget，内部维护 `_expanded`、`_stepExpanded`；用户首次点击后置 `_locked = true`。
- 轮询 / 流式重建导致 `widget.message` 变化时，仅当 `!locked` 且 `streaming` 从 true 变 false 时自动收起。
- `_TurnStatusFooter` 统一渲染底部状态，避免 `isThinkingEmpty` 的判断散落在 message_view 中。
- 设置 `hidden` 时 `_buildBlocks` 过滤掉 ActivityGroupBlock；`ErrorPart` 不受影响。

---

## 五、边界情况

1. **恢复中收到重复事件**：同一 `runId` 的历史事件重放，需要按现有 append 逻辑去重，不能重复追加思考段落。
2. **冷启动恢复**：本地快照只有 `text` / `reasoning`，无工具步骤；先用快照渲染，服务端 history 到达后补齐工具步骤和耗时。组头在补齐前显示 `正在恢复…`，不显示步数结论。
3. **服务端无 `is_running` 字段**：按“running 未知”处理，5 秒后显示 `正在恢复连接…`，不谎称“仍在生成”。
4. **历史会话无 thinking / tool 数据**：只渲染正文，不留空组。
5. **思考 / 工具连续出现但中间夹了空 TextPart**：空文本不打断分组。
6. **组内只有失败工具**：组头直接显示 `1 个失败`，自动展开。
7. **用户手动展开后轮次结束**：尊重用户，不收起；下次进入会话按默认折叠重新开始。
8. **`hidden` 模式下恢复失败**：仍要显示内联错误行与重试，不能因为隐藏过程而隐藏故障。
9. **超长思考**：展开后使用现有 Markdown 渲染与滚动容器，避免单条无限撑高。

---

## 六、实现拆分

1. **设置层**：新增 `ActivityDisplay`，迁移旧键，改 `SettingsController`、`settings_screen.dart`、`chat_controller.dart` 的 `enableReasoning`。
2. **控制器**：新增 `recoverySlow` 5 秒计时、`recoveryFailed`，恢复成功后清除；banner 条件改为仅鉴权错误 / 最终失败。
3. **消息视图**：新增 `ChatActivityGroup` 与 `_TurnStatusFooter`，`_buildBlocks` 分组，移除逐 part 的旧卡片渲染。
4. **视觉**：组头 / 步骤行 / 两级展开动画 / 呼吸光晕与 shimmer。
5. **测试**：
   - 控制器：5 秒阈值（fake async）、恢复成功清除、最终失败内联错误、banner 不再出现。
   - 组件：流式展开、完成后收起、手动展开锁定、失败自动展开、hidden 模式、历史无工具段。
   - 设置：旧键迁移、三态持久化。

## 七、验收标准

- [ ] 断流后 5 秒内界面没有任何连接相关提示，已收到的内容保持可见。
- [ ] 服务端仍在生成时，恢复后思考 / 工具事件继续流入同一助手气泡。
- [ ] 恢复超过 5 秒，状态出现在思考位，带呼吸动画，不出现顶部 banner。
- [ ] 一轮 6 个步骤在完成后只占一行（约 34px）。
- [ ] 点击摘要行展开步骤，点击步骤展开详情；失败步骤默认展开。
- [ ] 用户手动展开后，轮次结束不自动收起。
- [ ] 设置三态生效，`hidden` 不再请求 reasoning，旧设置自动迁移。
- [ ] 冷启动恢复、历史消息、鉴权失败三条路径均有明确且不误导的展示。

## 八、实现记录（2026-12-09）

- `ChatRecoveryPhase` 与 `ChatState.recoveryPhase` / `serverRunning`：`lib/features/chat/application/chat_controller.dart`。5 秒阈值通过 `ChatController.recoveryHintDelay` 注入，测试使用 200ms。
- 断流后先自动调用 `resumeRun()` 续流，续流失败（404 / 网络错误）回退到 `_recoverSession()` 历史轮询；续流事件继续写入同一个 assistant 消息，并按前缀规则去重。
- `ChatActivityGroup` / `ChatActivity` / `ActivityStep` / `ChatRecoveryStatus`：`lib/features/chat/presentation/widgets/chat_activity.dart`，替换已删除的 `thinking_card.dart`。
- 三态设置：`ActivityDisplay`（`lib/core/models/activity_display.dart`），`SettingsRepository.loadActivityDisplay()` 读取新键 `chat_activity_display_v1`，旧键 `chat_show_reasoning_v1` 仅在缺失时用于迁移。
- `hidden` 模式同时关闭 `enableReasoning`，避免隐藏后仍消耗推理 token。
- 测试：`test/core/activity_display_setting_test.dart`、`test/features/chat_reconnect_ui_test.dart`、`test/features/chat_activity_group_test.dart`、`test/features/chat_message_activity_test.dart`。
