# 人格管理 P0 实施计划

> **SUPERSEDED (2026-12-15).** Do not implement from this file. Use [2026-12-15-persona-management-plan.md](./2026-12-15-persona-management-plan.md) and [../specs/2026-12-15-persona-management-design.md](../specs/2026-12-15-persona-management-design.md). Kept for historical probe curl matrix and task detail.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在现有 Flutter 客户端中加入完整的人格管理闭环：列表/搜索、详情、创建、编辑、复制、删除、应用到当前会话，并在实例不支持写接口时降级为只读。

**Architecture:** 以 `AstrBotApiClient` 为唯一人格写入口，新增 `PersonaInfo` 的完整字段与 `PersonaFolder` 模型；用 `PersonaCache` 按实例缓存列表；用 Riverpod `PersonaController` 管理加载、写入、只读降级与错误态；新增 `lib/features/persona_manager/` 三个页面，通过 go_router 接入会话抽屉与对话配置弹窗。

**Tech Stack:** Flutter 3.50.1 / Dart 3.14、Riverpod、go_router、Dio、shared_preferences、Material 3（`material_ui`）。

## Global Constraints

- 只做 P0 人格管理，不做文件夹管理、专家 Bot 卡片、Chat Project、工作区。文件夹只作为只读分组/选择字段；`P1` 再补 CRUD。
- 不引入新依赖；沿用现有 `AppColors`、`AppTheme`、`shared/widgets/common.dart` 的视觉与交互模式。
- 所有服务端写操作必须经过现有 JWT 鉴权与 `_guard` 错误归一化；不得绕过 `AstrBotApiClient`。
- `persona_id` 就是服务端显示名；P0 创建后不可改名，改名走“复制并新建”。
- 服务端要求 `system_prompt` 非空；`begin_dialogs` 必须为偶数条（用户/助手成对）。
- 写接口不存在时（404/405）必须进入只读模式，禁用创建/编辑/删除/复制，并给出升级 AstrBot 的提示。
- 不提交任何凭据、JWT、真实提示词或真实人格名到 fixture；只使用脱敏样本。
- 未得到用户明确授权前不执行 `git commit`。
- 每个任务结束时至少运行该任务新增的测试；全部完成后运行 `flutter analyze` 与 `flutter test --reporter compact`。

## File Structure

| 文件 | 责任 |
| :--- | :--- |
| `lib/core/models/chat_models.dart` | 扩展现有 `PersonaInfo`，新增 `PersonaFolder`；新增 `toJson()` 供缓存使用 |
| `lib/core/network/api_client.dart` | 人格 CRUD、文件夹读取、能力探测、修复 `applyPersona` 的 `user_id` |
| `lib/core/storage/persona_cache.dart` | 按 `ServerProfile.id` 缓存人格列表与抓取时间 |
| `lib/core/storage/app_bootstrap.dart` | 初始化 `PersonaCache` |
| `lib/features/persona_manager/application/persona_controller.dart` | 列表加载、搜索、创建、编辑、复制、删除、应用到会话、只读降级；导出 `personaControllerProvider` |
| `lib/features/persona_manager/presentation/persona_list_screen.dart` | 人格列表、搜索、当前人格、空态/错误态/只读态 |
| `lib/features/persona_manager/presentation/persona_detail_screen.dart` | 提示词全文、预设对话、工具/技能、编辑/复制/删除/应用 |
| `lib/features/persona_manager/presentation/persona_editor_screen.dart` | 创建/编辑表单、校验、未保存拦截 |
| `lib/app/router.dart` | 新增 `/personas`、`/personas/detail`、`/personas/editor` |
| `lib/features/sessions/presentation/sessions_drawer.dart` | 抽屉入口“人格管理” |
| `lib/features/persona_model/presentation/chat_config_sheet.dart` | 人格区“管理”入口与返回刷新 |
| `lib/features/chat/application/chat_controller.dart` | 应用人格时传递会话并处理错误 |
| `test/core/persona_models_test.dart` | 模型解析与序列化 |
| `test/core/persona_api_test.dart` | API 路径、请求体、路由回退、`user_id` |
| `test/features/persona_controller_test.dart` | 加载、写入、复制、只读降级 |
| `test/features/persona_list_screen_test.dart` | 列表/空态/只读态/入口 |
| `test/features/persona_editor_test.dart` | 表单校验与未保存拦截 |
| `test/fixtures/sanitized/personas_detail.json` | 人格详情脱敏样本 |
| `test/fixtures/sanitized/persona_folders.json` | 文件夹脱敏样本 |
| `docs/API_MAPPING.md` | 人格写接口、字段约束、`user_id` |
| `docs/IMPLEMENTATION_STATUS.md` | 人格管理状态与测试数 |
| `docs/PRD.md` | FR-06 更新为完整人格管理 |

---

## Task 0: 真实实例能力验证（Go/No-Go）

**Files:**
- Read: `docs/superpowers/plans/2026-12-08-expert-bots-instance-verification.md`
- Create: `docs/superpowers/plans/2026-12-11-persona-api-probe-results.md`

**Interfaces:**
- Consumes: 用户提供的实例地址与管理员凭据（不得写入仓库）。
- Produces: 一份结果表，决定 Task 2 的路径回退与 Task 3 的只读默认值。

- [ ] **Step 1: 复用现有探针，只跑人格相关命令**

在真实实例上依次执行下面的命令。使用测试人格前缀 `__p0_probe_`，结束后清理。不要使用 `set -e`，每一步先记录状态码。

```bash
export ASTRBOT_BASE="http://<instance>"
export API="$ASTRBOT_BASE/api/v1"
read -s ASTRBOT_PASS
export ASTRBOT_USER="admin"

export TOKEN=$(curl -sS -X POST "$API/auth/login" \
  -H 'Content-Type: application/json' \
  -d "{\"username\":\"$ASTRBOT_USER\",\"password\":\"$ASTRBOT_PASS\"}" \
  | jq -r '.data.token')
export AUTH="Authorization: Bearer $TOKEN"

# 1. 列表
curl -sS -o /tmp/p0_personas.json -w 'list=%{http_code}\n' \
  "$API/personas" -H "$AUTH"
jq '.data | length' /tmp/p0_personas.json

# 2. 创建
curl -sS -o /tmp/p0_persona_create.json -w 'create=%{http_code}\n' \
  -X POST "$API/personas" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "persona_id": "__p0_probe_persona__",
    "system_prompt": "你是 P0 探针人格。只回复 PROBE-OK。",
    "begin_dialogs": ["你好", "PROBE-OK"]
  }'
jq '.' /tmp/p0_persona_create.json

# 3. 详情：先试 by-id，再试路径
curl -sS -o /tmp/p0_persona_byid.json -w 'byid=%{http_code}\n' \
  "$API/personas/by-id?persona_id=__p0_probe_persona__" -H "$AUTH"
curl -sS -o /tmp/p0_persona_path.json -w 'path=%{http_code}\n' \
  "$API/personas/__p0_probe_persona__" -H "$AUTH"

# 4. 更新
curl -sS -o /tmp/p0_persona_update.json -w 'update=%{http_code}\n' \
  -X PUT "$API/personas/__p0_probe_persona__" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{
    "persona_id": "__p0_probe_persona__",
    "system_prompt": "你是 P0 探针人格。只回复 PROBE-OK-v2。"
  }'

# 5. 文件夹
curl -sS -o /tmp/p0_folders.json -w 'folders=%{http_code}\n' \
  "$API/persona-folders" -H "$AUTH"

# 6. 首条消息前绑定人格（最关键）
SID=$(curl -sS "$API/chat/sessions/new?platform_id=webchat" -H "$AUTH" \
  | jq -r '.data.session_id')
curl -sS -o /tmp/p0_bind.json -w 'bind=%{http_code}\n' \
  -X PATCH "$API/conversations/$SID?user_id=$ASTRBOT_USER" \
  -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"persona_id":"__p0_probe_persona__"}'

# 7. 删除
curl -sS -o /dev/null -w 'delete_path=%{http_code}\n' \
  -X DELETE "$API/personas/__p0_probe_persona__" -H "$AUTH"
curl -sS -o /dev/null -w 'delete_byid=%{http_code}\n' \
  -X DELETE "$API/personas/by-id?persona_id=__p0_probe_persona__" -H "$AUTH"
```

- [ ] **Step 2: 记录结果并决定默认路径**

在新文件中填写下表。结论直接决定实现：

