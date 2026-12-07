# v1.0 Phase A0: CI 与 Fixture 基础设施实现计划

> **状态（2026-12-07）**：已完成。CI、fixture 目录/加载器、会话与 SSE 回放已落地；后续 A1/A2 也已用真实脱敏样本替换合成样本，并新增 14 项真实接口契约测试。当前全量测试 65 项。
>
> 说明：本文件保留为当时的执行计划，部分合成样本与预期数量已被后续真实样本更新；以 [实现状态](../../IMPLEMENTATION_STATUS.md) 为准。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 建立可回归的真实响应 fixture 基础设施与 CI 门禁，为 v1.0 契约硬化提供地基。

**Architecture:** `test/fixtures/raw/` 存放本地抓包（永不提交），`test/fixtures/sanitized/` 存放脱敏后提交的样本；`test/support/fixture_loader.dart` 统一读取；新增 fixture replay 测试覆盖会话详情与 SSE；GitHub Actions 在 push/PR 运行 analyze 与 test。

**Tech Stack:** Flutter 3.50.1 / Dart 3.14、flutter_test、GitHub Actions。

---

### Task 1: CI 门禁

**Files:**
- Create: `.github/workflows/ci.yml`

- [x] **Step 1: 创建 workflow**

```yaml
name: CI

on:
  push:
    branches: [dev, main]
  pull_request:

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with:
          flutter-version: 3.50.1
          channel: stable
          cache: true
      - run: flutter pub get
      - run: flutter analyze
      - run: flutter test --reporter compact
```

- [x] **Step 2: 本地确认命令可复现**

Run: `export PATH="$HOME/flutter/bin:$PATH"; flutter analyze && flutter test --reporter compact`
Expected: `No issues found!` 且 `All tests passed!`

- [x] **Step 3: 提交**

```bash
git add .github/workflows/ci.yml
git commit -m "ci: run analyze and tests on push and pull requests"
```

---

### Task 2: Fixture 目录与规则

**Files:**
- Create: `test/fixtures/README.md`
- Create: `test/fixtures/raw/.gitignore`
- Create: `test/fixtures/sanitized/.gitkeep`

- [x] **Step 1: 写 README**

```markdown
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
```

- [x] **Step 2: 忽略 raw 内容**

`test/fixtures/raw/.gitignore`：

```gitignore
*
!.gitignore
```

- [x] **Step 3: 占位 sanitized 目录**

```bash
mkdir -p test/fixtures/sanitized
touch test/fixtures/sanitized/.gitkeep
```

- [x] **Step 4: 提交**

```bash
git add test/fixtures
git commit -m "test: add fixture directory layout and sanitization rules"
```

---

### Task 3: Fixture 加载器

**Files:**
- Create: `test/support/fixture_loader.dart`
- Create: `test/fixtures/sanitized/sessions_list.json`
- Create: `test/fixtures/fixture_loader_test.dart`

- [x] **Step 1: 写失败测试**

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/fixture_loader.dart';

void main() {
  test('loads a JSON fixture from the sanitized directory', () {
    final loader = FixtureLoader();
    final body = loader.readJson('sessions_list.json');

    expect(body, isA<Map<String, dynamic>>());
    expect((body as Map)['status'], 'ok');
  });

  test('throws a clear error when a fixture is missing', () {
    expect(
      () => FixtureLoader().readText('missing.json'),
      throwsA(isA<StateError>()),
    );
  });
}
```

- [x] **Step 2: 运行测试确认失败**

Run: `flutter test test/fixtures/fixture_loader_test.dart`
Expected: FAIL because `fixture_loader.dart` does not exist.

- [x] **Step 3: 写加载器与样本**

`test/support/fixture_loader.dart`：

```dart
import 'dart:convert';
import 'dart:io';

class FixtureLoader {
  FixtureLoader({String? root})
      : _root = Directory(root ?? 'test/fixtures/sanitized');

  final Directory _root;

  String readText(String name) {
    final file = File('${_root.path}/$name');
    if (!file.existsSync()) {
      throw StateError(
        'Missing fixture "${file.path}". '
        'Capture it into test/fixtures/raw/ and sanitize it before committing.',
      );
    }
    return file.readAsStringSync();
  }

  dynamic readJson(String name) => jsonDecode(readText(name));

