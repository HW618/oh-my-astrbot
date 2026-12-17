import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/auth/auth_models.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/chat/application/chat_controller.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_detail_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_list_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _ApplyClient extends AstrBotApiClient {
  _ApplyClient({this.applyError})
      : super(
          profile: const ServerProfile(
            id: 'p1',
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  final String? applyError;
  int applyCalls = 0;
  String? lastConversationId;

  @override
  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    applyCalls += 1;
    lastConversationId = conversationId;
    final error = applyError;
    if (error != null) {
      throw ApiException(message: error);
    }
  }

  @override
  Future<ParsedSession> getSession(
    String sessionId, {
    int page = 1,
    int pageSize = 1000,
  }) async =>
      ParsedSession(
        session: ChatSession(
          id: sessionId,
          title: '',
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        messages: const [],
      );
}

class _ApplyThenHoldClient extends _ApplyClient {
  @override
  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    if (applyCalls == 0) {
      applyCalls += 1;
      lastConversationId = conversationId;
      throw ApiException(
        message: '当前会话尚未建立，请先发送一条消息后再切换人格。',
      );
    }
    return super.applyPersona(
      personaId: personaId,
      conversationId: conversationId,
      umo: umo,
      profileId: profileId,
    );
  }
}

class _ApplyFailAfterSuccessClient extends _ApplyClient {
  bool failOnNextApply = false;

  @override
  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    if (failOnNextApply) {
      applyCalls += 1;
      lastConversationId = conversationId;
      throw ApiException(message: 'unexpected rebind');
    }
    return super.applyPersona(
      personaId: personaId,
      conversationId: conversationId,
      umo: umo,
      profileId: profileId,
    );
  }
}

class _SendStopClient extends _ApplyClient {
  String? lastSelectedProvider;
  String? lastSelectedModel;

  @override
  Stream<ChatStreamEvent> streamChat({
    required String message,
    String? sessionId,
    String? configId,
    String? configName,
    String? selectedProvider,
    String? selectedModel,
    List<AttachmentRef> attachments = const [],
    bool enableReasoning = true,
    bool enableStreaming = true,
    CancelToken? cancelToken,
  }) async* {
    lastSelectedProvider = selectedProvider;
    lastSelectedModel = selectedModel;
    throw ApiException(message: 'stop after flush');
  }
}

class _RegenerateCaptureClient extends _ApplyClient {
  String? lastSelectedProvider;
  String? lastSelectedModel;

  @override
  Stream<ChatStreamEvent> regenerateMessage({
    required String sessionId,
    required String messageId,
    String? selectedProvider,
    String? selectedModel,
    bool enableStreaming = true,
    bool enableReasoning = true,
    CancelToken? cancelToken,
  }) async* {
    lastSelectedProvider = selectedProvider;
    lastSelectedModel = selectedModel;
    yield const ChatStreamEvent(type: ChatStreamEventType.done);
  }
}

class _GatedApplyClient extends _ApplyClient {
  final Completer<void> started = Completer<void>();
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    applyCalls += 1;
    lastConversationId = conversationId;
    if (!started.isCompleted) {
      started.complete();
    }
    await gate.future;
    throw ApiException(message: '服务器拒绝');
  }
}

class _PendingFlushClient extends _ApplyClient {
  int personaCalls = 0;
  String? lastPersonaConversation;

  @override
  Future<ChatSession?> createSession() async => ChatSession(
        id: 'sess-new',
        title: '新对话',
        updatedAt: _epoch,
      );

  @override
  Future<void> applyPersona({
    required String personaId,
    String? conversationId,
    String? umo,
    String? profileId,
  }) async {
    personaCalls += 1;
    lastPersonaConversation = conversationId;
    if (personaCalls == 1) {
      throw ApiException(
        message: '当前会话尚未建立，请先发送一条消息后再切换人格。',
      );
    }
  }

  @override
  Stream<ChatStreamEvent> streamChat({
    required String message,
    String? sessionId,
    String? configId,
    String? configName,
    String? selectedProvider,
    String? selectedModel,
    List<AttachmentRef> attachments = const [],
    bool enableReasoning = true,
    bool enableStreaming = true,
    CancelToken? cancelToken,
  }) async* {
    throw ApiException(message: '请求被拒绝', statusCode: 400);
  }
}