| 检查项 | 期望 | 实际 | 结论 |
| :--- | :--- | :--- | :--- |
| `GET /personas` | 200，`data[]` | | |
| `POST /personas` | 200/201 | | 写接口可用/不可用 |
| `GET /personas/by-id` | 200 或 404 | | 是否优先 by-id |
| `GET /personas/{id}` | 200 或 404 | | 是否回退路径 |
| `PUT /personas/{id}` | 200 | | 更新可用 |
| `DELETE /personas/{id}` | 200 | | 删除可用 |
| `GET /persona-folders` | 200 | | 文件夹可用 |
| `PATCH /conversations/{id}?user_id=` | 200 | | 首条消息前可绑定 |
| 首条回复是否包含 `PROBE-OK` | 是 | | 绑定是否生效 |

判定：
- `POST /personas` 返回 404/405：P0 进入只读模式，不实现写 UI；只保留列表/详情。
- `by-id` 404 但路径 200：Task 2 先试路径，再试 by-id。
- `by-id` 200：Task 2 先试 by-id，再试路径。
- `bind` 非 200：Task 7 必须显示“首条回复可能使用默认人格”并提供重试。

- [ ] **Step 3: 清理测试数据**

```bash
# 若上一步未删除成功，按实际存在的路径删除
curl -sS -o /dev/null -w 'cleanup=%{http_code}\n' \
  -X DELETE "$API/personas/__p0_probe_persona__" -H "$AUTH"
```

- [ ] **Step 4: 提交验证结果（不提交凭据）**

```bash
git add docs/superpowers/plans/2026-12-11-persona-api-probe-results.md
# 仅在用户授权后 commit
```

---

## Task 1: 扩展人格模型与缓存序列化

**Files:**
- Modify: `lib/core/models/chat_models.dart:846-883`
- Create: `test/core/persona_models_test.dart`
- Create: `test/fixtures/sanitized/personas_detail.json`
- Create: `test/fixtures/sanitized/persona_folders.json`

**Interfaces:**
- Consumes: `PersonaInfo` 现有字段 `id`、`name`、`description`、`emoji`。
- Produces: `PersonaInfo.systemPrompt`、`beginDialogs`、`tools`、`skills`、`customErrorMessage`、`folderId`、`sortOrder`、`createdAt`、`updatedAt`、`toJson()`；`PersonaFolder` 与 `PersonaFolder.fromJson()`。

- [ ] **Step 1: 写失败测试**

```dart
// test/core/persona_models_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';

void main() {
  test('parses full persona fields without truncating system prompt', () {
    final persona = PersonaInfo.fromJson({
      'persona_id': '代码评审专家',
      'system_prompt': '你是一名代码评审专家。' * 20,
      'begin_dialogs': ['把 diff 发我', '收到，我会按风险等级审查。'],
      'tools': ['file_read'],
      'skills': ['code_review'],
      'custom_error_message': '请稍后重试',
      'folder_id': 'folder-1',
      'sort_order': 2,
      'created_at': '2026-12-01T10:00:00',
      'updated_at': '2026-12-02T10:00:00',
    });

    expect(persona.id, '代码评审专家');
    expect(persona.name, '代码评审专家');
    expect(persona.systemPrompt, contains('代码评审专家'));
    expect(persona.systemPrompt!.length, greaterThan(80));
    expect(persona.beginDialogs, hasLength(2));
    expect(persona.tools, ['file_read']);
    expect(persona.skills, ['code_review']);
    expect(persona.customErrorMessage, '请稍后重试');
    expect(persona.folderId, 'folder-1');
    expect(persona.sortOrder, 2);
    expect(persona.createdAt, isNotNull);
  });

  test('round-trips persona through toJson', () {
    final persona = PersonaInfo.fromJson({
      'persona_id': '写作助手',
      'system_prompt': '你是写作助手。',
      'begin_dialogs': ['你好', '你好，我是写作助手。'],
    });

    final restored = PersonaInfo.fromJson(persona.toJson());

    expect(restored.id, persona.id);
    expect(restored.systemPrompt, persona.systemPrompt);
    expect(restored.beginDialogs, persona.beginDialogs);
  });

  test('parses persona folder', () {
    final folder = PersonaFolder.fromJson({
      'folder_id': 'folder-1',
      'name': '工作',
      'parent_id': null,
      'description': '工作类人格',
      'sort_order': 3,
      'created_at': '2026-12-01T10:00:00',
      'updated_at': '2026-12-02T10:00:00',
    });

    expect(folder.id, 'folder-1');
    expect(folder.name, '工作');
    expect(folder.parentId, isNull);
    expect(folder.sortOrder, 3);
  });
}
```

- [ ] **Step 2: 运行测试确认失败**

```bash
flutter test test/core/persona_models_test.dart
```

Expected: 编译失败，`PersonaInfo` 没有 `systemPrompt` / `toJson`，`PersonaFolder` 未定义。

- [ ] **Step 3: 扩展 `PersonaInfo` 并新增 `PersonaFolder`**

在 `lib/core/models/chat_models.dart` 的 `PersonaInfo` 中增加字段与解析逻辑。保留现有 `description` 的 80 字预览行为，新增完整 `systemPrompt`：

```dart
class PersonaInfo {
  const PersonaInfo({
    required this.id,
    required this.name,
    this.description,
    this.emoji,
    this.systemPrompt,
    this.beginDialogs = const [],
    this.tools,
    this.skills,
    this.customErrorMessage,
    this.folderId,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final String? emoji;
  final String? systemPrompt;
  final List<String> beginDialogs;
  final List<String>? tools;
  final List<String>? skills;
  final String? customErrorMessage;
  final String? folderId;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  static final RegExp _personaWhitespace = RegExp(r'\s+');

  String get promptPreview => (systemPrompt ?? description ?? '')
      .replaceAll(_personaWhitespace, ' ')
      .trim();

  factory PersonaInfo.fromJson(Map<String, dynamic> json) {
    final rawPrompt = json['system_prompt']?.toString();
    final description = (json['description'] ??
            json['desc'] ??
            rawPrompt)
        ?.toString()
        .replaceAll(_personaWhitespace, ' ')
        .trim();
    return PersonaInfo(
      id: (json['id'] ?? json['persona_id'] ?? json['name'] ?? '').toString(),
      name: (json['name'] ??
              json['persona_name'] ??
              json['persona_id'] ??
              '人格')
          .toString(),
      description: description == null || description.isEmpty
          ? null
          : (description.length > 80
              ? '${description.substring(0, 80)}…'
              : description),
      emoji: json['emoji']?.toString(),
      systemPrompt: rawPrompt,
      beginDialogs: _stringList(json['begin_dialogs']),
      tools: _nullableStringList(json['tools']),
      skills: _nullableStringList(json['skills']),
      customErrorMessage: json['custom_error_message']?.toString(),
      folderId: json['folder_id']?.toString(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
        'persona_id': id,
        'system_prompt': systemPrompt,
        'begin_dialogs': beginDialogs,
        if (tools != null) 'tools': tools,
        if (skills != null) 'skills': skills,
        if (customErrorMessage != null)
          'custom_error_message': customErrorMessage,
        if (folderId != null) 'folder_id': folderId,
        'sort_order': sortOrder,
        if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
        if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
      };

  static List<String> _stringList(dynamic value) {
    if (value is! List) {
      return const [];
    }
    return value.map((item) => item.toString()).toList();
  }

  static List<String>? _nullableStringList(dynamic value) {
    if (value is! List) {
      return null;
    }
    return value.map((item) => item.toString()).toList();
  }
}

class PersonaFolder {
  const PersonaFolder({
    required this.id,
    required this.name,
    this.parentId,
    this.description,
    this.sortOrder = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? parentId;
  final String? description;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory PersonaFolder.fromJson(Map<String, dynamic> json) {
    return PersonaFolder(
      id: (json['folder_id'] ?? json['id'] ?? '').toString(),
      name: (json['name'] ?? '未命名文件夹').toString(),
      parentId: json['parent_id']?.toString(),
      description: json['description']?.toString(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
    );
  }
}
```

- [ ] **Step 4: 新增脱敏 fixture**

`test/fixtures/sanitized/personas_detail.json`：

```json
{
  "status": "ok",
  "message": null,
  "data": {
    "persona_id": "<persona_id>-38",
    "system_prompt": "<system_prompt>",
    "begin_dialogs": ["<user_dialog>", "<assistant_dialog>"],
    "tools": ["<tool_name>"],
    "skills": ["<skill_name>"],
    "custom_error_message": null,
    "folder_id": null,
    "sort_order": 0,
    "created_at": "2026-10-30T07:44:25.159046",
    "updated_at": "2026-10-30T07:44:25.159071"
  }
}
```

`test/fixtures/sanitized/persona_folders.json`：

```json
{
  "status": "ok",
  "message": null,
  "data": [
    {
      "folder_id": "<folder_id>-1",
      "name": "<folder_name>",
      "parent_id": null,
      "description": null,
      "sort_order": 0,
      "created_at": "2026-10-30T07:44:25.159046",
      "updated_at": "2026-10-30T07:44:25.159071"
    }
  ]
}
```

