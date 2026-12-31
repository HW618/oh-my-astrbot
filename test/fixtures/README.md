# Fixtures

- `raw/`：本地抓包，可能包含消息正文、会话标题、账号与 URL，**永不提交**。
- `sanitized/`：脱敏后提交，供 CI 与本地测试回放。

## 命名约定

- 会话：`sessions_list.json`、`session_detail.json`、`chat_session_new.json`
- 命令：`commands.json`
- SSE 流：`chat_stream.sse`（当前为合成样本，真实抓包待补）
- 登录：`auth_login.json`
- 配置：`config_profiles.json`、`personas.json`、`providers.json`
- v0.3.0 源码契约样本（无真实实例抓包）：`config_profile_schema.json`、`config_profile_detail.json`、`plugin_config.json`
- 运维：`bots.json`、`bots_stats.json`、`mcp_servers.json`、`plugins.json`、`skills.json`、`im_bots.json`

## 当前覆盖

`real_contract_test.dart` 回放以下真实脱敏样本：会话列表/详情、新建会话、命令、Config Profile、Persona、Provider、Bot、Bot 统计、MCP、Plugin、Skill、IM Bot。登录样本为 `auth_login.json`，认证逻辑由 `test/core/auth_service_test.dart` 覆盖。真实响应字段差异（如 `info_list`、`enable`、`active`、`activated`、`bot_ids`、`content.message`、`summary`）已由测试锁定。

## 脱敏要求

提交前必须移除：账号、密码、JWT、会话标题、消息正文、附件 URL、UMO、内部主机名。
保留：字段名、类型、分页包装、时间格式、错误结构。

## 抓取真实样本

```bash
ASTRBOT_BASE_URL=http://192.168.1.10:6185 \
ASTRBOT_USERNAME=admin \
ASTRBOT_PASSWORD=面板密码 \
ASTRBOT_SESSION_ID=一个已有会话ID \
dart run tool/capture_fixtures.dart
```

抓取 SSE 会向实例发送一条消息，需显式开启：

```bash
ASTRBOT_CAPTURE_CHAT=1 ASTRBOT_CAPTURE_MESSAGE="fixture capture ping" ...
```

自签名 HTTPS 加 `ASTRBOT_INSECURE=1`（仅抓包时使用）。输出写入 `raw/`，脱敏后再复制到 `sanitized/`。

## 脱敏

```bash
dart run tool/sanitize_fixtures.dart
```

该工具读取 `raw/`，把 ID、密钥、URL、正文等替换为 `<field>` / `<field>-N` 占位符，
写入 `sanitized/`，并保留字段名、类型、分页包装和时间格式。提交前请检查
`sanitized/` 的 diff，确认没有真实账号、主机名、JWT、会话标题或消息正文；
`raw/` 永远不要提交。
