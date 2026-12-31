import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/core/storage/pending_run_store.dart';
import 'package:oh_my_astrbot/features/chat/data/queued_prompt_store.dart';
import 'package:oh_my_astrbot/core/storage/profile_repository.dart';
import 'package:oh_my_astrbot/core/storage/secure_storage.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/chat/application/command_catalog.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/features/persona_model/application/model_catalog.dart';
import 'package:oh_my_astrbot/shared/utils/formatters.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingCredentialStore implements CredentialStore {
  final Map<String, String> _passwords = {'p1': 'secret'};
  final Map<String, String> _tokens = {'p1': 'jwt-token'};
  final Map<String, DateTime> _expiries = {
    'p1': DateTime.utc(2030, 1, 1),
  };

  int passwordReads = 0;
  int tokenReads = 0;
  int expiryReads = 0;

  @override
  Future<void> deleteCredentials(String profileId) async {
    _passwords.remove(profileId);
    _tokens.remove(profileId);
    _expiries.remove(profileId);
  }

  @override
  Future<void> deletePassword(String profileId) async {
    _passwords.remove(profileId);
  }

  @override
  Future<void> deleteSession(String profileId) async {
    _tokens.remove(profileId);
    _expiries.remove(profileId);
  }

  @override
  Future<String?> readPassword(String profileId) async {
    passwordReads++;
    return _passwords[profileId];
  }

  @override
  Future<String?> readToken(String profileId) async {
    tokenReads++;
    return _tokens[profileId];
  }

  @override
  Future<DateTime?> readTokenExpiry(String profileId) async {
    expiryReads++;
    return _expiries[profileId];
  }

  @override
  Future<void> savePassword(String profileId, String password) async {
    _passwords[profileId] = password;
  }

  @override
  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) async {
    _tokens[profileId] = token;
    _expiries[profileId] = expiresAt;
  }
}

class _FakeTokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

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

ResponseBody _sse(Stream<List<int>> bytes) => ResponseBody(
      bytes.map(Uint8List.fromList),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );

void main() {
  test('AppTheme caches light and dark ThemeData instances', () {
    expect(identical(AppTheme.light, AppTheme.light), isTrue);
    expect(identical(AppTheme.dark, AppTheme.dark), isTrue);
  });

  test('formatClock matches DateFormat HH:mm across hours', () {
    final samples = [
      DateTime(2026, 12, 9, 0, 0),
      DateTime(2026, 12, 9, 5, 9),
      DateTime(2026, 12, 9, 12, 30),
      DateTime(2026, 12, 9, 23, 59),
    ];
    final expectedFormat = DateFormat('HH:mm');
    for (final sample in samples) {
      expect(formatClock(sample), expectedFormat.format(sample.toLocal()));
    }
  });

  test('ChatMessage caches derived collections and artifacts', () {
    final message = ChatMessage(
      id: 'm1',
      role: ChatRole.assistant,
      parts: [
        const TextPart('Hello\n```html\n<p>hi</p>\n```\n'),
        const ToolCallPart(ToolCallInfo(id: 't1', name: 'search')),
      ],
      createdAt: DateTime(2026, 12, 9),
    );

    expect(identical(message.artifacts, message.artifacts), isTrue);
    expect(identical(message.toolParts, message.toolParts), isTrue);
    expect(identical(message.imageParts, message.imageParts), isTrue);
    expect(message.artifacts.single.language, 'html');
  });

  test('splitMarkdownBlocks preserves fenced code blocks and lists', () {
    final codeFence = '```dart\n${List.filled(60, 'print("line");\n\n').join()}```';
    final doc = [
      'A' * 500,
      'B' * 500,
      codeFence,
      '- item 1\n\n- item 2',
      'Final paragraph.',
    ].join('\n\n');

    final chunks = splitMarkdownBlocks(doc, targetChunkSize: 600);
    expect(chunks.length, greaterThan(1));
    // Every fenced code block remains balanced inside its chunk.
    for (final chunk in chunks) {
      final fenceCount = RegExp('```').allMatches(chunk).length;
      expect(fenceCount.isEven, isTrue);
    }
    expect(chunks.join('\n\n'), contains('Final paragraph.'));
  });

  test('splitMarkdownBlocks keeps reference-link documents intact', () {
    final doc = '${'Paragraph text.\n\n' * 80}[ref]: https://example.com';
    expect(splitMarkdownBlocks(doc), hasLength(1));
  });

  test('ProfileRepository caches credentials in memory', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingCredentialStore();
    final repo = ProfileRepository(preferences: prefs, secureStorage: store);

    for (var i = 0; i < 50; i++) {
      expect(await repo.readPassword('p1'), 'secret');
      expect(await repo.readToken('p1'), 'jwt-token');
      expect(await repo.readTokenExpiry('p1'), DateTime.utc(2030, 1, 1));
    }

    expect(store.passwordReads, 1);
    expect(store.tokenReads, 1);
    expect(store.expiryReads, 1);

    await repo.savePassword('p1', 'updated');
    expect(await repo.readPassword('p1'), 'updated');
    expect(store.passwordReads, 1);
  });

  test('apiClientProvider stays stable when profile metadata changes',
      () async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = _CountingCredentialStore();
    final bootstrap = AppBootstrap(
      preferences: prefs,
      profiles: ProfileRepository(preferences: prefs, secureStorage: store),
      settings: SettingsRepository(preferences: prefs),
      drafts: DraftRepository(preferences: prefs),
      sessionCache: SessionCache(preferences: prefs),
      pendingRuns: PendingRunStore(preferences: prefs),
      queuedPrompts: QueuedPromptStore(preferences: prefs),
    );
    final container = ProviderContainer(
      overrides: [bootstrapProvider.overrideWithValue(bootstrap)],
    );
    addTearDown(container.dispose);

    final client1 = await container.read(apiClientProvider.future);
    expect(client1, isNotNull);

    await container.read(profilesControllerProvider.notifier).markConnected(
          profile,
          configId: 'cfg-1',
          configName: 'Default',
          displayModel: 'claude-4',
        );

    final client2 = await container.read(apiClientProvider.future);
    expect(identical(client1, client2), isTrue);
  });

  test('ChatController batches rapid SSE deltas while preserving exact text',
      () async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();

    const chunkCount = 400;
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/new') {
        return _json(200, {
          'status': 'ok',
          'data': {'session_id': 's1'},
        });
      }
      if (options.method == 'POST' && options.path == '/chat') {
        final stream = Stream<List<int>>.fromIterable([
          for (var i = 0; i < chunkCount; i++)
            utf8.encode('data: {"type":"plain","data":"t$i "}\n\n'),
          utf8.encode('data: [DONE]\n\n'),
        ]);
        return _sse(stream);
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });

    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );

    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    var notifications = 0;
    container.listen(chatControllerProvider, (_, __) => notifications++);

    await container.read(chatControllerProvider.notifier).send('hello');

    final state = container.read(chatControllerProvider);
    final expected = List.generate(chunkCount, (i) => 't$i ').join();
    expect(state.messages.last.text, expected);
    expect(state.sending, isFalse);
    // 400 rapid deltas must be heavily coalesced instead of 400+ UI rebuilds.
    expect(notifications, lessThan(40));
  });

  test('commandCatalogProvider loads commands and skills concurrently',
      () async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({});
    final commandsStarted = Completer<void>();
    final skillsStarted = Completer<void>();
    final releaseBoth = Completer<void>();

    final adapter = _FakeAdapter((options) async {
      if (options.path == '/commands') {
        commandsStarted.complete();
        await releaseBoth.future;
        return _json(200, {
          'data': {
            'items': [
              {'effective_command': 'help', 'enabled': true},
            ],
          },
        });
      }
      if (options.path == '/skills') {
        skillsStarted.complete();
        await releaseBoth.future;
        return _json(200, {
          'data': {
            'items': [
              {'name': 'web_search', 'enabled': true},
            ],
          },
        });
      }
      throw StateError('unexpected ${options.path}');
    });

    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );

    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWith((ref) async => client)],
    );
    addTearDown(container.dispose);

    final catalogFuture = container.read(commandCatalogProvider.future);
    // Both requests must be in flight before either completes.
    await Future.wait([commandsStarted.future, skillsStarted.future]);
    releaseBoth.complete();

    final catalog = await catalogFuture;
    expect(catalog.commands.single.name, 'help');
    expect(catalog.skills.single.name, 'web_search');
  });

  testWidgets('MessageListView memoizes unchanged message rows during updates',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    final oldMessage = ChatMessage(
      id: 'm1',
      role: ChatRole.assistant,
      parts: [const TextPart('历史消息一')],
      createdAt: DateTime(2026, 12, 9, 10, 0),
    );
    final streamingV1 = ChatMessage(
      id: 'm2',
      role: ChatRole.assistant,
      parts: [const TextPart('流式第一段')],
      createdAt: DateTime(2026, 12, 9, 10, 1),
      streaming: true,
    );
    final streamingV2 = streamingV1.withText('流式第一段 + 第二段');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [oldMessage, streamingV1],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
          ),
        ),
      ),
    );

    final oldMessageFinder = find.byWidgetPredicate(
      (widget) => widget is MessageView && widget.message.id == 'm1',
    );
    final oldElementBefore = tester.element(oldMessageFinder);
    final oldWidgetBefore = oldElementBefore.widget;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [oldMessage, streamingV2],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
          ),
        ),
      ),
    );

    final oldElementAfter = tester.element(oldMessageFinder);
    expect(identical(oldElementAfter.widget, oldWidgetBefore), isTrue);
    expect(find.text('流式第一段 + 第二段'), findsOneWidget);
  });

  test('ChatConfigCatalogCache.bind defers disk hydration until first read',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(prefs);
    addTearDown(ChatConfigCatalogCache.debugReset);

    final now = DateTime.now().toIso8601String();
    final initialPayload = jsonEncode({
      'p1': {
        'fetchedAt': now,
        'snapshot': {
          'configs': const [],
          'models': [
            {'id': 'm-old', 'name': 'Old Model'},
          ],
        },
      },
    });
    final updatedPayload = jsonEncode({
      'p1': {
        'fetchedAt': now,
        'snapshot': {
          'configs': const [],
          'models': [
            {'id': 'm-new', 'name': 'New Model'},
          ],
        },
      },
    });

    await prefs.setString('chat_config_catalog_v1', initialPayload);
    ChatConfigCatalogCache.debugClearMemory();
    ChatConfigCatalogCache.bind(prefs);
    // If bind hydrated eagerly, overwriting prefs now would not be observed.
    await prefs.setString('chat_config_catalog_v1', updatedPayload);

    final models = ChatConfigCatalogCache.readModels('p1');
    expect(models?.single.id, 'm-new');
  });

  test('ProfileRepository.warmCredentials loads in parallel and deduplicates',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _ParallelCountingCredentialStore();
    final repo = ProfileRepository(preferences: prefs, secureStorage: store);

    final warmFuture = repo.warmCredentials('p1');
    final extraPasswordRead = repo.readPassword('p1');
    // All three slots must start before any of them completes.
    await Future.wait([
      store.passwordStarted.future,
      store.tokenStarted.future,
      store.expiryStarted.future,
    ]);
    store.release.complete();
    await warmFuture;

    expect(await extraPasswordRead, 'secret');
    expect(await repo.readToken('p1'), 'jwt-token');
    expect(await repo.readTokenExpiry('p1'), DateTime.utc(2030, 1, 1));
    expect(store.passwordReads, 1);
    expect(store.tokenReads, 1);
    expect(store.expiryReads, 1);
  });

  test('ArtifactDocument.extractFromMarkdown linear scanner matches fence rules',
      () {
    const markdown = '''
Intro text.

```dart
final ignored = true;
```

```HTML\r
<div>hello</div>\r
```

```svg
<svg></svg>
```

```mermaid
   
```

```htm
<p>ok</p>
```

```MERMAID
graph TD; A-->B;
```
''';
    final artifacts = ArtifactDocument.extractFromMarkdown(
      markdown,
      messageId: 'm42',
    );
    expect(artifacts.map((a) => a.language), ['html', 'svg', 'htm', 'mermaid']);
    expect(artifacts.map((a) => a.id), ['m42-0', 'm42-1', 'm42-2', 'm42-3']);
    expect(artifacts[0].code, '<div>hello</div>');
    expect(artifacts[0].title, 'HTML 预览');
    expect(artifacts[2].title, 'HTML 预览 3');
    expect(artifacts[3].code, 'graph TD; A-->B;');
  });

  test('splitMarkdownBlocksIncremental matches full split and reuses prefix',
      () {
    final buffer = StringBuffer();
    MarkdownBlockSplit? incremental;
    for (var i = 0; i < 20; i++) {
      buffer.writeln('## Heading $i');
      buffer.writeln();
      buffer.writeln(
        'Paragraph $i contains enough words to cross the chunk threshold '
        'comfortably and verify identical splitting behavior across updates.',
      );
      buffer.writeln();
      if (i % 3 == 0) {
        buffer.writeln('```dart');
        buffer.writeln('final x = $i;');
        buffer.writeln('```');
        buffer.writeln();
      }
      final current = buffer.toString();
      final full = splitMarkdownBlocks(current, targetChunkSize: 360);
      final prev = incremental;
      incremental = splitMarkdownBlocksIncremental(
        current,
        previous: prev,
        targetChunkSize: 360,
      );
      expect(incremental.chunks, full);
      if (prev != null &&
          prev.prefixChunks.isNotEmpty &&
          incremental.prefixChunks.length == prev.prefixChunks.length) {
        expect(identical(incremental.prefixChunks, prev.prefixChunks), isTrue);
      }
    }
  });

  testWidgets('MessageListView virtualizes long streaming assistant messages',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    String buildLong(int sections) {
      final buffer = StringBuffer();
      for (var i = 0; i < sections; i++) {
        buffer.writeln('## Section $i');
        buffer.writeln();
        buffer.writeln(
          'Paragraph $i has enough content to exceed the virtual chunk size '
          'and produce multiple markdown chunks during streaming playback.',
        );
        buffer.writeln();
      }
      return buffer.toString();
    }

    final base = ChatMessage(
      id: 'long-1',
      role: ChatRole.assistant,
      parts: [TextPart('${buildLong(18)}\n```html\n<p>card</p>\n```\n')],
      createdAt: DateTime(2026, 12, 9, 10, 0),
      streaming: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [base],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
          ),
        ),
      ),
    );
    expect(find.byType(MarkdownChunkView), findsWidgets);
    expect(find.textContaining('HTML 预览'), findsOneWidget);

    final updated = base.withText('${base.text}Extra tail chunk.');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageListView(
            messages: [updated],
            scrollController: controller,
            activityDisplay: ActivityDisplay.autoCollapse,
          ),
        ),
      ),
    );
    expect(find.textContaining('Extra tail chunk.'), findsOneWidget);
  });

  test('AstrBotApiClient.probePersonaWriteSupport caches confirmed and retries null',
      () async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    var calls = 0;
    final adapter = _FakeAdapter((options) async {
      calls++;
      if (calls <= 2) {
        // First probe: OpenAPI missing paths + OPTIONS inconclusive -> null.
        if (options.path == '/openapi.json') {
          return _json(500, {});
        }
        return _json(500, {});
      }
      return _json(200, {
        'paths': {
          '/api/v1/personas': {'get': {}, 'post': {}},
          '/api/v1/personas/by-id': {'put': {}, 'delete': {}},
        },
      });
    });

    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
      dio: dio,
    );

    expect(await client.probePersonaWriteSupport(), isNull);
    final callsAfterNull = calls;
    expect(await client.probePersonaWriteSupport(), isTrue);
    expect(calls, greaterThan(callsAfterNull));
    final callsAfterTrue = calls;
    expect(await client.probePersonaWriteSupport(), isTrue);
    expect(calls, callsAfterTrue);
  });

  test('ArtifactDocument.extractFromMarkdown keeps parity across stray fences',
      () {
    const markdown = '''
Use ` ``` ` to start a code block.

```
plain bare fence
```

````html
<div>four-tick</div>
````

```svg
<svg><circle/></svg>
```
''';
    final artifacts = ArtifactDocument.extractFromMarkdown(
      markdown,
      messageId: 'm-parity',
    );
    expect(artifacts.map((a) => a.language), ['html', 'svg']);
    expect(artifacts[0].code, '<div>four-tick</div>');
    expect(artifacts[1].code, '<svg><circle/></svg>');
  });

  test('ChatConfigCatalogCache.invalidate before hydration preserves other profiles',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ChatConfigCatalogCache.debugReset();
    ChatConfigCatalogCache.bind(prefs);
    addTearDown(ChatConfigCatalogCache.debugReset);

    final now = DateTime.now().toIso8601String();
    await prefs.setString(
      'chat_config_catalog_v1',
      jsonEncode({
        'p1': {
          'fetchedAt': now,
          'snapshot': {
            'configs': const [],
            'models': [
              {'id': 'm1', 'name': 'Model 1'},
            ],
          },
        },
        'p2': {
          'fetchedAt': now,
          'snapshot': {
            'configs': const [],
            'models': [
              {'id': 'm2', 'name': 'Model 2'},
            ],
          },
        },
      }),
    );

    ChatConfigCatalogCache.debugClearMemory();
    ChatConfigCatalogCache.bind(prefs);
    ChatConfigCatalogCache.invalidate('p1');
    await ChatConfigCatalogCache.debugFlush();

    expect(ChatConfigCatalogCache.readModels('p1'), isNull);
    expect(ChatConfigCatalogCache.readModels('p2')?.single.id, 'm2');
  });

  test('splitMarkdownBlocksIncremental recomputes when targetChunkSize changes',
      () {
    final doc = List.generate(
      12,
      (i) => '## Section $i\n\n${'word ' * 60}',
    ).join('\n\n');
    final initial = splitMarkdownBlocksWithOffset(doc, targetChunkSize: 360);
    final resized = splitMarkdownBlocksIncremental(
      doc,
      previous: initial,
      targetChunkSize: 900,
    );
    expect(resized.targetChunkSize, 900);
    expect(resized.chunks, splitMarkdownBlocks(doc, targetChunkSize: 900));
  });

  testWidgets(
      'ChatActivityGroup preserves manual toggle across chunk virtualization',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final createdAt = DateTime(2026, 12, 9, 10, 0);

    ChatMessage makeMessage(String text) => ChatMessage(
          id: 'act-msg',
          role: ChatRole.assistant,
          parts: [
            const ReasoningPart(text: '思考内容细节'),
            TextPart(text),
          ],
          createdAt: createdAt,
          streaming: true,
        );

    Widget buildTree(ChatMessage msg) => MaterialApp(
          home: Scaffold(
            body: MessageListView(
              messages: [msg],
              scrollController: controller,
              activityDisplay: ActivityDisplay.autoCollapse,
            ),
          ),
        );

    // Start short (single-chunk MessageView), collapse the expanded activity.
    await tester.pumpWidget(buildTree(makeMessage('short reply')));
    expect(find.text('思考内容细节'), findsOneWidget);
    await tester.tap(find.text('思考中…'));
    await tester.pump();
    expect(find.text('思考内容细节'), findsNothing);

    // Grow across 360 chars so MessageListView switches to virtualized rows.
    final longText = List.generate(
      6,
      (i) => '## Part $i\n\n${'content ' * 20}',
    ).join('\n\n');
    await tester.pumpWidget(buildTree(makeMessage(longText)));
    await tester.pump();
    expect(find.byType(MarkdownChunkView), findsWidgets);

    // Scroll up repeatedly as lazy chunks above are measured and update maxScrollExtent.
    for (var i = 0; i < 5; i++) {
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pump();
    }
    expect(find.text('思考中…'), findsOneWidget);
    expect(find.text('思考内容细节'), findsNothing);
  });

  test(
      'ChatController.openSession skips cache for target pending run and evicts empty history',
      () async {
    const profile = ServerProfile(
      id: 'p1',
      name: 'Home',
      baseUrl: 'http://127.0.0.1:6185',
      username: 'admin',
    );
    SharedPreferences.setMockInitialValues({
      'astrbot_profiles_v1': jsonEncode([profile.toJson()]),
      'astrbot_active_profile_v1': 'p1',
    });
    final bootstrap = await AppBootstrap.load();
    final sessionBGate = Completer<ResponseBody>();
    var sessionAReturnEmpty = false;

    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path == '/chat/sessions/sA') {
        if (sessionAReturnEmpty) {
          return _json(200, {
            'session': {'id': 'sA', 'title': 'A'},
            'messages': const [],
          });
        }
        return _json(200, {
          'session': {'id': 'sA', 'title': 'A'},
          'messages': [
            {
              'id': 'a1',
              'role': 'user',
              'content': 'hello A',
              'created_at': '2026-12-09T10:00:00Z',
            },
            {
              'id': 'a2',
              'role': 'assistant',
              'content': 'reply A',
              'created_at': '2026-12-09T10:00:01Z',
            },
          ],
        });
      }
      if (options.method == 'GET' && options.path == '/chat/sessions/sB') {
        return sessionBGate.future;
      }
      throw StateError('unexpected ${options.method} ${options.path}');
    });

    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:6185/api/v1'));
    dio.httpClientAdapter = adapter;
    final client = AstrBotApiClient(
      profile: profile,
      tokenProvider: _FakeTokenProvider(),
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
    final sessionA = ChatSession(
      id: 'sA',
      title: 'A',
      updatedAt: DateTime(2026, 12, 9),
    );
    final sessionB = ChatSession(
      id: 'sB',
      title: 'B',
      updatedAt: DateTime(2026, 12, 9),
    );

    // Warm cache for both sA and sB.
    await controller.openSession(sessionA);
    sessionBGate.complete(
      _json(200, {
        'session': {'id': 'sB', 'title': 'B'},
        'messages': [
          {
            'id': 'b1',
            'role': 'user',
            'content': 'cached B',
            'created_at': '2026-12-09T10:01:00Z',
          },
          {
            'id': 'b2',
            'role': 'assistant',
            'content': 'cached reply B',
            'created_at': '2026-12-09T10:01:01Z',
          },
        ],
      }),
    );
    await controller.openSession(sessionB);

    // Switch back to sA (no pending run on sA), record pending run on sB.
    await controller.openSession(sessionA);
    await bootstrap.pendingRuns.write(
      PendingRun(
        profileId: 'p1',
        sessionId: 'sB',
        assistantId: 'pending-b',
        userText: 'hi B',
        text: 'partial',
        startedAt: DateTime.utc(2026, 12, 9, 10, 2),
      ),
    );

    // Force-reloading sA as empty must evict its cached messages.
    sessionAReturnEmpty = true;
    await controller.openSession(sessionA, force: true);
    expect(container.read(chatControllerProvider).messages, isEmpty);

    // Switching from sA to sB must ignore sB's stale cache because sB has a PendingRun.
    final openBFuture = controller.openSession(sessionB);
    expect(container.read(chatControllerProvider).loading, isTrue);
    expect(container.read(chatControllerProvider).messages, isEmpty);
    await openBFuture;
  });

  testWidgets('MessageListView tail fast path drops stale keys on same count',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final createdAt = DateTime(2026, 12, 9, 10, 0);
    final longText = List.generate(
      4,
      (i) => '## Section $i\n\n${'alpha ' * 35}',
    ).join('\n\n');

    Widget buildWith(ChatMessage tail) => MaterialApp(
          home: Scaffold(
            body: MessageListView(
              messages: [tail],
              scrollController: controller,
              activityDisplay: ActivityDisplay.autoCollapse,
            ),
          ),
        );

    final withImage = ChatMessage(
      id: 'tail-key',
      role: ChatRole.assistant,
      parts: [
        const ErrorPart('err-1'),
        TextPart(longText),
      ],
      createdAt: createdAt,
      streaming: true,
    );
    await tester.pumpWidget(buildWith(withImage));
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    expect(find.text('err-1'), findsOneWidget);

    // Same row count (hdr + chunks + error + ftr), with keys shifted from
    // (b0, b1::c*) to (b0::c*, b1).
    final withLeadingReasoning = ChatMessage(
      id: 'tail-key',
      role: ChatRole.assistant,
      parts: [
        const TextPart(''),
        TextPart(longText),
        const ErrorPart('err-2'),
      ],
      createdAt: createdAt,
      streaming: true,
    );
    await tester.pumpWidget(buildWith(withLeadingReasoning));
    controller.jumpTo(0);
    await tester.pump();
    expect(find.text('err-2'), findsOneWidget);
    expect(find.text('err-1'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _ParallelCountingCredentialStore implements CredentialStore {
  final Completer<void> passwordStarted = Completer<void>();
  final Completer<void> tokenStarted = Completer<void>();
  final Completer<void> expiryStarted = Completer<void>();
  final Completer<void> release = Completer<void>();

  int passwordReads = 0;
  int tokenReads = 0;
  int expiryReads = 0;

  @override
  Future<void> deleteCredentials(String profileId) async {}

  @override
  Future<void> deletePassword(String profileId) async {}

  @override
  Future<void> deleteSession(String profileId) async {}

  @override
  Future<String?> readPassword(String profileId) async {
    passwordReads++;
    if (!passwordStarted.isCompleted) passwordStarted.complete();
    await release.future;
    return 'secret';
  }

  @override
  Future<String?> readToken(String profileId) async {
    tokenReads++;
    if (!tokenStarted.isCompleted) tokenStarted.complete();
    await release.future;
    return 'jwt-token';
  }

  @override
  Future<DateTime?> readTokenExpiry(String profileId) async {
    expiryReads++;
    if (!expiryStarted.isCompleted) expiryStarted.complete();
    await release.future;
    return DateTime.utc(2030, 1, 1);
  }

  @override
  Future<void> savePassword(String profileId, String password) async {}

  @override
  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) async {}
}