- [ ] **Step 5: 运行测试确认通过**

```bash
flutter test test/core/persona_models_test.dart
```

Expected: `All tests passed!`

---

## Task 2: 人格 CRUD 与能力探测

**Files:**
- Modify: `lib/core/network/api_client.dart:594-695`
- Create: `test/core/persona_api_test.dart`

**Interfaces:**
- Consumes: `PersonaInfo`、`PersonaFolder`、现有 `_guard`、`_extractList`、`_extractMap`、`_asMap`。
- Produces:
  - `Future<PersonaInfo> fetchPersonaDetail(String personaId)`
  - `Future<PersonaInfo> createPersona({required String personaId, required String systemPrompt, List<String> beginDialogs = const [], String? folderId, List<String>? tools, List<String>? skills, String? customErrorMessage})`
  - `Future<void> updatePersona({required String personaId, required String systemPrompt, List<String> beginDialogs = const [], List<String>? tools, List<String>? skills, String? customErrorMessage})`
  - `Future<void> deletePersona(String personaId)`
  - `Future<List<PersonaFolder>> fetchPersonaFolders()`
  - `Future<bool> probePersonaWriteSupport()`
  - `applyPersona` 新增 `queryParameters: {'user_id': profile.username}`。

- [ ] **Step 1: 写失败测试**

```dart
// test/core/persona_api_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  const profile = ServerProfile(
    id: 'profile-persona',
    name: 'Persona',
    baseUrl: 'http://127.0.0.1:6185',
    username: 'admin',
  );

  AstrBotApiClient clientWith(_FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    return AstrBotApiClient(
      profile: profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
  }

  test('createPersona sends the server contract', () async {
    final adapter = _FakeAdapter(
      (_) async => _json(200, {
        'status': 'ok',
        'data': {
          'message': '人格创建成功',
          'persona': {
            'persona_id': '代码评审专家',
            'system_prompt': '你是代码评审专家。',
            'begin_dialogs': ['你好', '你好。'],
          },
        },
      }),
    );
    final client = clientWith(adapter);

    final persona = await client.createPersona(
      personaId: '代码评审专家',
      systemPrompt: '你是代码评审专家。',
      beginDialogs: const ['你好', '你好。'],
    );

    expect(persona.id, '代码评审专家');
    final request = adapter.requests.single;
    expect(request.method, 'POST');
    expect(request.path, '/personas');
    expect(request.data['persona_id'], '代码评审专家');
    expect(request.data['system_prompt'], '你是代码评审专家。');
    expect(request.data['begin_dialogs'], ['你好', '你好。']);
  });

  test('fetchPersonaDetail falls back to path route on 404', () async {
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/personas/by-id') {
        return _json(404, {'message': 'missing'});
      }
      return _json(200, {
        'status': 'ok',
        'data': {
          'persona_id': 'p1',
          'system_prompt': 'prompt',
        },
      });
    });
    final client = clientWith(adapter);

    final persona = await client.fetchPersonaDetail('p1');

    expect(persona.id, 'p1');
    expect(adapter.requests.map((request) => request.path), [
      '/personas/by-id',
      '/personas/p1',
    ]);
  });

  test('deletePersona falls back to path route on 404', () async {
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/personas/by-id') {
        return _json(404, {'message': 'missing'});
      }
      return _json(200, {'status': 'ok'});
    });
    final client = clientWith(adapter);

    await client.deletePersona('p1');

    expect(adapter.requests.last.path, '/personas/p1');
  });

  test('applyPersona includes user_id on the conversation patch', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);

    await client.applyPersona(personaId: 'p1', conversationId: 'c1');

    final request = adapter.requests.single;
    expect(request.method, 'PATCH');
    expect(request.path, '/conversations/c1');
    expect(request.queryParameters['user_id'], 'admin');
    expect(request.data, {'persona_id': 'p1'});
  });

  test('probePersonaWriteSupport returns false on 405', () async {
    final adapter =
        _FakeAdapter((_) async => _json(405, {'message': 'method not allowed'}));
    final client = clientWith(adapter);

    expect(await client.probePersonaWriteSupport(), isFalse);
  });

  test('rejects odd begin_dialogs before hitting the server', () async {
    final adapter = _FakeAdapter((_) async => _json(200, {'status': 'ok'}));
    final client = clientWith(adapter);

    await expectLater(
      client.createPersona(
        personaId: 'p1',
        systemPrompt: 'prompt',
        beginDialogs: const ['只有用户一条'],
      ),
      throwsA(isA<ApiException>()),
    );
    expect(adapter.requests, isEmpty);
  });
}
```

- [ ] **Step 2: 运行测试确认失败**

```bash
flutter test test/core/persona_api_test.dart
```

Expected: 编译失败，新方法不存在。

- [ ] **Step 3: 实现 API 方法**

在 `fetchPersonas()` 后新增：

```dart
Future<PersonaInfo> fetchPersonaDetail(String personaId) async {
  final candidates = <({String path, Map<String, dynamic>? query})>[
    (path: '/personas/by-id', query: {'persona_id': personaId}),
    (path: '/personas/${Uri.encodeComponent(personaId)}', query: null),
  ];
  Object? lastError;
  for (final candidate in candidates) {
    try {
      final response = await _guard(
        () => _dio.get<dynamic>(
          candidate.path,
          queryParameters: candidate.query,
        ),
      );
      final map = _extractMap(response.data);
      if (map == null) {
        throw ApiException(message: '人格详情响应格式不正确。');
      }
      final persona = PersonaInfo.fromJson(map);
      if (persona.id.isEmpty) {
        throw ApiException(message: '人格详情缺少 persona_id。');
      }
      return persona;
    } on ApiException catch (error) {
      lastError = error;
      if (error.isUnauthorized) {
        rethrow;
      }
      if (error.statusCode != 404 && error.statusCode != 405) {
        rethrow;
      }
    }
  }
  throw lastError is ApiException
      ? lastError
      : ApiException(message: '读取人格详情失败。');
}

Future<PersonaInfo> createPersona({
  required String personaId,
  required String systemPrompt,
  List<String> beginDialogs = const [],
  String? folderId,
  List<String>? tools,
  List<String>? skills,
  String? customErrorMessage,
}) async {
  _validatePersonaInput(
    personaId: personaId,
    systemPrompt: systemPrompt,
    beginDialogs: beginDialogs,
  );
  final response = await _guard(
    () => _dio.post<dynamic>(
      '/personas',
      data: {
        'persona_id': personaId.trim(),
        'system_prompt': systemPrompt.trim(),
        if (beginDialogs.isNotEmpty) 'begin_dialogs': beginDialogs,
        if (folderId != null && folderId.isNotEmpty) 'folder_id': folderId,
        if (tools != null) 'tools': tools,
        if (skills != null) 'skills': skills,
        if (customErrorMessage != null)
          'custom_error_message': customErrorMessage,
      },
    ),
  );
  final map = _extractMap(response.data) ?? const <String, dynamic>{};
  final raw = map['persona'];
  final personaMap = raw is Map ? _asMap(raw) : map;
  return PersonaInfo.fromJson(personaMap);
}

Future<void> updatePersona({
  required String personaId,
  required String systemPrompt,
  List<String> beginDialogs = const [],
  List<String>? tools,
  List<String>? skills,
  String? customErrorMessage,
}) async {
  _validatePersonaInput(
    personaId: personaId,
    systemPrompt: systemPrompt,
    beginDialogs: beginDialogs,
  );
  final data = <String, dynamic>{
    'persona_id': personaId,
    'system_prompt': systemPrompt.trim(),
    'begin_dialogs': beginDialogs,
    if (tools != null) 'tools': tools,
    if (skills != null) 'skills': skills,
    if (customErrorMessage != null)
      'custom_error_message': customErrorMessage,
  };
  final candidates = [
    () => _dio.put<dynamic>('/personas/by-id', data: data),
    () => _dio.put<dynamic>(
          '/personas/${Uri.encodeComponent(personaId)}',
          data: data,
        ),
  ];
  Object? lastError;
  for (final request in candidates) {
    try {
      await _guard(request);
      return;
    } on ApiException catch (error) {
      lastError = error;
      if (error.isUnauthorized) {
        rethrow;
      }
      if (error.statusCode != 404 && error.statusCode != 405) {
        rethrow;
      }
    }
  }
  throw lastError is ApiException
      ? lastError
      : ApiException(message: '更新人格失败。');
}

Future<void> deletePersona(String personaId) async {
  final candidates = [
    () => _dio.delete<dynamic>(
          '/personas/by-id',
          queryParameters: {'persona_id': personaId},
        ),
    () => _dio.delete<dynamic>(
          '/personas/${Uri.encodeComponent(personaId)}',
        ),
  ];
  Object? lastError;
  for (final request in candidates) {
    try {
      await _guard(request);
      return;
    } on ApiException catch (error) {
      lastError = error;
      if (error.isUnauthorized) {
        rethrow;
      }
      if (error.statusCode != 404 && error.statusCode != 405) {
        rethrow;
      }
    }
  }
  throw lastError is ApiException
      ? lastError
      : ApiException(message: '删除人格失败。');
}

Future<List<PersonaFolder>> fetchPersonaFolders() async {
  final response = await _guard(
    () => _dio.get<dynamic>('/persona-folders'),
  );
  final list = _extractList(response.data, const ['folders', 'items']);
  return [
    for (final item in list)
      if (item is Map) PersonaFolder.fromJson(_asMap(item)),
  ].where((folder) => folder.id.isNotEmpty).toList();
}

Future<bool> probePersonaWriteSupport() async {
  try {
    final response = await _dio.options<dynamic>('/personas');
    final allow = response.headers.value('allow')?.toLowerCase() ?? '';
    if (allow.isEmpty) {
      return true;
    }
    return allow.contains('post');
  } on DioException catch (error) {
    final status = error.response?.statusCode;
    if (status == 404 || status == 405) {
      return false;
    }
    return true;
  }
}

void _validatePersonaInput({
  required String personaId,
  required String systemPrompt,
  required List<String> beginDialogs,
}) {
  if (personaId.trim().isEmpty) {
    throw ApiException(message: '人格名称不能为空。');
  }
  if (personaId.contains('/')) {
    throw ApiException(message: '人格名称不能包含 /。');
  }
  if (systemPrompt.trim().isEmpty) {
    throw ApiException(message: '系统提示词不能为空。');
  }
  if (beginDialogs.length.isOdd) {
    throw ApiException(message: '预设对话必须成对填写，数量为偶数。');
  }
}
```

