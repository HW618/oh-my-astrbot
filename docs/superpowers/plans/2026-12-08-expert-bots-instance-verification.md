# 专家 Bot 实例验证清单

> 日期：2026-12-08　分支：`feat/persona-studio`　对应设计：[专家 Bot 与独立工作区设计](../specs/2026-12-08-expert-bots-workspace-design.md)
>
> 目的：在真实 AstrBot 实例上验证 Persona 写接口、首条消息人格绑定、Project 工作区与模型绑定，决定 v1 的最终范围。

## 0. 准备

### 0.1 安全约束

- 优先使用测试实例；若只能用主实例，所有测试实体统一加 `__bot_probe_` 前缀。
- 不删除、不改名任何已有的真实 Persona、Project、Session。
- 结果记录中不要粘贴 JWT、密码、API Key；只保留状态码、字段名和脱敏后的响应片段。
- 每一步先记录 HTTP 状态码，再解析响应；失败本身就是结论，不要用 `set -e` 在第一个失败处中断。

### 0.2 工具

- `curl`、`jq`。
- 管理员账号；若开启 TOTP，准备动态码。
- 浏览器可访问同一实例的 WebUI（用于抓包对照）。

### 0.3 环境变量

```bash
export ASTRBOT_BASE="http://192.168.1.10:6185"
export ASTRBOT_USER="admin"
read -s ASTRBOT_PASS
export ASTRBOT_PASS
export API="$ASTRBOT_BASE/api/v1"

export TOKEN=$(curl -sS -X POST "$API/auth/login" \
  -H 'Content-Type: application/json' \
  -d "{\"username\":\"$ASTRBOT_USER\",\"password\":\"$ASTRBOT_PASS\"}" \
  | jq -r '.data.token')

export AUTH="Authorization: Bearer $TOKEN"
echo "${TOKEN:0:12}..."
```

开启 TOTP 时，在登录 body 中追加 `,\"code\":\"123456\"`。

### 0.4 结果记录表

每项填写一行，最后汇总到第 9 节：

| ID | 检查项 | 期望 | 实际 | 证据 | 结论 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| V1-1 | Persona 创建 | 200/201 | | 状态码 + 响应字段 | 通过/失败 |

## 1. 能力探测（约 5 分钟）

### V1-1 登录与只读接口

```bash
curl -sS -o /tmp/probe_personas.json -w '%{http_code}\n' \
  "$API/personas?scope=persona" -H "$AUTH"
jq '.data | length' /tmp/probe_personas.json
```

记录：状态码、数组长度、元素字段名（确认是否只有 `persona_id` / `system_prompt`）。

### V1-2 Persona 写接口（决定 Go / No-Go）

```bash
curl -sS -o /tmp/probe_persona_create.json -w '%{http_code}\n' \
  -X POST "$API/personas" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "persona_id": "__bot_probe_persona__",
    "system_prompt": "你是探针人格。你的唯一暗号是 PINEAPPLE-7391。每次回复的第一行必须原样输出这个暗号，然后再回答。",
    "begin_dialogs": ["探针已就绪。"]
  }'
jq '.' /tmp/probe_persona_create.json
```

判定：

- 200/201：写接口存在。
- 404/405：实例缺少该路由，v1 只能做只读；需要升级 AstrBot。
- 422：字段或命名不符合约束；记录错误体。

### V1-3 Project 与工作区接口

```bash
curl -sS -o /tmp/probe_projects.json -w '%{http_code}\n' \
  "$API/chat/projects" -H "$AUTH"
jq '.' /tmp/probe_projects.json
```

若列表为空，按第 4 节创建测试项目后再看响应结构。

## 2. Persona CRUD、文件夹与改名（约 10 分钟）

### V2-1 创建后读取

```bash
curl -sS -o /tmp/probe_persona_get.json -w '%{http_code}\n' \
  "$API/personas/__bot_probe_persona__" -H "$AUTH"
jq '.' /tmp/probe_persona_get.json
```

确认返回字段：`persona_id`、`system_prompt`、`begin_dialogs`、`tools`、`skills`、`folder_id`、`sort_order`、`created_at`、`updated_at`。

### V2-2 更新提示词