class _SeededCatalog extends PersonaCatalog {
  _SeededCatalog(
    super.ref, {
    List<PersonaInfo> personas = const [],
    String? error,
    bool loading = false,
    String? loadedProfileId = 'p1',
  }) {
    state = PersonaCatalogState(
      personas: personas,
      error: error,
      loading: loading,
      loadedProfileId: personas.isEmpty ? null : loadedProfileId,
    );
  }

  @override
  Future<void> load({bool force = false}) async {}
}

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

const _fullPrompt = 'You are a careful reviewer. Never truncate this prompt.';

Future<AppBootstrap> _bootstrap() async {
  SharedPreferences.setMockInitialValues({
    'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
    'astrbot_active_profile_v1': _profile.id,
  });
  return AppBootstrap.load();
}

void main() {
  testWidgets('persona list shows empty state', (tester) async {
    final bootstrap = await _bootstrap();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(ref),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PersonaListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有人格'), findsOneWidget);
    expect(find.text('当前实例没有返回可用人格。'), findsOneWidget);
  });

  testWidgets('persona list shows catalog error', (tester) async {
    final bootstrap = await _bootstrap();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              error: 'Scope persona 不可用',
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

    expect(find.text('Scope persona 不可用'), findsOneWidget);
    expect(find.text('无法加载人格'), findsOneWidget);
  });

  testWidgets('persona detail shows full system prompt from catalog',
      (tester) async {
    final bootstrap = await _bootstrap();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              personas: const [
                PersonaInfo(
                  id: 'reviewer',
                  name: 'Reviewer',
                  systemPrompt: _fullPrompt,
                ),
              ],
            ),
          ),
        ],
        child: const MaterialApp(
          home: PersonaDetailScreen(personaId: 'reviewer'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reviewer'), findsWidgets);
    expect(find.text(_fullPrompt), findsOneWidget);
    expect(find.text('应用到当前对话'), findsOneWidget);
    expect(find.text('创建'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('persona detail renders empty capability selections as none',
      (tester) async {
    final bootstrap = await _bootstrap();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              personas: const [
                PersonaInfo(
                  id: 'none',
                  name: 'None',
                  systemPrompt: _fullPrompt,
                  tools: [],
                  skills: [],
                ),
              ],
            ),
          ),
        ],
        child: const MaterialApp(
          home: PersonaDetailScreen(personaId: 'none'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('不使用'), findsNWidgets(2));
    expect(find.text('1 项'), findsNothing);
  });

  testWidgets('detail apply without conversation snacks pending not success',
      (tester) async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          apiClientProvider.overrideWith((ref) async => client),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              personas: const [
                PersonaInfo(
                  id: 'reviewer',
                  name: 'Reviewer',
                  systemPrompt: _fullPrompt,
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: PersonaDetailScreen(personaId: 'reviewer'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('应用到当前对话'));
    await tester.pumpAndSettle();

    expect(client.applyCalls, 0);
    expect(find.textContaining('发送首条消息'), findsOneWidget);
    expect(find.text('配置已应用'), findsNothing);
  });

  test('applySelection is pending without conversation and keeps persona',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final result =
        await container.read(chatControllerProvider.notifier).applySelection(
              const ChatSelection(
                personaId: 'reviewer',
                personaName: 'Reviewer',
              ),
            );

    expect(result.isPending, isTrue);
    expect(result.message, contains('发送首条消息'));
    expect(client.applyCalls, 0);
    expect(
      container.read(chatControllerProvider).selection.personaId,
      'reviewer',
    );
  });

  test('applySelection rolls back persona when conversation bind fails',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient(applyError: '服务器拒绝');
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'conv-1',
      selection: const ChatSelection(
        personaId: 'old',
        personaName: 'Old',
      ),
    );

    final result = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );

    expect(result.isFailure, isTrue);
    expect(result.message, contains('服务器拒绝'));
    expect(client.applyCalls, 1);
    expect(controller.state.selection.personaId, 'old');
  });

  test('applySelection is pending when conversation row is not established yet',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient(
      applyError: '当前会话尚未建立，请先发送一条消息后再切换人格。',
    );
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(conversationId: 'sess-1');

    final result = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );

    expect(result.isPending, isTrue);
    expect(result.message, contains('发送首条消息'));
    expect(client.applyCalls, 1);
    expect(controller.state.selection.personaId, 'reviewer');
  });

  test('openSession clears stale conversationId', () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'old-cid',
      session: ChatSession(
        id: 'old-session',
        title: 'Old',
        updatedAt: _epoch,
      ),
    );

    await controller.openSession(
      ChatSession(
        id: 'new-session',
        title: 'New',
        updatedAt: _epoch,
      ),
    );

    expect(controller.state.conversationId, isNull);
    expect(controller.state.session?.id, 'new-session');
  });

  test('applySelection prefers open session id over stale conversationId',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'old-cid',
      session: ChatSession(
        id: 'new-session',
        title: 'New',
        updatedAt: _epoch,
      ),
    );

    final result = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );

    expect(result.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);
    expect(client.lastConversationId, 'new-session');
  });

  test('applySelection pending then success clears server bind latch',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyThenHoldClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(conversationId: 'sess-1');

    final pending = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(pending.isPending, isTrue);
    expect(client.applyCalls, 1);

    final success = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(success.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 2);
  });

  test('applySelection same persona model change skips applyPersona', () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyFailAfterSuccessClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(conversationId: 'conv-1');

    final bound = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
        modelId: 'm1',
        modelName: 'Model 1',
      ),
    );
    expect(bound.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);

    client.failOnNextApply = true;
    final modelOnly = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
        modelId: 'm2',
        modelName: 'Model 2',
      ),
    );

    expect(modelOnly.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);
    expect(controller.state.selection.modelId, 'm2');
    expect(controller.state.selection.modelName, 'Model 2');
  });

  test('applySelection model-only without conversation succeeds', () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    // Brand-new chat: persona kept locally from a prior pending bind, but no
    // conversation id yet. Changing only the model must not require a send.
    controller.state = controller.state.copyWith(
      selection: const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
        modelId: 'm1',
        modelName: 'Model 1',
      ),
    );

    final result = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
        modelId: 'm2',
        modelName: 'Model 2',
      ),
    );

    expect(result.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 0);
    expect(controller.state.selection.modelId, 'm2');
    expect(controller.state.selection.modelName, 'Model 2');
    expect(controller.state.selection.personaId, 'reviewer');
  });

  test('saveDraft can target an explicit session key after switch', () async {
    final bootstrap = await _bootstrap();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    await controller.saveDraft('left behind', sessionKey: 'sess-old');
    controller.state = controller.state.copyWith(
      session: ChatSession(
        id: 'sess-new',
        title: 'New',
        updatedAt: _epoch,
      ),
    );
    await controller.saveDraft('current', sessionKey: 'sess-new');

    expect(bootstrap.drafts.read(_profile.id, 'sess-old'), 'left behind');
    expect(bootstrap.drafts.read(_profile.id, 'sess-new'), 'current');
    expect(controller.loadDraft(), 'current');
  });

  test('applySelection different persona still calls applyPersona', () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(conversationId: 'conv-1');

    final first = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(first.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);

    final second = await controller.applySelection(
      const ChatSelection(
        personaId: 'writer',
        personaName: 'Writer',
      ),
    );
    expect(second.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 2);
    expect(controller.state.selection.personaId, 'writer');
  });

  test('applySelection same persona after openSession rebinds conversation',
      () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'conv-1',
      session: ChatSession(
        id: 'conv-1',
        title: 'First',
        updatedAt: _epoch,
      ),
    );

    final bound = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(bound.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);
    expect(client.lastConversationId, 'conv-1');

    await controller.openSession(
      ChatSession(
        id: 'conv-2',
        title: 'Second',
        updatedAt: _epoch,
      ),
    );
    expect(controller.state.selection.personaId, 'reviewer');

    final rebound = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(rebound.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 2);
    expect(client.lastConversationId, 'conv-2');
  });

  test('send does not re-apply persona after successful bind', () async {
    final bootstrap = await _bootstrap();
    final client = _SendStopClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'conv-1',
      session: ChatSession(
        id: 'conv-1',
        title: 'Chat',
        updatedAt: _epoch,
      ),
    );

    final applied = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(applied.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);

    await controller.send('hello');
    expect(client.applyCalls, 1);
  });

  test('send forwards selected provider and model like WebChat', () async {
    final bootstrap = await _bootstrap();
    final client = _SendStopClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'conv-1',
      session: ChatSession(
        id: 'conv-1',
        title: 'Chat',
        updatedAt: _epoch,
      ),
      selection: const ChatSelection(
        providerId: 'nvidia',
        modelId: 'google/gemma-3-12b-it',
        modelName: 'google/gemma-3-12b-it',
      ),
    );

    await controller.send('hello');
    expect(client.lastSelectedProvider, 'nvidia');
    expect(client.lastSelectedModel, 'google/gemma-3-12b-it');
  });

  test('applySelection succeeds when conversation exists', () async {
    final bootstrap = await _bootstrap();
    final client = _ApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(conversationId: 'conv-1');

    final result = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );

    expect(result.kind, ApplySelectionKind.success);
    expect(client.applyCalls, 1);
    expect(client.lastConversationId, 'conv-1');
  });

  test('regenerate falls back to applied provider and model override',
      () async {
    final bootstrap = await _bootstrap();
    final client = _RegenerateCaptureClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      session: ChatSession(id: 'conv-1', title: 'Chat', updatedAt: _epoch),
      selection: const ChatSelection(
        providerId: 'nvidia',
        modelId: 'm-applied',
        modelName: 'Applied Model',
      ),
    );

    await controller.regenerate(
      ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        parts: const [TextPart('hello')],
        createdAt: _epoch,
      ),
    );

    expect(client.lastSelectedProvider, 'nvidia');
    expect(client.lastSelectedModel, 'm-applied');
  });

  test('regenerate keeps explicit temporary model override', () async {
    final bootstrap = await _bootstrap();
    final client = _RegenerateCaptureClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      session: ChatSession(id: 'conv-1', title: 'Chat', updatedAt: _epoch),
      selection: const ChatSelection(
        providerId: 'nvidia',
        modelId: 'm-applied',
        modelName: 'Applied Model',
      ),
    );

    await controller.regenerate(
      ChatMessage(
        id: 'a1',
        role: ChatRole.assistant,
        parts: const [TextPart('hello')],
        createdAt: _epoch,
      ),
      selectedProvider: 'openai',
      selectedModel: 'm-temp',
    );

    expect(client.lastSelectedProvider, 'openai');
    expect(client.lastSelectedModel, 'm-temp');
  });

  test('late apply result after session switch does not roll back new chat',
      () async {
    final bootstrap = await _bootstrap();
    final client = _GatedApplyClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    controller.state = controller.state.copyWith(
      conversationId: 'conv-1',
      session: ChatSession(id: 'conv-1', title: 'First', updatedAt: _epoch),
      selection: const ChatSelection(
        personaId: 'old',
        personaName: 'Old',
      ),
    );

    final pendingApply = controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    await client.started.future;
    expect(client.lastConversationId, 'conv-1');

    await controller.openSession(
      ChatSession(id: 'conv-2', title: 'Second', updatedAt: _epoch),
    );
    client.gate.complete();
    final result = await pendingApply;

    expect(result.isFailure, isTrue);
    expect(controller.state.session?.id, 'conv-2');
    expect(controller.state.selection.personaId, 'reviewer');
    expect(controller.state.error, isNull);
  });

  test('failed turn retries a deferred persona bind', () async {
    final bootstrap = await _bootstrap();
    final client = _PendingFlushClient();
    final container = ProviderContainer(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final controller = container.read(chatControllerProvider.notifier);
    final pending = await controller.applySelection(
      const ChatSelection(
        personaId: 'reviewer',
        personaName: 'Reviewer',
      ),
    );
    expect(pending.isPending, isTrue);

    await controller.send('hello');

    expect(client.personaCalls, 2);
    expect(client.lastPersonaConversation, 'sess-new');
    expect(controller.state.sending, isFalse);
  });

  testWidgets('list search filters locally and opens detail route',
      (tester) async {
    final bootstrap = await _bootstrap();
    final router = GoRouter(
      initialLocation: '/personas',
      routes: [
        GoRoute(
          path: '/personas',
          builder: (context, state) => const PersonaListScreen(),
        ),
        GoRoute(
          path: '/personas/detail',
          builder: (context, state) => PersonaDetailScreen(
            personaId: state.uri.queryParameters['id'] ?? '',
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapProvider.overrideWithValue(bootstrap),
          personaCatalogProvider.overrideWith(
            (ref) => _SeededCatalog(
              ref,
              personas: const [
                PersonaInfo(
                  id: 'writer',
                  name: 'Writer',
                  systemPrompt: 'write carefully',
                ),
                PersonaInfo(
                  id: 'coder',
                  name: 'Coder',
                  systemPrompt: 'ship small diffs',
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Writer'), findsOneWidget);
    expect(find.text('Coder'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'coder');
    await tester.pumpAndSettle();

    expect(find.text('Coder'), findsOneWidget);
    expect(find.text('Writer'), findsNothing);

    await tester.tap(find.text('Coder'));
    await tester.pumpAndSettle();

    expect(find.text('ship small diffs'), findsOneWidget);
  });
}