同时修改 `applyPersona()`：

```dart
await _guard(
  () => _dio.patch<dynamic>(
    '/conversations/$conversationId',
    queryParameters: {'user_id': profile.username},
    data: {'persona_id': personaId},
  ),
);
```

- [ ] **Step 4: 运行测试确认通过**

```bash
flutter test test/core/persona_api_test.dart
```

Expected: `All tests passed!`

---

## Task 3: 本地缓存与 PersonaController

**Files:**
- Create: `lib/core/storage/persona_cache.dart`
- Modify: `lib/core/storage/app_bootstrap.dart`
- Create: `lib/features/persona_manager/application/persona_controller.dart`
- Create: `test/features/persona_controller_test.dart`

**Interfaces:**
- Consumes: `PersonaCache`、`PersonaInfo`、`PersonaFolder`、`AstrBotApiClient`、`activeProfileProvider`、`apiClientProvider`。
- Produces:
  - `PersonaCache.load(String profileId)` / `save(...)` / `clear(...)`
  - `PersonaState`、`PersonaController`
  - `personaControllerProvider`

- [ ] **Step 1: 写缓存**

```dart
// lib/core/storage/persona_cache.dart
import 'dart:convert';

import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PersonaCacheEntry {
  const PersonaCacheEntry({required this.personas, required this.fetchedAt});

  final List<PersonaInfo> personas;
  final DateTime fetchedAt;
}

class PersonaCache {
  PersonaCache(this._preferences);

  final SharedPreferences _preferences;

  String _key(String profileId) => 'astrbot_personas_$profileId';

  PersonaCacheEntry? load(String profileId) {
    final raw = _preferences.getString(_key(profileId));
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final items = map['personas'];
      final fetchedAt = DateTime.tryParse(map['fetched_at']?.toString() ?? '');
      if (items is! List || fetchedAt == null) {
        return null;
      }
      return PersonaCacheEntry(
        personas: [
          for (final item in items)
            if (item is Map)
              PersonaInfo.fromJson(Map<String, dynamic>.from(item)),
        ],
        fetchedAt: fetchedAt,
      );
    } on Object {
      return null;
    }
  }

  Future<void> save(String profileId, List<PersonaInfo> personas) {
    return _preferences.setString(
      _key(profileId),
      jsonEncode({
        'fetched_at': DateTime.now().toIso8601String(),
        'personas': [for (final persona in personas) persona.toJson()],
      }),
    );
  }

  Future<void> clear(String profileId) =>
      _preferences.remove(_key(profileId));
}
```

在 `AppBootstrap` 中加入：

```dart
required this.personas,
final PersonaCache personas;
...
personas: PersonaCache(preferences: preferences),
```

- [ ] **Step 2: 写控制器**

```dart
// lib/features/persona_manager/application/persona_controller.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class PersonaState {
  const PersonaState({
    this.personas = const [],
    this.query = '',
    this.loading = false,
    this.refreshing = false,
    this.readOnly = false,
    this.busy = false,
    this.fromCache = false,
    this.error,
    this.loadedProfileId,
  });

  final List<PersonaInfo> personas;
  final String query;
  final bool loading;
  final bool refreshing;
  final bool readOnly;
  final bool busy;
  final bool fromCache;
  final String? error;
  final String? loadedProfileId;

  List<PersonaInfo> get filtered {
    final value = query.trim().toLowerCase();
    if (value.isEmpty) {
      return personas;
    }
    return personas.where((persona) {
      return persona.name.toLowerCase().contains(value) ||
          (persona.description ?? '').toLowerCase().contains(value) ||
          (persona.systemPrompt ?? '').toLowerCase().contains(value);
    }).toList();
  }

  PersonaState copyWith({
    List<PersonaInfo>? personas,
    String? query,
    bool? loading,
    bool? refreshing,
    bool? readOnly,
    bool? busy,
    bool? fromCache,
    String? error,
    bool clearError = false,
    String? loadedProfileId,
  }) {
    return PersonaState(
      personas: personas ?? this.personas,
      query: query ?? this.query,
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      readOnly: readOnly ?? this.readOnly,
      busy: busy ?? this.busy,
      fromCache: fromCache ?? this.fromCache,
      error: clearError ? null : (error ?? this.error),
      loadedProfileId: loadedProfileId ?? this.loadedProfileId,
    );
  }
}

class PersonaController extends StateNotifier<PersonaState> {
  PersonaController(this._ref) : super(const PersonaState());

  final Ref _ref;

  Future<void> load({bool force = false}) async {
    final profile = _ref.read(activeProfileProvider);
    if (profile == null) {
      state = state.copyWith(
        personas: const [],
        loading: false,
        error: '尚未配置可用的实例。',
        loadedProfileId: null,
      );
      return;
    }
    final cache = _ref.read(bootstrapProvider).personas;
    final cached = cache.load(profile.id);
    final profileChanged = state.loadedProfileId != profile.id;
    if (profileChanged) {
      state = state.copyWith(
        personas: cached?.personas ?? const [],
        query: '',
        loading: cached == null,
        refreshing: false,
        fromCache: cached != null,
        loadedProfileId: profile.id,
        clearError: true,
      );
    } else if (!force && state.personas.isEmpty && cached != null) {
      state = state.copyWith(
        personas: cached.personas,
        loading: false,
        fromCache: true,
      );
    } else {
      state = state.copyWith(
        loading: state.personas.isEmpty,
        refreshing: state.personas.isNotEmpty,
      );
    }

    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      state = state.copyWith(
        loading: false,
        refreshing: false,
        error: '尚未配置可用的实例。',
      );
      return;
    }

    try {
      final personas = await client.fetchPersonas();
      await cache.save(profile.id, personas);
      state = state.copyWith(
        personas: personas,
        loading: false,
        refreshing: false,
        fromCache: false,
        loadedProfileId: profile.id,
        clearError: true,
      );
    } on ApiException catch (error) {
      final fallback = cached;
      final useFallback = state.personas.isEmpty && fallback != null;
      state = state.copyWith(
        personas: useFallback ? fallback.personas : state.personas,
        loading: false,
        refreshing: false,
        fromCache: useFallback,
        error: error.message,
      );
    }
  }

  void setQuery(String value) {
    state = state.copyWith(query: value);
  }

  Future<bool> create({
    required String personaId,
    required String systemPrompt,
    required List<String> beginDialogs,
    String? folderId,
  }) async {
    return _write(() async {
      final client = await _client();
      await client.createPersona(
        personaId: personaId,
        systemPrompt: systemPrompt,
        beginDialogs: beginDialogs,
        folderId: folderId,
      );
      await load(force: true);
    });
  }

  Future<bool> update({
    required String personaId,
    required String systemPrompt,
    required List<String> beginDialogs,
  }) async {
    return _write(() async {
      final client = await _client();
      await client.updatePersona(
        personaId: personaId,
        systemPrompt: systemPrompt,
        beginDialogs: beginDialogs,
      );
      await load(force: true);
    });
  }

  Future<bool> delete(String personaId) async {
    return _write(() async {
      final client = await _client();
      await client.deletePersona(personaId);
      state = state.copyWith(
        personas: state.personas
            .where((persona) => persona.id != personaId)
            .toList(),
      );
      final profile = _ref.read(activeProfileProvider);
      if (profile != null) {
        await _ref
            .read(bootstrapProvider)
            .personas
            .save(profile.id, state.personas);
      }
    });
  }

  Future<String?> duplicate(PersonaInfo source) async {
    String? newId;
    final ok = await _write(() async {
      final client = await _client();
      final detail = await client.fetchPersonaDetail(source.id);
      newId = _uniqueCopyName(source.name, state.personas);
      await client.createPersona(
        personaId: newId!,
        systemPrompt: detail.systemPrompt ?? '',
        beginDialogs: detail.beginDialogs,
        folderId: detail.folderId,
      );
      await load(force: true);
    });
    return ok ? newId : null;
  }

  Future<String?> applyToCurrentChat(PersonaInfo persona) {
    final selection = _ref.read(chatControllerProvider).selection.copyWith(
          personaId: persona.id,
          personaName: persona.name,
        );
    return _ref
        .read(chatControllerProvider.notifier)
        .applySelection(selection);
  }

  Future<bool> _write(Future<void> Function() action) async {
    state = state.copyWith(busy: true, clearError: true);
    try {
      await action();
      state = state.copyWith(busy: false);
      return true;
    } on ApiException catch (error) {
      state = state.copyWith(
        busy: false,
        error: error.message,
        readOnly: error.statusCode == 404 ||
            error.statusCode == 405 ||
            error.statusCode == 403,
      );
      return false;
    }
  }

  Future<AstrBotApiClient> _client() async {
    final client = await _ref.read(apiClientProvider.future);
    if (client == null) {
      throw ApiException(message: '尚未配置可用的实例。');
    }
    return client;
  }

  String _uniqueCopyName(String base, List<PersonaInfo> existing) {
    final names = existing.map((persona) => persona.name).toSet();
    var candidate = '$base 副本';
    var index = 2;
    while (names.contains(candidate)) {
      candidate = '$base 副本 $index';
      index++;
    }
    return candidate;
  }
}

final personaControllerProvider =
    StateNotifierProvider<PersonaController, PersonaState>((ref) {
  return PersonaController(ref);
});
```