```bash
curl -sS -o /tmp/probe_persona_update.json -w '%{http_code}\n' \
  -X PUT "$API/personas/__bot_probe_persona__" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "persona_id": "__bot_probe_persona__",
    "system_prompt": "你是探针人格。你的唯一暗号是 PINEAPPLE-7391。每次回复的第一行必须原样输出这个暗号。当前版本：v2。"
  }'
```

重新 GET，确认 `system_prompt` 已变化，`updated_at` 是否更新。

### V2-3 改名语义（决定名称是否可编辑）

```bash
curl -sS -o /tmp/probe_persona_rename.json -w '%{http_code}\n' \
  -X PUT "$API/personas/__bot_probe_persona__" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "persona_id": "__bot_probe_persona_renamed__",
    "system_prompt": "改名测试。暗号 PINEAPPLE-7391。"
  }'
```

随后分别 GET 旧 ID 与新 ID：

```bash
curl -sS -o /dev/null -w 'old=%{http_code}\n' \
  "$API/personas/__bot_probe_persona__" -H "$AUTH"
curl -sS -o /dev/null -w 'new=%{http_code}\n' \
  "$API/personas/__bot_probe_persona_renamed__" -H "$AUTH"
```

判定：

- 旧 404、新 200：支持改名，v1 可提供重命名。
- 两者都 200：可能产生副本，v1 保持“名称只读”。
- 422/409：名称不可改，按设计执行“复制并改名”。

### V2-4 重名与非法名称

```bash
curl -sS -o /tmp/probe_persona_dup.json -w '%{http_code}\n' \
  -X POST "$API/personas" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"persona_id":"__bot_probe_persona_renamed__","system_prompt":"重复名称测试"}'
```

再测试一个中文名称和一个超长名称，记录允许的长度与字符集。若改名已产生副本，先用返回的新 ID 清理。

### V2-5 文件夹、移动、排序、删除

```bash
# 新建文件夹
curl -sS -o /tmp/probe_folder.json -w '%{http_code}\n' \
  -X POST "$API/persona-folders" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"name":"__bot_probe_folder__"}'

# 移动人格
curl -sS -o /tmp/probe_move.json -w '%{http_code}\n' \
  -X POST "$API/personas/move" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"persona_id":"__bot_probe_persona_renamed__","folder_id":"<FOLDER_ID>"}'

# 树
curl -sS "$API/personas/tree" -H "$AUTH" | jq '.'

# 排序
curl -sS -o /tmp/probe_reorder.json -w '%{http_code}\n' \
  -X POST "$API/personas/reorder" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"items":[{"id":"__bot_probe_persona_renamed__","type":"persona","sort_order":0}]}'
```

删除文件夹前确认其中的人格是回根目录还是被一起删除；记录行为，再删除测试文件夹。

## 3. 首条消息人格绑定（最关键）

### V3-0 先用 WebUI 抓包（推荐第一步）

在浏览器打开 AstrBot WebUI：

1. 打开开发者工具 → Network → 勾选 Preserve log、只看 Fetch/XHR。
2. 新建一个 ChatUI 会话。
3. 选择测试人格 `__bot_probe_persona_renamed__`。
4. 发送第一条消息“只回复 OK”。
5. 记录请求顺序与 payload：
   - 建会话的请求；
   - 是否 PATCH 了 conversation，是否带 `user_id`；
   - 是否调用 `/sessions/rules`，`umo` 与 `rule_value` 的真实结构；
   - 发送 `/chat` 时是否带 `persona_id`、`config_id`、`provider_id`/`model`。

这一步是服务端支持路径的“标准答案”，优先级高于下面的猜测式验证。若 WebUI 也没有在首条消息前绑定人格，说明服务端本身不支持，客户端的降级方案必须调整。

### V3-1 建会话并立即绑定

```bash
SID=$(curl -sS "$API/chat/sessions/new?platform_id=webchat" -H "$AUTH" \
  | jq -r '.data.session_id')
echo "SID=$SID"

# 当前客户端缺失 user_id；这里显式带上
curl -sS -o /tmp/probe_bind.json -w '%{http_code}\n' \
  -X PATCH "$API/conversations/$SID?user_id=$ASTRBOT_USER" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"persona_id":"__bot_probe_persona_renamed__"}'
jq '.' /tmp/probe_bind.json

# 直接读 conversation，看 persona_id 是否已持久化
curl -sS -o /tmp/probe_conv_before.json -w '%{http_code}\n' \
  "$API/conversations/$SID?user_id=$ASTRBOT_USER" -H "$AUTH"
jq '.' /tmp/probe_conv_before.json
```

