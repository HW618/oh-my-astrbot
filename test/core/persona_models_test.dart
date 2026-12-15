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
      expect(persona.tools, ['web_search']);
      expect(persona.skills, ['review']);
      expect(persona.folderId, 'folder-1');
      expect(persona.emoji, '🤖');
      expect(persona.sortOrder, 3);
      expect(persona.createdAt, DateTime.parse('2026-10-30T07:44:25.159046'));
      expect(persona.updatedAt, DateTime.parse('2026-10-30T08:00:00.000000'));
    });
  });
}