注意：`applyToCurrentChat` 依赖 `chatControllerProvider`，需在 `persona_controller.dart` 顶部导入 `chat_controller.dart`。如果循环依赖导致问题，改为在页面层调用 `ChatController.applySelection`，控制器只负责 CRUD。

- [ ] **Step 3: 写控制器测试**

```dart
// test/features/persona_controller_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'token';
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  test('loads personas and reports refresh failure without clearing list',
      () async {
    const profile = ServerProfile(
      id: 'profile-persona-controller',
      name: 'Persona',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': profile.id,
    });
    final bootstrap = await AppBootstrap.load();

    var fail = false;
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = _FakeAdapter((options) async {
      if (fail) {
        return _json(500, {'message': 'boom'});
      }
      return _json(200, {
        'status': 'ok',
        'data': [
          {
            'persona_id': 'p1',
            'system_prompt': 'prompt',
          }
        ],
      });
    });
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );

    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(personaControllerProvider.notifier);
    await controller.load();

    expect(container.read(personaControllerProvider).personas, hasLength(1));

    fail = true;
    await controller.load(force: true);

    expect(container.read(personaControllerProvider).fromCache, isFalse);
    expect(container.read(personaControllerProvider).error, isNotNull);
  });

  test('marks readOnly on 404 write response', () async {
    const profile = ServerProfile(
      id: 'profile-persona-readonly',
      name: 'Persona',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': profile.id,
    });
    final bootstrap = await AppBootstrap.load();

    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = _FakeAdapter((options) async {
      if (options.method == 'POST' && options.path == '/personas') {
        return _json(404, {'message': 'missing'});
      }
      return _json(200, {
        'status': 'ok',
        'data': [
          {
            'persona_id': 'p1',
            'system_prompt': 'prompt',
          }
        ],
      });
    });
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(personaControllerProvider.notifier);
    await controller.load();
    final ok = await controller.create(
      personaId: 'new-persona',
      systemPrompt: 'prompt',
      beginDialogs: const [],
    );

    expect(ok, isFalse);
    expect(container.read(personaControllerProvider).readOnly, isTrue);
    expect(container.read(personaControllerProvider).error, isNotNull);
  });
}
```

`marks readOnly` 的断言依赖 Task 2 的 `createPersona` 将 404 `ApiException` 归一化；`_write` 捕获后把 `readOnly` 设为 `true`。

- [ ] **Step 4: 运行测试确认通过**

```bash
flutter test test/features/persona_controller_test.dart
```

Expected: `All tests passed!`

---

## Task 4: 人格列表页、路由与抽屉入口

**Files:**
- Create: `lib/features/persona_manager/presentation/persona_list_screen.dart`
- Modify: `lib/app/router.dart`
- Modify: `lib/features/sessions/presentation/sessions_drawer.dart:468-500`
- Create: `test/features/persona_list_screen_test.dart`
- Modify: `test/features/sessions_drawer_menu_test.dart`

**Interfaces:**
- Consumes: `personaControllerProvider`、`PersonaInfo`、`AppColors`、`AppTheme`、`showAppSnack`。
- Produces: `/personas` 路由；抽屉“人格管理”入口；列表页点击进入 `/personas/detail?id=`。

- [ ] **Step 1: 写列表页**

```dart
// lib/features/persona_manager/presentation/persona_list_screen.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_controller.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class PersonaListScreen extends ConsumerStatefulWidget {
  const PersonaListScreen({super.key});

  @override
  ConsumerState<PersonaListScreen> createState() => _PersonaListScreenState();
}

class _PersonaListScreenState extends ConsumerState<PersonaListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(personaControllerProvider.notifier).load();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final state = ref.watch(personaControllerProvider);

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/chat'),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
        ),
        title: Column(
          children: [
            const Text('人格管理'),
            Text(
              '${state.personas.length} 个人格',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w400,
                color: colors.muted,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: state.refreshing
                ? null
                : () => ref.read(personaControllerProvider.notifier).load(force: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: state.readOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/personas/editor'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('新建人格'),
            ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: ref.read(personaControllerProvider.notifier).setQuery,
              decoration: InputDecoration(
                hintText: '搜索人格名称或提示词',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: state.query.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _searchController.clear();
                          ref.read(personaControllerProvider.notifier).setQuery('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 17),
                      ),
              ),
            ),
          ),
          if (state.readOnly)
            _Banner(
              text: '当前实例不支持人格写操作，仅可查看。请升级 AstrBot 后重试。',
              color: colors.warning,
              background: colors.warningSoft,
            ),
          if (state.error != null)
            _Banner(
              text: state.error!,
              color: colors.danger,
              background: colors.dangerSoft,
            ),
          Expanded(
            child: state.loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () => ref
                        .read(personaControllerProvider.notifier)
                        .load(force: true),
                    child: state.filtered.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 160),
                              Center(child: Text('还没有人格')),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                            itemCount: state.filtered.length,
                            itemBuilder: (context, index) {
                              final persona = state.filtered[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _PersonaCard(
                                  persona: persona,
                                  onTap: () => context.push(
                                    '/personas/detail?id=${Uri.encodeComponent(persona.id)}',
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PersonaCard extends StatelessWidget {
  const _PersonaCard({required this.persona, required this.onTap});

  final PersonaInfo persona;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.accentFaint,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: Text(
                    persona.name.isEmpty
                        ? '?'
                        : persona.name.substring(0, 1).toUpperCase(),
                    style: AppTheme.serif(size: 17, color: colors.accent),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      persona.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    if (persona.description != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        persona.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: colors.muted),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.subtle),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(text, style: TextStyle(fontSize: 11.3, color: color)),
    );
  }
}
```

> 注：`_PersonaCard` 的 `dynamic` 只是为了缩短示例；实现时改为 `PersonaInfo` 并导入 `chat_models.dart`。

- [ ] **Step 2: 加路由**

在 `lib/app/router.dart` 中新增：

```dart
GoRoute(
  path: '/personas',
  name: 'personas',
  builder: (context, state) => const PersonaListScreen(),
),
GoRoute(
  path: '/personas/detail',
  name: 'persona-detail',
  builder: (context, state) => PersonaDetailScreen(
    personaId: state.uri.queryParameters['id'] ?? '',
  ),
),
GoRoute(
  path: '/personas/editor',
  name: 'persona-editor',
  builder: (context, state) => PersonaEditorScreen(
    personaId: state.uri.queryParameters['id'],
  ),
),
```