记录：

- PATCH 状态码；
- GET 是否 404（会话尚未创建）；
- GET 响应中是否出现 `persona_id`。

### V3-2 首条消息是否使用人格

```bash
curl -sS -N -X POST "$API/chat" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{
    \"message\": \"只回复 OK\",
    \"username\": \"$ASTRBOT_USER\",
    \"session_id\": \"$SID\",
    \"flags\": {\"enable_streaming\": true, \"enable_reasoning\": true}
  }" | tee /tmp/probe_first_turn.sse
```

判定：第一条助手回复是否包含 `PINEAPPLE-7391`。

- 包含：首条消息前绑定成功。
- 不包含但无报错：人格未生效，进入 V3-3。
- 4xx：记录错误体，可能是 `user_id`、会话或人格不存在。

发送后再读一次 conversation，确认 `persona_id` 是否出现在元数据里。

### V3-3 发送后绑定（降级路径）

在同一会话发送第二条消息前，再执行一次 V3-1 的 PATCH，然后发送“只回复 SECOND”。若第二条包含暗号、第一条没有，说明服务端只支持会话建立后绑定。

产品结论：

- 若只能后绑定，v1 首屏必须明确提示“首条回复可能不是该人格”；或者改为先发送一条极短的初始化消息再进入正式对话（不推荐，会污染历史）。

### V3-4 `/sessions/rules` 路径（仅在 V3-1 失败时）

先不要猜 `umo`。从 WebUI 抓包拿到真实 `umo` 与 `rule_value` 结构后再复现。当前客户端把 `rule_value` 作为字符串发送，官方规范中它是 `DynamicConfig` 对象；若 WebUI 结构不同，说明现有实现也需要修正。

记录：

- `umo` 的实际格式；
- `rule_value` 的实际 JSON；
- 设置规则后首条消息是否使用人格。

## 4. Project 工作区（最关键）

### V4-1 创建测试项目

```bash
curl -sS -o /tmp/probe_project_create.json -w '%{http_code}\n' \
  -X POST "$API/chat/projects" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "title": "__bot_probe_project__",
    "emoji": "🧪",
    "description": "expert bot probe",
    "workspace_type": "project"
  }'
jq '.' /tmp/probe_project_create.json
```

记录 `project_id` 的字段名与位置；若同时返回 `workspace_path`，一并记录。

### V4-2 空工作区结构

```bash
PROJECT_ID="<上一步返回的 project_id>"
curl -sS -o /tmp/probe_ws_empty.json -w '%{http_code}\n' \
  "$API/chat/projects/$PROJECT_ID/workspace/files" -H "$AUTH"
jq '.' /tmp/probe_ws_empty.json
```

记录：根路径字段、文件数组字段名、是否分页、空目录是 200 + 空数组还是 404。

### V4-3 会话挂载并让 Agent 写文件

```bash
SID2=$(curl -sS "$API/chat/sessions/new?platform_id=webchat" -H "$AUTH" \
  | jq -r '.data.session_id')

curl -sS -o /tmp/probe_attach.json -w '%{http_code}\n' \
  -X POST "$API/chat/projects/$PROJECT_ID/sessions/$SID2" \
  -H "$AUTH" -H 'Content-Type: application/json' -d '{}'

curl -sS -N -X POST "$API/chat" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{
    \"message\": \"请使用文件工具在当前工作区创建 probe.txt，内容为 hello-from-probe。完成后告诉我文件路径。如果无法访问工作区，请只回复 WORKSPACE_UNAVAILABLE。\",
    \"username\": \"$ASTRBOT_USER\",
    \"session_id\": \"$SID2\",
    \"config_id\": \"<一个支持工具的 config_id>\",
    \"flags\": {\"enable_streaming\": true, \"enable_reasoning\": true}
  }" | tee /tmp/probe_ws_turn.sse
```

然后重新列目录：

```bash
curl -sS "$API/chat/projects/$PROJECT_ID/workspace/files" -H "$AUTH" | jq '.'
```

判定：

- 出现 `probe.txt`：项目工作区可用，且 Agent 能写入。
- 回复 `WORKSPACE_UNAVAILABLE`：工作区未生效，检查挂载顺序或功能开关。
- 工具调用报错：记录错误，判断是权限、工具未启用还是工作区路径问题。