  List<int> readBytes(String name) =>
      File('${_root.path}/$name').readAsBytesSync();
}
```

`test/fixtures/sanitized/sessions_list.json`：

```json
{
  "status": "ok",
  "data": {
    "sessions": [
      {
        "id": "session-fixture-1",
        "display_name": "Fixture session",
        "updated_at": "2026-01-01T10:00:00Z"
      }
    ]
  }
}
```

- [x] **Step 4: 运行测试确认通过**

Run: `flutter test test/fixtures/fixture_loader_test.dart`
Expected: PASS (2 tests).

- [x] **Step 5: 提交**

```bash
git add test/support/fixture_loader.dart test/fixtures/sanitized/sessions_list.json test/fixtures/fixture_loader_test.dart
git commit -m "test: add fixture loader"
```

---

### Task 4: 会话详情 fixture 回放

**Files:**
- Create: `test/fixtures/sanitized/session_detail.json`
- Create: `test/fixtures/session_fixture_test.dart`

- [x] **Step 1: 写样本**

```json
{
  "status": "ok",
  "data": {
    "session": {
      "id": "session-fixture-1",
      "display_name": "Fixture session",
      "created_at": "2026-01-01T09:30:00Z",
      "updated_at": "2026-01-01T10:00:00Z"
    },
    "messages": [
      {
        "id": "message-fixture-1",
        "role": "user",
        "content": [
          { "type": "plain", "text": "Hello fixture" }
        ],
        "created_at": "2026-01-01T09:31:00Z"
      },
      {
        "id": "message-fixture-2",
        "role": "assistant",
        "content": [
          { "type": "reasoning", "text": "Fixture reasoning" },
          { "type": "plain", "text": "Fixture answer" }
        ],
        "created_at": "2026-01-01T09:32:00Z"
      }
    ]
  }
}
```

- [x] **Step 2: 写回放测试**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';

import '../support/fixture_loader.dart';

void main() {
  test('replays a sanitized session detail fixture', () {
    final body = FixtureLoader().readJson('session_detail.json') as Map;
    final parsed = ChatHistoryParser.parseSession(
      Map<String, dynamic>.from(body),
      fallbackSessionId: 'fallback',
    );

    expect(parsed.session.id, 'session-fixture-1');
    expect(parsed.session.title, 'Fixture session');
    expect(parsed.messages, hasLength(2));
    expect(parsed.messages.first.text, 'Hello fixture');
    expect(parsed.messages.last.text, 'Fixture answer');
    expect(parsed.messages.last.reasoningText, 'Fixture reasoning');
    expect(parsed.messages.last.role, ChatRole.assistant);
  });
}
```

- [x] **Step 3: 运行测试**

Run: `flutter test test/fixtures/session_fixture_test.dart`
Expected: PASS.

- [x] **Step 4: 提交**

```bash
git add test/fixtures/sanitized/session_detail.json test/fixtures/session_fixture_test.dart
git commit -m "test: replay session detail fixture"
```

---

### Task 5: SSE fixture 回放

**Files:**
- Create: `test/fixtures/sanitized/chat_stream.sse`
- Create: `test/fixtures/sse_fixture_test.dart`

- [x] **Step 1: 写 SSE 样本**

```text
data: {"type":"plain","data":"Fixture ","streaming":true}

data: {"type":"reasoning","reasoning":"Fixture reasoning"}

data: {"type":"tool_call","tool_call":{"id":"call-1","name":"search","arguments":"{\"q\":\"fixture\"}"}}

data: {"type":"complete","data":"Fixture answer","message_id":"message-fixture-2","streaming":true}

data: {"type":"end","data":"","streaming":false}

```

- [x] **Step 2: 写回放测试**

```dart
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

import '../support/fixture_loader.dart';

void main() {
  test('replays a sanitized SSE fixture through the parser and mapper', () async {
    final bytes = Uint8List.fromList(
      FixtureLoader().readBytes('chat_stream.sse'),
    );
    final events = await SseParser.parse(Stream.value(bytes))
        .map(ChatStreamEventMapper.fromSse)
        .toList();

    expect(events, hasLength(5));
    expect(events[0].type, ChatStreamEventType.text);
    expect(events[0].text, 'Fixture ');
    expect(events[1].type, ChatStreamEventType.reasoning);
    expect(events[1].reasoning, 'Fixture reasoning');
    expect(events[2].type, ChatStreamEventType.toolCall);
    expect(events[2].toolCall?.name, 'search');
    expect(events[3].type, ChatStreamEventType.text);
    expect(events[3].text, 'Fixture answer');
    expect(events[3].isDelta, isFalse);
    expect(events[4].type, ChatStreamEventType.done);
  });
}
```

- [x] **Step 3: 运行测试**

Run: `flutter test test/fixtures/sse_fixture_test.dart`
Expected: PASS. 若失败，先检查 fixture 的空行与 JSON 转义。

- [x] **Step 4: 提交**

```bash
git add test/fixtures/sanitized/chat_stream.sse test/fixtures/sse_fixture_test.dart
git commit -m "test: replay SSE fixture"
```

---

### Task 6: 全量验证

- [x] **Step 1: 静态检查**

Run: `flutter analyze`
Expected: `No issues found!`

- [x] **Step 2: 全量测试**

Run: `flutter test --reporter compact`
Expected: `All tests passed!`；后续真实样本与契约测试使总数达到 65。

- [x] **Step 3: 确认工作区干净**

Run: `git status --short`
Expected: 无输出。

---

## 后续计划（本文件之外）

- **A1**：加入 `tool/capture_fixtures.dart`，对真实实例抓取 raw 样本，脱敏后替换 `sanitized/` 中的合成样本。
- **A2**：用真实样本逐个硬化 session、SSE、config、ops 解析器。
- **B/C/D/E**：各自单独出计划，按 spec 的顺序执行。
