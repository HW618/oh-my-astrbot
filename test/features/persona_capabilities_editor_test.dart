import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/features/persona_manager/presentation/persona_capabilities_editor.dart';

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
    name: 'fetch',
    legacyName: 'fetch',
    key: 'tool:plugin:p1:fetch',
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
    description: 'Code review',
  ),
  PersonaCapabilityOption(
    kind: 'skill',
    name: 'documents',
    legacyName: 'documents',
    key: 'skill:plugin:p1:documents',
    source: 'plugin',
    sourceId: 'p1',
    label: 'Plugin A',
  ),
];

void main() {
  testWidgets('mode switches materialize, clear, and restore selections',
      (tester) async {
    List<PersonaSelectionEntry>? tools;
    List<PersonaSelectionEntry>? skills;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PersonaCapabilitiesEditor(
                tools: tools,
                skills: skills,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: false,
                loadingSkills: false,
                toolsError: null,
                skillsError: null,
                onRetryTools: () {},
                onRetrySkills: () {},
                onToolsChanged: (value) => setState(() => tools = value),
                onSkillsChanged: (value) => setState(() => skills = value),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tools, isNull);
    expect(skills, isNull);

    await tester.tap(find.byKey(const ValueKey('tools-mode-partial')));
    await tester.pumpAndSettle();

    expect(tools, const [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'plugin',
        sourceId: 'p1',
        items: ['search', 'fetch'],
      ),
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'mcp',
        sourceId: 's1',
        items: ['mcp_tool'],
      ),
    ]);
    expect(skills, isNull);
    expect(find.text('Plugin A'), findsOneWidget);
    expect(find.text('MCP One'), findsOneWidget);

    await tester.tap(find.text('Plugin A'));
    await tester.pumpAndSettle();
    expect(tools, const [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'mcp',
        sourceId: 's1',
        items: ['mcp_tool'],
      ),
    ]);

    await tester.tap(find.byKey(const ValueKey('tools-mode-none')));
    await tester.pumpAndSettle();
    expect(tools, isEmpty);

    await tester.tap(find.byKey(const ValueKey('tools-mode-all')));
    await tester.pumpAndSettle();
    expect(tools, isNull);
  });

  testWidgets('group dialog saves a partial member selection', (tester) async {
    List<PersonaSelectionEntry>? tools;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PersonaCapabilitiesEditor(
                tools: tools,
                skills: null,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: false,
                loadingSkills: false,
                toolsError: null,
                skillsError: null,
                onRetryTools: () {},
                onRetrySkills: () {},
                onToolsChanged: (value) => setState(() => tools = value),
                onSkillsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('tools-mode-partial')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('配置工具').first);
    await tester.pumpAndSettle();
    expect(find.text('fetch'), findsOneWidget);

    await tester.tap(find.text('fetch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final pluginGroup = tools!.singleWhere(
      (entry) => entry.isGroup && entry.sourceId == 'p1',
    );
    expect(pluginGroup.items, ['search']);
    expect(
      tools!
          .singleWhere(
            (entry) => entry.isGroup && entry.sourceId == 's1',
          )
          .items,
      ['mcp_tool'],
    );
  });

  testWidgets('local skills are individual rows and plugin skills are grouped',
      (tester) async {
    List<PersonaSelectionEntry>? skills;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PersonaCapabilitiesEditor(
                tools: null,
                skills: skills,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: false,
                loadingSkills: false,
                toolsError: null,
                skillsError: null,
                onRetryTools: () {},
                onRetrySkills: () {},
                onToolsChanged: (_) {},
                onSkillsChanged: (value) => setState(() => skills = value),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('skills-mode-partial')));
    await tester.pumpAndSettle();

    expect(find.text('review'), findsOneWidget);
    expect(find.text('Code review'), findsOneWidget);
    expect(find.text('本地技能'), findsOneWidget);
    expect(find.text('Plugin A'), findsOneWidget);
    expect(find.text('插件'), findsOneWidget);

    await tester.tap(find.text('review'));
    await tester.pumpAndSettle();
    expect(skills, const [
      PersonaSelectionEntry.group(
        kind: 'skill',
        source: 'plugin',
        sourceId: 'p1',
        items: ['documents'],
      ),
    ]);
  });

  testWidgets('legacy names match unique catalog items and upgrade on toggle',
      (tester) async {
    List<PersonaSelectionEntry>? tools = const [
      PersonaSelectionEntry.legacy('search'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PersonaCapabilitiesEditor(
                tools: tools,
                skills: null,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: false,
                loadingSkills: false,
                toolsError: null,
                skillsError: null,
                onRetryTools: () {},
                onRetrySkills: () {},
                onToolsChanged: (value) => setState(() => tools = value),
                onSkillsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已选但当前不可用'), findsNothing);
    expect(find.text('1/2 个工具已选'), findsOneWidget);

    await tester.tap(find.text('Plugin A'));
    await tester.pumpAndSettle();
    expect(tools, const [
      PersonaSelectionEntry.group(
        kind: 'tool',
        source: 'plugin',
        sourceId: 'p1',
        items: null,
      ),
    ]);
  });

  testWidgets('unavailable saved selections can be removed and undone',
      (tester) async {
    List<PersonaSelectionEntry>? tools = const [
      PersonaSelectionEntry.legacy('old_tool'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PersonaCapabilitiesEditor(
                tools: tools,
                skills: null,
                toolOptions: _toolOptions,
                skillOptions: _skillOptions,
                loadingTools: false,
                loadingSkills: false,
                toolsError: null,
                skillsError: null,
                onRetryTools: () {},
                onRetrySkills: () {},
                onToolsChanged: (value) => setState(() => tools = value),
                onSkillsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已选但当前不可用的工具'), findsOneWidget);
    expect(find.text('old_tool'), findsOneWidget);

    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(tools, isEmpty);
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(tools, const [PersonaSelectionEntry.legacy('old_tool')]);
  });
}
