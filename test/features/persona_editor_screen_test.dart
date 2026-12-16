import 'dart:convert';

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
import 'package:oh_my_astrbot/core/storage/app_bootstrap.dart';
import 'package:oh_my_astrbot/features/persona_manager/application/persona_catalog.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_detail_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_editor_screen.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_list_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenProvider implements AccessTokenProvider {
  @override
  Future<String> accessToken({bool forceRefresh = false}) async => 'test-token';
}

class _PersonaClient extends AstrBotApiClient {
  _PersonaClient({
    List<PersonaInfo>? personas,
    this.probeResult = true,
    this.tools = const [],
    this.skills = const [],
  })  : personas = personas ?? [],
        super(
          profile: const ServerProfile(
            id: 'p1',
            name: 'Home',
            baseUrl: 'http://127.0.0.1:6185',
            username: 'admin',
          ),
          tokenProvider: _TokenProvider(),
        );

  List<PersonaInfo> personas;
  bool? probeResult;
  final List<PersonaCapabilityOption> tools;
  final List<PersonaCapabilityOption> skills;
  final List<PersonaDraft> created = [];
  final List<PersonaDraft> updated = [];
  final List<String> deleted = [];

  @override
  Future<bool?> probePersonaWriteSupport() async => probeResult;

  @override
  Future<List<PersonaInfo>> fetchPersonas() async => [...personas];

  @override
  Future<List<PersonaCapabilityOption>> fetchPersonaToolOptions() async =>
      tools;

  @override
  Future<List<PersonaCapabilityOption>> fetchPersonaSkillOptions() async =>
      skills;

  @override
  Future<void> createPersona(PersonaDraft draft) async {
    created.add(draft);
    personas = [
      ...personas,
      draft.toPersona(now: DateTime(2026, 12, 16)),
    ];
  }

  @override
  Future<void> updatePersona(PersonaDraft draft) async {
    updated.add(draft);
    personas = [
      for (final persona in personas)
        if (persona.id == draft.personaId)
          draft.toPersona(existing: persona, now: DateTime(2026, 12, 16))
        else
          persona,
    ];
  }

  @override
  Future<void> deletePersona(String personaId) async {
    deleted.add(personaId);
    personas = [
      for (final persona in personas)
        if (persona.id != personaId) persona,
    ];
  }
}

class _CreateCatalog extends PersonaCatalog {
  _CreateCatalog(super.ref);

  @override
  Future<void> load({bool force = false}) async {}
}

const _profile = ServerProfile(
  id: 'p1',
  name: 'Home',
  baseUrl: 'http://127.0.0.1:6185',
  username: 'admin',
);

const _toolOptions = [
  PersonaCapabilityOption(
    kind: 'tool',
    name: 'search',
    legacyName: 'search',
    key: 'tool:plugin:p1:search',
    source: 'plugin',
    sourceId: 'p1',
    label: 'Plugin A',
  ),
  PersonaCapabilityOption(
    kind: 'tool',
    name: 'mcp_tool',
    legacyName: 'mcp_tool',
    key: 'tool:mcp:s1:mcp_tool',
    source: 'mcp',
    sourceId: 's1',
    label: 'MCP One',
  ),
];

const _skillOptions = [
  PersonaCapabilityOption(
    kind: 'skill',
    name: 'review',
    legacyName: 'review',
    key: 'skill:local::review',
    source: 'local',
    sourceId: null,
    label: '本地技能',
  ),
];

Future<AppBootstrap> _bootstrap() async {
  SharedPreferences.setMockInitialValues({
    'astrbot_profiles_v1': jsonEncode([_profile.toJson()]),
    'astrbot_active_profile_v1': _profile.id,
  });
  return AppBootstrap.load();
}

GoRouter _router({String initialLocation = '/personas'}) => GoRouter(
      initialLocation: initialLocation,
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
        GoRoute(
          path: '/personas/editor',
          builder: (context, state) => PersonaEditorScreen(
            personaId: state.uri.queryParameters['id'],
          ),
        ),
      ],
    );