并导入三个页面。

- [ ] **Step 3: 抽屉加入口**

在 `lib/features/sessions/presentation/sessions_drawer.dart` 的 `_FooterRow` 列表最上方加入：

```dart
_FooterRow(
  icon: Icons.psychology_alt_outlined,
  title: '人格管理',
  subtitle: '创建、编辑与切换人格',
  onTap: () {
    _close();
    context.push('/personas');
  },
),
```

- [ ] **Step 4: 更新抽屉测试**

在 `test/features/sessions_drawer_menu_test.dart` 增加 `/personas` stub 路由，并断言：

```dart
expect(find.text('人格管理'), findsOneWidget);
await tester.tap(find.text('人格管理'));
await tester.pumpAndSettle();
expect(find.text('personas-stub'), findsOneWidget);
```

- [ ] **Step 5: 写列表页测试**

```dart
// test/features/persona_list_screen_test.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_list_screen.dart';

class _FakePersonaController extends PersonaController {
  _FakePersonaController(Ref ref, PersonaState initial) : super(ref) {
    state = initial;
  }

  @override
  Future<void> load({bool force = false}) async {}
}

void main() {
  testWidgets('shows read-only banner and hides create action', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personaControllerProvider.overrideWith(
            (ref) => _FakePersonaController(
              ref,
              const PersonaState(readOnly: true, loading: false),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PersonaListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('不支持人格写操作'), findsOneWidget);
    expect(find.text('新建人格'), findsNothing);
  });
}
```

- [ ] **Step 6: 运行测试**

```bash
flutter test test/features/sessions_drawer_menu_test.dart
flutter test test/features/persona_list_screen_test.dart
```

Expected: `All tests passed!`

---

## Task 5: 人格详情页

**Files:**
- Create: `lib/features/persona_manager/presentation/persona_detail_screen.dart`
- Create: `test/features/persona_detail_screen_test.dart`

**Interfaces:**
- Consumes: `personaControllerProvider`、`PersonaInfo`、`AppColors`、`AppTheme`、`showAppSnack`、`ChatController`。
- Produces: 详情页 `/personas/detail?id=`；编辑/复制/删除/应用动作。

- [ ] **Step 1: 写详情页**

页面结构：

> 需要导入 `app/providers.dart`、`core/models/chat_models.dart`、`core/network/api_exception.dart`。

- `ConsumerStatefulWidget`，`personaId` 必填。
- `initState` 后从 `personaControllerProvider` 查找；找不到则调用 `client.fetchPersonaDetail` 并临时保存到本地 `_persona`。
- `Scaffold` + `AppBar`：标题“人格详情”，actions 编辑/更多。
- 主体：
  - 头部卡片：名称、`persona_id`、文件夹、更新时间。
  - “系统提示词”卡片：`SelectableText(persona.systemPrompt ?? '（空）', key: const ValueKey('persona-prompt'))`，默认最多 12 行，点击“展开全文/收起”。
  - “预设对话”卡片：按对展示 `用户` / `助手` 气泡；无内容显示“未设置”。
  - “工具 / 技能”卡片：只读 chips；`tools`/`skills` 为 null 显示“跟随全局”。
  - “自定义报错”卡片：有值才显示。
- 底部固定操作栏：
  - `FilledButton` “应用到当前会话”
  - `OutlinedButton` “编辑”
  - `TextButton` “复制”
  - `TextButton` “删除”（danger）
- 只读时禁用编辑/复制/删除，只保留“应用到当前会话”。

详情页加载逻辑：

```dart
PersonaInfo? _persona;
bool _loading = false;
String? _error;

@override
void initState() {
  super.initState();
  final state = ref.read(personaControllerProvider);
  for (final persona in state.personas) {
    if (persona.id == widget.personaId) {
      _persona = persona;
      break;
    }
  }
  if (_persona == null) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }
}

Future<void> _load() async {
  setState(() => _loading = true);
  final client = await ref.read(apiClientProvider.future);
  if (client == null) {
    if (mounted) {
      setState(() {
        _loading = false;
        _error = '尚未配置可用的实例。';
      });
    }
    return;
  }
  try {
    final persona = await client.fetchPersonaDetail(widget.personaId);
    if (!mounted) return;
    setState(() {
      _persona = persona;
      _loading = false;
      _error = null;
    });
  } on ApiException catch (error) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error.message;
    });
  }
}
```

删除确认：

```dart
final confirmed = await showDialog<bool>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: const Text('删除人格？'),
    content: Text(
      '删除后，使用该人格的会话会回退到默认人格。此操作不可撤销。',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext, false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(dialogContext, true),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.of(context).danger,
        ),
        child: const Text('删除'),
      ),
    ],
  ),
);
```

- 应用：
```dart
final error = await ref
    .read(personaControllerProvider.notifier)
    .applyToCurrentChat(persona);
if (!mounted) return;
if (error == null) {
  showAppSnack(context, '已应用到当前会话');
  context.go('/chat');
} else {
  showAppSnack(context, error);
}
```

- [ ] **Step 2: 写详情页测试**

```dart
// test/features/persona_detail_screen_test.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_detail_screen.dart';

class _FakePersonaController extends PersonaController {
  _FakePersonaController(Ref ref, PersonaState initial) : super(ref) {
    state = initial;
  }

  @override
  Future<void> load({bool force = false}) async {}
}

void main() {
  testWidgets('renders system prompt and hides edit in read-only mode',
      (tester) async {
    final persona = PersonaInfo.fromJson({
      'persona_id': '代码评审专家',
      'system_prompt': '你是代码评审专家。',
      'begin_dialogs': ['你好', '你好。'],
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          personaControllerProvider.overrideWith(
            (ref) => _FakePersonaController(
              ref,
              PersonaState(
                personas: [persona],
                readOnly: true,
                loading: false,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PersonaDetailScreen(personaId: '代码评审专家'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('persona-prompt')), findsOneWidget);
    expect(find.text('编辑'), findsNothing);
    expect(find.text('应用到当前会话'), findsOneWidget);
  });
}
```

- [ ] **Step 3: 运行测试**

```bash
flutter test test/features/persona_detail_screen_test.dart
```

Expected: `All tests passed!`

---

## Task 6: 创建 / 编辑表单

**Files:**
- Create: `lib/features/persona_manager/presentation/persona_editor_screen.dart`
- Create: `test/features/persona_editor_test.dart`

**Interfaces:**
- Consumes: `personaControllerProvider`、`PersonaInfo`、`PersonaFolder`、`AppColors`、`AppTheme`、`showAppSnack`。
- Produces: `/personas/editor` 与 `/personas/editor?id=`；创建/编辑表单。

- [ ] **Step 1: 写表单**

关键实现：

```dart
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class PersonaEditorScreen extends ConsumerStatefulWidget {
  const PersonaEditorScreen({super.key, this.personaId});

  final String? personaId;

  bool get isEditing => personaId != null && personaId!.isNotEmpty;

  @override
  ConsumerState<PersonaEditorScreen> createState() =>
      _PersonaEditorScreenState();
}

class _PersonaEditorScreenState extends ConsumerState<PersonaEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _promptController = TextEditingController();
  final List<(TextEditingController, TextEditingController)> _dialogs = [];
  String? _folderId;
  bool _loading = false;
  bool _saving = false;
  bool _dirty = false;
  List<PersonaFolder> _folders = const [];

  bool get _readOnly => ref.read(personaControllerProvider).readOnly;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final client = await ref.read(apiClientProvider.future);
    if (client == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          showAppSnack(context, '尚未配置可用的实例。');
        });
      }
      return;
    }
    try {
      if (widget.isEditing) {
        final persona = await client.fetchPersonaDetail(widget.personaId!);
        _idController.text = persona.id;
        _promptController.text = persona.systemPrompt ?? '';
        _folderId = persona.folderId;
        for (var index = 0;
            index + 1 < persona.beginDialogs.length;
            index += 2) {
          _addDialogPair(
            user: persona.beginDialogs[index],
            reply: persona.beginDialogs[index + 1],
          );
        }
      }
      List<PersonaFolder> folders = const [];
      try {
        folders = await client.fetchPersonaFolders();
      } on ApiException {
        // 文件夹是 P0 的可选字段；实例没有该接口时不影响创建/编辑。
        folders = const [];
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _folders = folders;
        _loading = false;
        _dirty = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _loading = false);
      showAppSnack(context, error.message);
    }
  }

  void _addDialogPair({String user = '', String reply = ''}) {
    setState(() {
      _dialogs.add((
        TextEditingController(text: user),
        TextEditingController(text: reply),
      ));
      _dirty = true;
    });
  }

  void _removeDialogPair(int index) {
    setState(() {
      final pair = _dialogs.removeAt(index);
      pair.$1.dispose();
      pair.$2.dispose();
      _dirty = true;
    });
  }
```