### V4-4 读取与下载

```bash
curl -sS -o /tmp/probe_file.json -w '%{http_code}\n' \
  "$API/chat/projects/$PROJECT_ID/workspace/file?path=probe.txt" -H "$AUTH"
cat /tmp/probe_file.json

curl -sS -o /tmp/probe_file_download.bin -w '%{http_code}\n' \
  "$API/chat/projects/$PROJECT_ID/workspace/file/download?path=probe.txt" -H "$AUTH"
xxd -l 64 /tmp/probe_file_download.bin
```

记录：读取接口返回 JSON 还是纯文本；下载是否带正确的 Content-Type 和文件名。

### V4-5 工作区是项目级还是会话级

新建第二个会话，挂到同一个项目，问“列出工作区根目录的文件名”：

```bash
SID3=$(curl -sS "$API/chat/sessions/new?platform_id=webchat" -H "$AUTH" \
  | jq -r '.data.session_id')
curl -sS -X POST "$API/chat/projects/$PROJECT_ID/sessions/$SID3" \
  -H "$AUTH" -H 'Content-Type: application/json' -d '{}'
```

发送上面的“列出文件”消息，观察是否能看到 `probe.txt`。

- 能看到：工作区按项目共享，符合 Bot 空间设计。
- 看不到：工作区可能按会话隔离，需要改为“每个 Bot 一个固定会话”或调整产品定义。

再对比带与不带 `session_id` 的列表请求：

```bash
curl -sS "$API/chat/projects/$PROJECT_ID/workspace/files?session_id=$SID2" -H "$AUTH" | jq '.'
curl -sS "$API/chat/projects/$PROJECT_ID/workspace/files" -H "$AUTH" | jq '.'
```

记录两者差异。

### V4-6 标题重复与删除语义

用相同标题再创建一个项目，检查是否允许重复、返回的 ID 是否不同。

再创建 `__bot_probe_delete__`，让 Agent 写一个文件后删除项目：

```bash
curl -sS -o /dev/null -w 'delete=%{http_code}\n' \
  -X DELETE "$API/chat/projects/<DELETE_PROJECT_ID>" -H "$AUTH"
```

重新 GET 该项目与工作区，记录是 404 还是空目录；无法从 API 判断磁盘文件是否删除时，标注“需服务端确认”。

## 5. 模型绑定（约 10 分钟）

### V5-1 Config Profile 字段

```bash
curl -sS "$API/config-profiles" -H "$AUTH" | jq '.data.info_list[] | {id, name, config}'
```

记录真实 ID 字段名（可能是 `id`、`config_id` 或 `name`）。

### V5-2 带 config_id 发送

用 V4-3 的发送命令，把 `config_id` 换成真实值，并抓完整 SSE。检查每一帧：

- 是否出现 `provider`、`model`、`config_id`；
- 是否能证明实际使用了该配置。

仅靠模型自述不可靠；以 SSE 元数据或服务端日志为准。

### V5-3 无效 config_id

```bash
curl -sS -o /tmp/probe_bad_config.json -w '%{http_code}\n' \
  -X POST "$API/chat" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{
    \"message\": \"hi\",
    \"username\": \"$ASTRBOT_USER\",
    \"session_id\": \"$SID2\",
    \"config_id\": \"__bot_probe_invalid__\"
  }"
jq '.' /tmp/probe_bad_config.json
```

记录失败是 4xx 还是静默回退默认模型。

### V5-4 请求级 provider_id / model

先取 Provider：

```bash
curl -sS "$API/providers" -H "$AUTH" \
  | jq '.data.providers[] | {id, provider, model, provider_source_id}'
```

再用 `provider_id` + `model` 发送（字段名以官方规范为准；v1.0.0 可能不接受）：

```bash
curl -sS -o /tmp/probe_override.json -w '%{http_code}\n' \
  -X POST "$API/chat" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{
    \"message\": \"只回复 MODEL-OK\",
    \"username\": \"$ASTRBOT_USER\",
    \"session_id\": \"$SID2\",
    \"provider_id\": \"<provider>\",
    \"model\": \"<model>\"
  }"
```

判定：

- 200 且 SSE 显示目标模型：支持请求级覆盖，Bot 可不依赖 Config Profile。
- 422：v1.0.0 不支持额外字段，必须走 Config Profile。
- 200 但模型未变：字段被忽略，同样必须走 Config Profile。

