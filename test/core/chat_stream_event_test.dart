import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

ChatStreamEvent map(String data, {String? event}) {
  return ChatStreamEventMapper.fromSse(SseEvent(data: data, event: event));
}

void main() {
  group('ChatStreamEventMapper', () {
    test('maps OpenAI-style delta content', () {
      final event = map(
        '{"choices":[{"delta":{"content":"你好"}}]}',
      );

      expect(event.type, ChatStreamEventType.text);
      expect(event.text, '你好');
      expect(event.isDelta, isTrue);
    });

    test('maps reasoning content', () {
      final event = map(
        '{"choices":[{"delta":{"reasoning_content":"thinking..."}}]}',
      );

      expect(event.reasoning, 'thinking...');
      expect(event.reasoningIsDelta, isTrue);
    });

    test('maps tool calls', () {
      final event = map(
        '{"choices":[{"delta":{"tool_calls":[{"id":"call_1",'
        '"function":{"name":"search","arguments":"{\\"q\\":\\"astrbot\\"}"}}]}}]}',
      );

      expect(event.type, ChatStreamEventType.toolCall);
      expect(event.toolCall?.name, 'search');
      expect(event.toolCall?.argumentsText, contains('astrbot'));
    });

    test('recognizes done sentinel', () {
      final event = map('[DONE]');
      expect(event.type, ChatStreamEventType.done);
    });

    test('surfaces error events', () {
      final event = map('{"error":"quota exceeded"}');
      expect(event.type, ChatStreamEventType.error);
      expect(event.error, contains('quota'));
    });

    test('falls back to plain text for non-JSON payloads', () {
      final event = map('plain token stream');
      expect(event.type, ChatStreamEventType.text);
      expect(event.text, 'plain token stream');
    });
  });
}
