import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';

void main() {
  group('SessionGroup', () {
    test('splits sessions into today, week and earlier', () {
      final now = DateTime(2026, 12, 2, 12);
      final groups = SessionGroup.group(
        [
          ChatSession(id: 'a', title: 'A', updatedAt: now),
          ChatSession(
            id: 'b',
            title: 'B',
            updatedAt: now.subtract(const Duration(days: 3)),
          ),
          ChatSession(
            id: 'c',
            title: 'C',
            updatedAt: now.subtract(const Duration(days: 30)),
          ),
        ],
        now: now,
      );

      expect(groups.map((group) => group.label), ['今天', '7 天内', '更早']);
      expect(groups.first.sessions.single.id, 'a');
      expect(groups[1].sessions.single.id, 'b');
      expect(groups.last.sessions.single.id, 'c');
    });

    test('omits empty groups', () {
      final now = DateTime(2026, 12, 2, 12);
      final groups = SessionGroup.group(
        [ChatSession(id: 'a', title: 'A', updatedAt: now)],
        now: now,
      );

      expect(groups, hasLength(1));
      expect(groups.single.label, '今天');
    });
  });

  group('ArtifactDocument', () {
    test('extracts html, svg and mermaid fences', () {
      const markdown = '''
Some text.

```html
<div>hello</div>
```

```svg
<svg></svg>
```

```mermaid
graph TD; A-->B;
```

```dart
void main() {}
```
''';
      final artifacts = ArtifactDocument.extractFromMarkdown(
        markdown,
        messageId: 'm1',
      );

      expect(artifacts, hasLength(3));
      expect(artifacts[0].language, 'html');
      expect(artifacts[0].id, 'm1-0');
      expect(artifacts[1].isSvg, isTrue);
      expect(artifacts[2].isMermaid, isTrue);
    });
  });

  group('ChatMessage', () {
    test('appends text and reasoning parts in reading order', () {
      final message = ChatMessage(
        id: 'm',
        role: ChatRole.assistant,
        parts: const [],
        createdAt: DateTime(2026, 12, 2),
      );

      final withText = message.withText('answer');
      final withReasoning = withText.withReasoning('thinking');

      expect(withReasoning.parts.first, isA<ReasoningPart>());
      expect(withReasoning.text, 'answer');
      expect(withReasoning.reasoningText, 'thinking');
    });

    test('merges streamed tool argument fragments', () {
      final message = ChatMessage(
        id: 'm',
        role: ChatRole.assistant,
        parts: const [],
        createdAt: DateTime(2026, 12, 2),
      );

      final first = message.upsertToolCall(
        const ToolCallInfo(
          id: 'call_1',
          name: 'search',
          argumentsText: '{"q":',
        ),
      );
      final second = first.upsertToolCall(
        const ToolCallInfo(
          id: 'call_1',
          name: 'search',
          argumentsText: '"astrbot"}',
          status: ToolCallStatus.success,
        ),
      );

      expect(second.toolParts, hasLength(1));
      expect(second.toolParts.single.call.argumentsText, '{"q":"astrbot"}');
      expect(second.toolParts.single.call.status, ToolCallStatus.success);
    });

    test('keeps the provider source id used by the models endpoint', () {
      final provider = ProviderInfo.fromJson(const {
        'id': 'agnes/agnes-3.0-flash',
        'provider': 'openai',
        'provider_source_id': 'agnes',
        'model': 'agnes-3.0-flash',
      });

      expect(provider.id, 'agnes/agnes-3.0-flash');
      expect(provider.sourceId, 'agnes');
      expect(provider.name, 'openai · agnes-3.0-flash');
    });
  });
}