## 6. 严格纯净模式（可选）

用同一人格、同一问题，分别在 `enable_default_system_prompt` 为 `true` / `false` 时发送一个需要工具调用的任务，比较：

- 是否仍能正确调用工具；
- 回答是否更聚焦；
- 是否出现系统提示缺失导致的格式退化。

结论用于决定“严格纯净模式”默认开还是关。若没有明显收益或工具退化，默认关闭。

## 7. 删除与改名后的会话行为

### V7-1 删除正在被会话使用的人格

1. 新建会话，绑定测试人格，发送一条消息。
2. 删除该人格。
3. 重新 GET 会话与发送一条新消息。

记录：会话是否仍可读、是否回退默认人格、发送是否报错、历史是否丢失。

### V7-2 删除包含会话的项目

1. 项目内已有会话。
2. 删除项目。
3. 检查会话是否仍在 `/chat/sessions` 中、能否继续发送。

记录：会话被删除、变成普通会话，还是报错。

## 8. 清理

按依赖顺序清理，先会话、再项目、再人格、最后文件夹：

```bash
# 批量删除会话
curl -sS -o /tmp/probe_batch_delete.json -w '%{http_code}\n' \
  -X POST "$API/chat/sessions/batch-delete" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{\"session_ids\":[\"$SID\",\"$SID2\",\"$SID3\"]}"

# 删除测试项目
curl -sS -o /dev/null -w 'project=%{http_code}\n' \
  -X DELETE "$API/chat/projects/$PROJECT_ID" -H "$AUTH"

# 删除测试人格（按实际存在的 ID）
curl -sS -o /dev/null -w 'persona=%{http_code}\n' \
  -X DELETE "$API/personas/__bot_probe_persona_renamed__" -H "$AUTH"

# 删除测试文件夹
curl -sS -o /dev/null -w 'folder=%{http_code}\n' \
  -X DELETE "$API/persona-folders/<FOLDER_ID>" -H "$AUTH"
```

最后重新拉取 Persona、Project、Session 列表，确认没有 `__bot_probe_` 残留。

## 9. 结果判定

| 验证结果 | v1 范围 |
| :--- | :--- |
| Persona 写接口可用 + 首条消息前可绑定 + 工作区按项目共享 | 按设计完整交付 |
| Persona 写接口可用 + 只能首条消息后绑定 | 保留 Bot 管理与工作区；首屏明确提示“首条回复可能使用默认人格” |
| Persona 写接口可用 + 工作区不可用 | 退回“会话分区 + 模型绑定”，工作区延后；不隐藏失败 |
| Persona 写接口不可用 | No-Go；提示升级 AstrBot，客户端只做只读展示 |
| 请求级 provider/model 不可用 | 模型绑定固定走 Config Profile |
| 改名会复制或破坏引用 | 名称只读，只提供“复制并改名” |
| 删除项目会删文件 | 默认保留项目；“彻底删除”增加强警告 |

## 10. 回填给开发的信息

最少回填以下内容，足以消除设计中的未知项：

1. `POST /personas`、`PUT`、`DELETE` 的状态码与错误体字段。
2. `GET /conversations/{id}?user_id=...` 的响应结构；是否包含 `persona_id`；首条消息前是否 404。
3. 首条回复是否包含 `PINEAPPLE-7391`；PATCH 是否带 `user_id` 后成功。
4. `workspace/files` 的完整响应样例；项目级还是会话级；`session_id` 参数的影响。
5. `project_id` 字段名；标题是否允许重复；删除项目后工作区是否 404。
6. `config-profiles` 的真实 ID 字段名；无效 `config_id` 的行为。
7. `provider_id` / `model` 是否被 v1.0.0 接受；SSE 中是否回显模型。
8. 人格改名是“重命名”“复制”还是“拒绝”。

## 11. 最小执行顺序

时间有限时，只做这四组，就足以决定架构：

1. V1-2：Persona 写接口是否存在。
2. V3-0 与 V3-1/V3-2：WebUI 标准路径 + 首条消息绑定。
3. V4-1 至 V4-4：项目创建、挂载、Agent 写文件、手机端读取。
4. V5-1/V5-2：Config Profile 的真实 ID 与发送方式。

其余项可在进入实现前补做。