Future<void> _pumpApp(
  WidgetTester tester, {
  required _PersonaClient client,
  String initialLocation = '/personas',
  bool noLoad = false,
}) async {
  final bootstrap = await _bootstrap();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        bootstrapProvider.overrideWithValue(bootstrap),
        apiClientProvider.overrideWith((ref) async => client),
        if (noLoad)
          personaCatalogProvider.overrideWith((ref) => _CreateCatalog(ref)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: _router(initialLocation: initialLocation),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _editable(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(EditableText),
    );

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final field = find.byKey(ValueKey(key));
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(_editable(key), text);
  await tester.pump();
}

String _fieldText(WidgetTester tester, String key) {
  final editable = tester.widget<EditableText>(_editable(key));
  return editable.controller.text;
}

void main() {
  testWidgets('create flow validates, saves capabilities, and refreshes list',
      (tester) async {
    final client = _PersonaClient(
      tools: _toolOptions,
      skills: _skillOptions,
    );
    await _pumpApp(tester, client: client);

    expect(find.byKey(const ValueKey('persona-create-fab')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('persona-create-fab')));
    await tester.pumpAndSettle();
    expect(find.text('创建人格'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();
    expect(find.text('请输入人格 ID'), findsOneWidget);
    expect(find.text('请输入系统提示词'), findsOneWidget);
    expect(client.created, isEmpty);

    await _enter(tester, 'persona-id-field', 'new_persona');
    await _enter(
      tester,
      'persona-prompt-field',
      'You are a careful reviewer.',
    );
    await _enter(tester, 'persona-error-field', '服务不可用');

    final addDialog = find.byKey(const ValueKey('add-dialog-pair'));
    await tester.ensureVisible(addDialog);
    await tester.pumpAndSettle();
    await tester.tap(addDialog);
    await tester.pumpAndSettle();
    await _enter(tester, 'dialog-user-0', '你好');
    await _enter(tester, 'dialog-assistant-0', '你好！');

    final toolsPartial = find.byKey(const ValueKey('tools-mode-partial'));
    await tester.ensureVisible(toolsPartial);
    await tester.pumpAndSettle();
    await tester.tap(toolsPartial);
    await tester.pumpAndSettle();
    expect(find.text('Plugin A'), findsOneWidget);
    expect(find.text('MCP One'), findsOneWidget);

    final mcpGroup = find.text('MCP One');
    await tester.ensureVisible(mcpGroup);
    await tester.pumpAndSettle();
    await tester.tap(mcpGroup);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();

    expect(client.created, hasLength(1));
    final draft = client.created.single;
    expect(draft.personaId, 'new_persona');
    expect(draft.systemPrompt, 'You are a careful reviewer.');
    expect(draft.beginDialogs, ['你好', '你好！']);
    expect(draft.customErrorMessage, '服务不可用');
    expect(draft.folderId, isNull);
    expect(draft.skills, isNull);
    expect(draft.tools, const [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'plugin',
        sourceId: 'p1',
        items: ['search'],
      ),
    ]);
    expect(find.text('人格已创建'), findsOneWidget);
    expect(find.text('new_persona'), findsWidgets);
  });

  testWidgets('create validates duplicate persona id and prompt length',
      (tester) async {
    final client = _PersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'system_prompt': 'Write concise copy.',
        }),
      ],
      tools: _toolOptions,
      skills: _skillOptions,
    );
    await _pumpApp(tester, client: client);
    await tester.tap(find.byKey(const ValueKey('persona-create-fab')));
    await tester.pumpAndSettle();

    await _enter(tester, 'persona-id-field', 'writer');
    await _enter(tester, 'persona-prompt-field', 'short');
    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();

    expect(find.text('人格 ID 已存在'), findsOneWidget);
    expect(find.text('系统提示词至少需要 10 个字符'), findsOneWidget);
    expect(client.created, isEmpty);
  });

  testWidgets('edit flow preloads fields and preserves hidden fields on save',
      (tester) async {
    final existing = PersonaInfo.fromJson({
      'persona_id': 'reviewer',
      'name': 'Reviewer',
      'system_prompt': 'You are a careful reviewer.',
      'begin_dialogs': ['hi', 'hello'],
      'custom_error_message': '旧错误',
      'tools': [
        {
          'kind': 'tool',
          'source': 'plugin',
          'source_id': 'p1',
          'items': ['search'],
        },
      ],
      'skills': null,
      'folder_id': 'folder-1',
    });
    final client = _PersonaClient(
      personas: [existing],
      tools: _toolOptions,
      skills: _skillOptions,
    );
    await _pumpApp(
      tester,
      client: client,
      initialLocation: '/personas/detail?id=reviewer',
    );

    expect(find.byKey(const ValueKey('persona-edit-action')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('persona-edit-action')));
    await tester.pumpAndSettle();

    expect(find.text('编辑人格'), findsWidgets);
    expect(_fieldText(tester, 'persona-id-field'), 'reviewer');
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('persona-id-field')))
          .enabled,
      isFalse,
    );
    expect(
      _fieldText(tester, 'persona-prompt-field'),
      'You are a careful reviewer.',
    );

    await _enter(
      tester,
      'persona-prompt-field',
      'You are an updated careful reviewer.',
    );
    await _enter(tester, 'persona-error-field', '新错误');

    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();

    expect(client.updated, hasLength(1));
    final draft = client.updated.single;
    expect(draft.personaId, 'reviewer');
    expect(draft.systemPrompt, 'You are an updated careful reviewer.');
    expect(draft.customErrorMessage, '新错误');
    expect(draft.tools, const [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'plugin',
        sourceId: 'p1',
        items: ['search'],
      ),
    ]);
    expect(draft.skills, isNull);
    expect(draft.folderId, 'folder-1');
    expect(find.text('You are an updated careful reviewer.'), findsOneWidget);
  });

  testWidgets('detail delete confirms then removes persona and returns to list',
      (tester) async {
    final client = _PersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'system_prompt': 'Write concise copy.',
        }),
      ],
    );
    await _pumpApp(
      tester,
      client: client,
      initialLocation: '/personas/detail?id=writer',
    );

    final deleteAction = find.byKey(const ValueKey('persona-delete-action'));
    expect(deleteAction, findsOneWidget);
    await tester.tap(deleteAction);
    await tester.pumpAndSettle();
    expect(find.textContaining('确定删除人格'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-delete-persona')));
    await tester.pumpAndSettle();

    expect(client.deleted, ['writer']);
    expect(find.text('人格已删除'), findsOneWidget);
    expect(find.text('还没有人格'), findsOneWidget);
  });

  testWidgets('default persona cannot be deleted from detail', (tester) async {
    final client = _PersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'default',
          'system_prompt': 'You are helpful.',
        }),
      ],
    );
    await _pumpApp(
      tester,
      client: client,
      initialLocation: '/personas/detail?id=default',
    );

    expect(find.byKey(const ValueKey('persona-edit-action')), findsOneWidget);
    expect(find.byKey(const ValueKey('persona-delete-action')), findsNothing);
  });

  testWidgets('read-only probe hides create/edit/delete affordances',
      (tester) async {
    final client = _PersonaClient(
      probeResult: false,
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'system_prompt': 'Write concise copy.',
        }),
      ],
    );
    await _pumpApp(tester, client: client);

    expect(find.byKey(const ValueKey('persona-create-fab')), findsNothing);
    expect(find.textContaining('只读模式'), findsOneWidget);

    await tester.tap(find.text('writer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('当前实例只读'), findsOneWidget);
    expect(find.byKey(const ValueKey('persona-edit-action')), findsNothing);
    expect(find.byKey(const ValueKey('persona-delete-action')), findsNothing);
  });
  testWidgets('read-only probe blocks direct editor navigation',
      (tester) async {
    final client = _PersonaClient(
      probeResult: false,
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'writer',
          'system_prompt': 'Write concise copy.',
        }),
      ],
    );
    await _pumpApp(
      tester,
      client: client,
      initialLocation: '/personas/editor?id=writer',
    );

    expect(find.textContaining('未开放创建、编辑或删除人格的接口'), findsOneWidget);
    expect(find.byKey(const ValueKey('persona-save-button')), findsNothing);
    expect(client.updated, isEmpty);
  });

  testWidgets('odd begin_dialogs surface the orphan and block save',
      (tester) async {
    final client = _PersonaClient(
      personas: [
        PersonaInfo.fromJson({
          'persona_id': 'odd',
          'system_prompt': 'You are careful.',
          'begin_dialogs': ['孤立用户消息'],
        }),
      ],
      tools: _toolOptions,
      skills: _skillOptions,
    );
    await _pumpApp(
      tester,
      client: client,
      initialLocation: '/personas/detail?id=odd',
    );
    await tester.tap(find.byKey(const ValueKey('persona-edit-action')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('dialog-orphan-0')), findsOneWidget);
    expect(find.textContaining('缺少对应的助手回复'), findsOneWidget);
    expect(_fieldText(tester, 'dialog-user-0'), '孤立用户消息');

    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('预设对话数量为奇数'), findsOneWidget);
    expect(client.updated, isEmpty);

    await tester.ensureVisible(
      find.byKey(const ValueKey('complete-orphan-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('complete-orphan-0')));
    await tester.pumpAndSettle();
    await _enter(tester, 'dialog-assistant-0', '补全的助手回复');
    await tester.tap(find.byKey(const ValueKey('persona-save-button')));
    await tester.pumpAndSettle();

    expect(client.updated, hasLength(1));
    expect(client.updated.single.beginDialogs, ['孤立用户消息', '补全的助手回复']);
  });
}
