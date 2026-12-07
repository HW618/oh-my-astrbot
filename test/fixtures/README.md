# Fixtures

- `raw/`：本地抓包，可能包含消息正文、会话标题、账号与 URL，**永不提交**。
- `sanitized/`：脱敏后提交，供 CI 与本地测试回放。

## 命名约定

- 会话列表：`sessions_list.json`
- 会话详情：`session_detail.json`
- SSE 流：`chat_stream.sse`
- 登录：`auth_login.json`
- 配置：`config_profiles.json`、`personas.json`、`providers.json`
- 运维：`bots.json`、`mcp_servers.json`、`plugins.json`、`skills.json`、`im_bots.json`

## 脱敏要求

提交前必须移除：账号、密码、JWT、会话标题、消息正文、附件 URL、UMO、内部主机名。
保留：字段名、类型、分页包装、时间格式、错误结构。
