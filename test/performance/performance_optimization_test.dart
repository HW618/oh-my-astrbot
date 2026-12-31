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
}