表单字段：

```dart
Form(
  key: _formKey,
  onChanged: () {
    if (!_dirty) setState(() => _dirty = true);
  },
  child: ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
    children: [
      TextFormField(
        controller: _idController,
        enabled: !widget.isEditing && !_readOnly,
        decoration: const InputDecoration(
          labelText: '人格名称 / persona_id',
          helperText: '创建后不可修改；改名请使用“复制并新建”',
        ),
        validator: (value) {
          final text = value?.trim() ?? '';
          if (text.isEmpty) return '人格名称不能为空';
          if (text.contains('/')) return '人格名称不能包含 /';
          if (text.length > 64) return '人格名称不要超过 64 个字符';
          return null;
        },
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _promptController,
        enabled: !_readOnly,
        minLines: 8,
        maxLines: null,
        decoration: const InputDecoration(
          labelText: '系统提示词',
          alignLabelWithHint: true,
          hintText: '描述这个专家是谁、擅长什么、如何工作、输出格式是什么。',
        ),
        validator: (value) {
          if ((value ?? '').trim().isEmpty) return '系统提示词不能为空';
          return null;
        },
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          const Expanded(child: Text('预设对话')),
          TextButton.icon(
            onPressed: _addDialogPair,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('添加一对'),
          ),
        ],
      ),
      for (var index = 0; index < _dialogs.length; index++)
        _DialogPairEditor(
          index: index,
          user: _dialogs[index].$1,
          assistant: _dialogs[index].$2,
          onRemove: () => _removeDialogPair(index),
        ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String?>(
        value: _folderId,
        decoration: const InputDecoration(labelText: '文件夹（可选）'),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('未分组'),
          ),
          for (final folder in _folders)
            DropdownMenuItem<String?>(
              value: folder.id,
              child: Text(folder.name),
            ),
        ],
        onChanged: (value) => setState(() => _folderId = value),
      ),
    ],
  ),
)
```

预设对话对编辑器：

```dart
class _DialogPairEditor extends StatelessWidget {
  const _DialogPairEditor({
    required this.index,
    required this.user,
    required this.assistant,
    required this.onRemove,
  });

  final int index;
  final TextEditingController user;
  final TextEditingController assistant;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '第 ${index + 1} 对',
                  style: TextStyle(fontSize: 11, color: colors.muted),
                ),
              ),
              IconButton(
                onPressed: onRemove,
                icon: Icon(Icons.delete_outline_rounded, size: 18),
                color: colors.danger,
                tooltip: '删除这一对',
              ),
            ],
          ),
          TextFormField(
            controller: user,
            decoration: const InputDecoration(labelText: '用户'),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return '请填写用户消息';
              return null;
            },
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: assistant,
            decoration: const InputDecoration(labelText: '助手'),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return '请填写助手回复';
              return null;
            },
          ),
        ],
      ),
    );
  }
}
```

保存逻辑：

```dart
Future<void> _save() async {
  if (!_formKey.currentState!.validate()) return;
  setState(() => _saving = true);
  final beginDialogs = <String>[
    for (final pair in _dialogs) ...[
      pair.$1.text.trim(),
      pair.$2.text.trim(),
    ],
  ];
  final controller = ref.read(personaControllerProvider.notifier);
  final ok = widget.isEditing
      ? await controller.update(
          personaId: widget.personaId!,
          systemPrompt: _promptController.text,
          beginDialogs: beginDialogs,
        )
      : await controller.create(
          personaId: _idController.text,
          systemPrompt: _promptController.text,
          beginDialogs: beginDialogs,
          folderId: _folderId,
        );
  if (!mounted) return;
  setState(() => _saving = false);
  if (!ok) {
    final error = ref.read(personaControllerProvider).error;
    showAppSnack(context, error ?? '保存失败');
    return;
  }
  _dirty = false;
  showAppSnack(context, widget.isEditing ? '人格已更新' : '人格已创建');
  context.pop();
}
```

底部保存栏（放在 `Scaffold.bottomNavigationBar` 或 `Column` 底部）：

```dart
if (!_readOnly)
  SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.isEditing ? '保存修改' : '创建人格'),
        ),
      ),
    ),
  ),
```

> 测试里点击的文案要与按钮一致：如果按钮是“保存修改/创建人格”，`persona_editor_test.dart` 应点击 `find.text('创建人格')`。为简化测试，也可以把按钮文案统一为“保存”。

未保存拦截：

```dart
PopScope(
  canPop: !_dirty,
  onPopInvokedWithResult: (didPop, result) async {
    if (didPop) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('放弃修改？'),
        content: const Text('当前修改尚未保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      Navigator.pop(context);
    }
  },
  child: Scaffold(...),
)
```

- [ ] **Step 2: 写表单测试**

```dart
// test/features/persona_editor_test.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_editor_screen.dart';

class _FakePersonaController extends PersonaController {
  _FakePersonaController(Ref ref) : super(ref);

  @override
  Future<void> load({bool force = false}) async {}
}

void main() {
  testWidgets('requires persona name and system prompt', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => null),
          personaControllerProvider.overrideWith(
            (ref) => _FakePersonaController(ref),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PersonaEditorScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('创建人格'));
    await tester.pumpAndSettle();

    expect(find.text('人格名称不能为空'), findsOneWidget);
    expect(find.text('系统提示词不能为空'), findsOneWidget);
  });
}
```

- [ ] **Step 3: 运行测试**

```bash
flutter test test/features/persona_editor_test.dart
```

Expected: `All tests passed!`

---

## Task 7: 接入对话配置与会话应用

**Files:**
- Modify: `lib/features/persona_model/presentation/chat_config_sheet.dart:409-447`
- Modify: `lib/features/chat/application/chat_controller.dart:1740-1768`
- Modify: `lib/features/persona_manager/application/persona_controller.dart`
- Modify: `test/features/chat_regenerate_test.dart` or add `test/features/persona_apply_test.dart`

**Interfaces:**
- Consumes: `ChatController.applySelection`、`PersonaController.applyToCurrentChat`。
- Produces: 对话配置弹窗的“管理”入口；当前会话应用人格；`user_id` 修复。

- [ ] **Step 1: 对话配置弹窗加“管理”**

在 `SectionLabel(label: '人格', trailing: ...)` 的 `trailing` 中改为一行：

```dart
trailing: Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Text(
      'PERSONA',
      style: AppTheme.mono(
        size: 9,
        letterSpacing: 0.8,
        color: colors.accent,
      ),
    ),
    const SizedBox(width: 8),
    TextButton(
      onPressed: () async {
        await context.push('/personas');
        if (mounted) {
          await _load();
        }
      },
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      child: const Text('管理'),
    ),
  ],
),
```

并在 `chat_config_sheet.dart` 顶部补充 `import 'package:go_router/go_router.dart';`。这里不关闭 BottomSheet：人格管理页压在弹窗上方，返回后直接刷新人格 chip，避免用户重新打开配置弹窗。

- [ ] **Step 2: 应用人格时处理空会话**

`ChatController.applySelection` 保持现有行为，但把返回值改为 `Future<String?>`：成功返回 `null`，失败返回可直接展示的错误文案。这样 `PersonaController.applyToCurrentChat` 不需要再去猜 `ChatState.error` 里是不是本次操作的错误。

```dart
Future<String?> applySelection(ChatSelection selection) async {
  state = state.copyWith(selection: selection, clearError: true);
  final currentProfile = profile;
  if (currentProfile == null) {
    return '尚未配置可用的实例。';
  }
  await _ref.read(profilesControllerProvider.notifier).updateProfile(
        currentProfile.copyWith(
          configId: selection.configId,
          configName: selection.configName,
          displayModel: selection.modelName,
        ),
      );

  if (selection.personaId == null) {
    return null;
  }
  final client = await _client();
  if (client == null) {
    return '尚未配置可用的实例。';
  }
  try {
    await client.applyPersona(
      personaId: selection.personaId!,
      conversationId: state.conversationId ?? state.session?.id,
    );
    return null;
  } on ApiException catch (error) {
    if (error.message.contains('尚未建立')) {
      state = state.copyWith(
        error: '人格已选中；发送第一条消息后会应用到当前会话。',
      );
      return null;
    }
    state = state.copyWith(error: '人格已选中，但应用失败：${error.message}');
    return error.message;
  }
}
```

对应的 `PersonaController.applyToCurrentChat`：

```dart
Future<String?> applyToCurrentChat(PersonaInfo persona) {
  final selection = _ref.read(chatControllerProvider).selection.copyWith(
        personaId: persona.id,
        personaName: persona.name,
      );
  return _ref
      .read(chatControllerProvider.notifier)
      .applySelection(selection);
}
```

