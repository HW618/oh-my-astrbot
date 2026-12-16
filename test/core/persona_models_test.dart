import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';

void main() {
  group('PersonaInfo.fromJson', () {
    test('retains full system_prompt and derives promptPreview ≤80', () {
      final longPrompt = 'P' * 120;
      expect(longPrompt.length, greaterThan(80));

      final persona = PersonaInfo.fromJson({
        'persona_id': 'code-reviewer',
        'system_prompt': longPrompt,
        'begin_dialogs': <String>[],
      });

      expect(persona.systemPrompt, longPrompt);
      expect(persona.systemPrompt!.length, greaterThan(80));
      expect(persona.promptPreview.length, lessThanOrEqualTo(80));
      expect(persona.promptPreview, isNot(equals(longPrompt)));
      expect(persona.promptPreview.endsWith('…'), isTrue);
      expect(
        longPrompt.startsWith(persona.promptPreview.substring(0, 79)),
        isTrue,
      );
    });

    test('prefers persona_id over generic id when both differ', () {
      final persona = PersonaInfo.fromJson({
        'id': 'display-or-internal',
        'persona_id': 'wire-persona-id',
        'name': 'Friendly Name',
        'system_prompt': 'short',
      });

      expect(persona.id, 'wire-persona-id');
      expect(persona.name, 'Friendly Name');
    });

    test('does not copy truncated system_prompt into description', () {
      final prompt = 'S' * 100;
      expect(prompt.length, greaterThan(80));

      final persona = PersonaInfo.fromJson({
        'persona_id': 'writer',
        'system_prompt': prompt,
        'description': 'server-provided blurb',
      });

      expect(persona.description, 'server-provided blurb');
      expect(persona.description, isNot(persona.systemPrompt));
      expect(persona.description, isNot(startsWith('S' * 40)));
      expect(persona.systemPrompt, prompt);
      expect(persona.promptPreview, isNot(equals(persona.description)));
    });

    test('leaves description null when only system_prompt is present', () {
      final persona = PersonaInfo.fromJson({
        'persona_id': 'minimal',
        'system_prompt': '<system_prompt>',
        'begin_dialogs': <dynamic>[],
        'tools': null,
        'skills': null,
      });

      expect(persona.id, 'minimal');
      expect(persona.name, 'minimal');
      expect(persona.systemPrompt, '<system_prompt>');
      expect(persona.description, isNull);
      expect(persona.promptPreview, '<system_prompt>');
      expect(persona.beginDialogs, isEmpty);
      expect(persona.tools, isNull);
      expect(persona.skills, isNull);
    });

    test('parses begin_dialogs, tools, skills, folder and timestamps', () {
      final persona = PersonaInfo.fromJson({
        'persona_id': 'full',
        'name': 'Full',
        'system_prompt': 'be helpful',
        'begin_dialogs': ['hi', 'hello'],
        'tools': ['web_search'],
        'skills': ['review'],
        'folder_id': 'folder-1',
        'emoji': '🤖',
        'sort_order': 3,
        'created_at': '2026-10-30T07:44:25.159046',
        'updated_at': '2026-10-30T08:00:00.000000',
      });

      expect(persona.beginDialogs, ['hi', 'hello']);
      expect(
        persona.tools,
        [const PersonaSelectionEntry.legacy('web_search')],
      );
      expect(
        persona.skills,
        [const PersonaSelectionEntry.legacy('review')],
      );
      expect(persona.folderId, 'folder-1');
      expect(persona.emoji, '🤖');
      expect(persona.sortOrder, 3);
      expect(persona.createdAt, DateTime.parse('2026-10-30T07:44:25.159046'));
      expect(persona.updatedAt, DateTime.parse('2026-10-30T08:00:00.000000'));
    });

    test('parses custom error message and source selection groups', () {
      final persona = PersonaInfo.fromJson({
        'persona_id': 'full',
        'system_prompt': 'be helpful',
        'custom_error_message': '服务暂时不可用',
        'tools': [
          'legacy_tool',
          {
            'kind': 'tool',
            'source': 'plugin',
            'source_id': 'plugin-1',
            'items': null,
          },
          {
            'kind': 'tool',
            'source': 'mcp',
            'source_id': 'server-1',
            'items': ['fetch', 'search'],
          },
        ],
        'skills': [],
      });

      expect(persona.customErrorMessage, '服务暂时不可用');
      expect(persona.skills, isEmpty);
      expect(persona.tools, const [
        PersonaSelectionEntry.legacy('legacy_tool'),
        PersonaSelectionEntry.group(
          kind: 'tool',
          source: 'plugin',
          sourceId: 'plugin-1',
          items: null,
        ),
        PersonaSelectionEntry.group(
          kind: 'tool',
          source: 'mcp',
          sourceId: 'server-1',
          items: ['fetch', 'search'],
        ),
      ]);
      expect((persona.tools![1].toJson() as Map)['items'], isNull);
    });

    test('distinguishes null (all) from empty (none) selections', () {
      final all = PersonaInfo.fromJson({
        'persona_id': 'all',
        'system_prompt': 'prompt',
        'tools': null,
        'skills': null,
      });
      final none = PersonaInfo.fromJson({
        'persona_id': 'none',
        'system_prompt': 'prompt',
        'tools': [],
        'skills': [],
      });

      expect(all.tools, isNull);
      expect(all.skills, isNull);
      expect(none.tools, isEmpty);
      expect(none.skills, isEmpty);
    });

    test('PersonaDraft round-trips selections and preserves folder_id', () {
      const draft = PersonaDraft(
        personaId: 'reviewer',
        systemPrompt: 'You are a careful reviewer.',
        beginDialogs: ['hi', 'hello'],
        tools: [PersonaSelectionEntry.legacy('legacy_tool')],
        skills: [
          PersonaSelectionEntry.group(
            kind: 'skill',
            source: 'plugin',
            sourceId: 'plugin-1',
            items: null,
          ),
        ],
        customErrorMessage: 'failed',
        folderId: 'folder-1',
      );

      final json = draft.toJson();
      expect(json['persona_id'], 'reviewer');
      expect(json['begin_dialogs'], ['hi', 'hello']);
      expect(json['tools'], ['legacy_tool']);
      expect(json['skills'], [
        {
          'kind': 'skill',
          'source': 'plugin',
          'source_id': 'plugin-1',
          'items': null,
        },
      ]);
      expect(json['custom_error_message'], 'failed');
      expect(json['folder_id'], 'folder-1');

      final parsed = PersonaInfo.fromJson({
        'persona_id': 'reviewer',
        'system_prompt': json['system_prompt'],
        'begin_dialogs': json['begin_dialogs'],
        'tools': json['tools'],
        'skills': json['skills'],
        'custom_error_message': json['custom_error_message'],
        'folder_id': json['folder_id'],
      });
      expect(parsed.tools, draft.tools);
      expect(parsed.skills, draft.skills);
      expect(parsed.customErrorMessage, 'failed');
      expect(parsed.folderId, 'folder-1');
    });

    test('PersonaDraft toPersona trims blank error and keeps existing name',
        () {
      final existing = PersonaInfo.fromJson({
        'persona_id': 'reviewer',
        'name': 'Reviewer Display',
        'system_prompt': 'old prompt text',
        'folder_id': 'folder-1',
        'emoji': '🤖',
        'sort_order': 4,
        'created_at': '2026-10-30T07:44:25.159046',
      });
      const draft = PersonaDraft(
        personaId: ' reviewer ',
        systemPrompt: '  new prompt text  ',
        customErrorMessage: '   ',
        folderId: 'folder-1',
      );

      final updated = draft.toPersona(existing: existing);
      expect(updated.id, 'reviewer');
      expect(updated.name, 'Reviewer Display');
      expect(updated.systemPrompt, 'new prompt text');
      expect(updated.customErrorMessage, isNull);
      expect(updated.folderId, 'folder-1');
      expect(updated.emoji, '🤖');
      expect(updated.sortOrder, 4);
      expect(updated.createdAt, existing.createdAt);
    });
  });
}