> P0 不处理“取消人格”的服务端清除：`selection.personaId == null` 时只清除本地选择，服务端会话人格保持到下一次覆盖或新建会话。彻底清除需要 P1 验证 `persona_id: null` 的 PATCH 行为，避免在 P0 发出未经验证的写请求。

- [ ] **Step 3: 增加应用测试**

```dart
// test/features/persona_apply_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'token';
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

void main() {
  test('applies persona to the current session with user_id', () async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' &&
          options.path == '/chat/sessions/s1') {
        return _json(200, {
          'status': 'ok',
          'data': {
            'session': {
              'session_id': 's1',
              'display_name': '对话',
              'created_at': '2026-12-09T09:00:00+00:00',
              'updated_at': '2026-12-09T09:03:00+00:00',
            },
            'history': <Map<String, dynamic>>[],
            'is_running': false,
          },
        });
      }
      if (options.method == 'PATCH' &&
          options.path == '/conversations/s1') {
        return _json(200, {'status': 'ok'});
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: _profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    await controller.openSession(
      ChatSession(id: 's1', title: '对话', updatedAt: DateTime(2026, 12, 9)),
    );

    final error = await controller.applySelection(
      const ChatSelection(personaId: 'p1', personaName: '代码评审专家'),
    );

    expect(error, isNull);
    final patch = adapter.requests.firstWhere(
      (request) =>
          request.method == 'PATCH' &&
          request.path == '/conversations/s1',
    );
    expect(patch.queryParameters['user_id'], 'admin');
    expect(patch.data, {'persona_id': 'p1'});
  });

  test('keeps persona selected when no conversation exists yet', () async {
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = _FakeAdapter(
      (_) async => _json(200, {'status': 'ok', 'data': []}),
    );
    final client = AstrBotApiClient(
      profile: _profile,
      tokenProvider: _TokenProvider(),
      dio: dio,
    );
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final error = await container.read(chatControllerProvider.notifier)
        .applySelection(
      const ChatSelection(personaId: 'p1', personaName: '代码评审专家'),
    );

    expect(error, isNull);
    expect(
      container.read(chatControllerProvider).selection.personaId,
      'p1',
    );
  });
}
```

- [ ] **Step 4: 运行测试**

```bash
flutter test test/features/persona_apply_test.dart
flutter test test/core/persona_api_test.dart
```

Expected: `All tests passed!`

---

## Task 8: 文档同步与全量验证

**Files:**
- Modify: `docs/API_MAPPING.md:23`、`docs/API_MAPPING.md:127-137`
- Modify: `docs/IMPLEMENTATION_STATUS.md:80-95`、`docs/IMPLEMENTATION_STATUS.md:100-120`
- Modify: `docs/PRD.md:146-153`

**Interfaces:**
- Consumes: Task 0 的实测结果、Task 1-7 的实现。
- Produces: 与代码一致的人格管理文档。

- [ ] **Step 1: 更新 API 映射**

在 `docs/API_MAPPING.md` 的 2.4 节补充：

| 能力 | 方法与路径 | Scope | 约束 |
| :--- | :--- | :--- | :--- |
| 人格列表 | `GET /api/v1/personas` | `persona` | `data[]`；字段 `persona_id` / `system_prompt` / `begin_dialogs` / `tools` / `skills` / `folder_id` / `sort_order` |
| 人格详情 | `GET /api/v1/personas/by-id?persona_id=` 或 `GET /api/v1/personas/{id}` | `persona` | 优先 by-id，404 回退路径 |
| 创建人格 | `POST /api/v1/personas` | `persona` | `persona_id`、`system_prompt` 必填；`begin_dialogs` 必须偶数条 |
| 更新人格 | `PUT /api/v1/personas/{id}` | `persona` | 不支持改 `persona_id`；改名走复制 |
| 删除人格 | `DELETE /api/v1/personas/by-id?persona_id=` 或 `DELETE /api/v1/personas/{id}` | `persona` | 会话回退默认人格 |
| 文件夹 | `GET /api/v1/persona-folders` | `persona` | P0 只读；P1 再做 CRUD |
| 绑定会话 | `PATCH /api/v1/conversations/{id}?user_id={username}` | `data` | 现有 `applyPersona` 已补 `user_id` |

- [ ] **Step 2: 更新实现状态**

把 `docs/IMPLEMENTATION_STATUS.md` 的 `Persona 切换` 一行改为 `Persona 管理`，状态 ✅，说明“列表/搜索/详情/创建/编辑/复制/删除/应用到会话；写接口缺失时只读降级”，代码位置 `lib/features/persona_manager/`。

- [ ] **Step 3: 更新 PRD**

在 `docs/PRD.md` 的 FR-06 中把“Persona 切换”扩展为“Persona 管理”，补充：
- 人格列表与搜索；
- 创建/编辑/复制/删除；
- `persona_id` 不可改名；
- 删除后会话回退默认人格；
- 只读降级。

- [ ] **Step 4: 格式化并全量验证**

```bash
dart format lib/core/models/chat_models.dart \
  lib/core/network/api_client.dart \
  lib/core/storage/persona_cache.dart \
  lib/core/storage/app_bootstrap.dart \
  lib/app/router.dart \
  lib/features/persona_manager \
  lib/features/persona_model/presentation/chat_config_sheet.dart \
  lib/features/chat/application/chat_controller.dart \
  lib/features/sessions/presentation/sessions_drawer.dart \
  test/core/persona_models_test.dart \
  test/core/persona_api_test.dart \
  test/features/persona_controller_test.dart \
  test/features/persona_list_screen_test.dart \
  test/features/persona_detail_screen_test.dart \
  test/features/persona_editor_test.dart
flutter analyze
flutter test --reporter compact
```

Expected:
- `dart format` 无输出（或仅格式化改动）。
- `flutter analyze`：`No issues found!`
- `flutter test`：`All tests passed!`

- [ ] **Step 5: 提交（仅在用户授权后）**

```bash
git status --short
git add <touched files>
git commit -m "feat(persona): add persona management"
```

---

## Risks / Open Questions

| 风险 | 影响 | 应对 |
| :--- | :--- | :--- |
| 实例 v1.0.0 缺少 `POST/PUT/DELETE /personas` | 只能只读 | Task 0 先验证；404/405 进入只读模式并提示升级 |
| `/personas/by-id` 与 `/personas/{id}` 路由差异 | 详情/更新/删除 404 | Task 2 统一做候选路径回退；Task 0 决定优先顺序 |
| 首条消息前无法绑定人格 | 首条回复不是所选人格 | Task 0 验证；Task 7 返回提示“发送第一条消息后应用” |
| `persona_id` 命名限制未知 | 创建失败 | 客户端校验非空、不含 `/`、≤64 字符；错误就地展示服务端消息 |
| `begin_dialogs` 必须偶数条 | 创建/更新 422 | 表单按用户/助手成对编辑；API 层再校验一次 |
| `persona-folders` 接口缺失 | 编辑页无法加载文件夹 | 编辑页 best-effort 读取，失败时按“未分组”处理 |
| WebUI 修改后本地缓存过期 | 列表短暂显示旧数据 | 每次进入列表/详情都刷新；缓存只用于弱网首屏 |
| 多实例切换后状态串台 | 显示上一实例的人格 | `PersonaState.loadedProfileId` 检测实例变化并重置 |
| 取消人格不清除服务端绑定 | UI 与后续消息可能不一致 | P0 只清除本地选择；P1 验证 `persona_id: null` 后再实现 |

---

## Self-Review

**1. Spec coverage**
- 列表/搜索：Task 4。
- 详情：Task 5。
- 创建/编辑/复制/删除：Task 2、Task 3、Task 6。
- 应用到会话：Task 7。
- 只读降级：Task 2、Task 3、Task 4。
- `user_id` 修复：Task 2、Task 7。
- 文档同步：Task 8。

**2. Placeholder scan**
- 计划中的 `persona_apply_test.dart`、`persona_controller_test.dart` 的只读分支、`persona_editor_test.dart` 均已给出完整构造与断言，没有留空测试。
- `_DialogPairEditor` 已在 Task 6 给出完整实现。
- 所有 `TODO`/`TBD` 均已移除。

**3. Type consistency**
- `PersonaInfo` 字段在 Task 1 定义，Task 2、3、4、5、6 使用一致。
- `PersonaFolder` 在 Task 1 定义，Task 3、6 使用一致。
- `PersonaController` 方法名在 Task 3 定义，Task 5、6 使用一致：`load`、`setQuery`、`create`、`update`、`delete`、`duplicate`、`applyToCurrentChat`。
- `applyPersona` 的 `user_id` 在 Task 2 与 Task 7 保持一致。
