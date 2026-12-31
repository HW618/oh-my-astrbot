import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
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

    test('treats AstrBot plain chunks as deltas', () {
      final first = map('{"type":"plain","data":"你好","streaming":true}');
      final second = map('{"type":"plain","data":"，我是助手。"}');

      expect(first.type, ChatStreamEventType.text);
      expect(first.text, '你好');
      expect(first.isDelta, isTrue);
      expect(second.text, '，我是助手。');
      expect(second.isDelta, isTrue);
    });

    test('keeps the accumulated text carried by AstrBot complete', () {
      final event = map(
        '{"type":"complete","data":"你好，我是助手。",'
        '"message_id":"m1","streaming":true}',
      );

      expect(event.type, ChatStreamEventType.text);
      expect(event.text, '你好，我是助手。');
      expect(event.isDelta, isFalse);
    });

    test('maps AstrBot reasoning plain frames by chain_type', () {
      final event = map(
        '{"type":"plain","data":"让我先想一想",'
        '"streaming":true,"chain_type":"reasoning"}',
      );

      expect(event.type, ChatStreamEventType.reasoning);
      expect(event.reasoning, '让我先想一想');
      expect(event.reasoningIsDelta, isTrue);
      expect(event.text, isNull);
    });

    test('maps AstrBot tool call plain frames by chain_type', () {
      final event = map(
        '{"type":"plain","chain_type":"tool_call","streaming":true,'
        '"data":"{\\"id\\":\\"c1\\",\\"name\\":\\"search\\",'
        '\\"args\\":{\\"q\\":\\"x\\"},\\"ts\\":1}"}',
      );

      expect(event.type, ChatStreamEventType.toolCall);
      expect(event.toolCall?.id, 'c1');
      expect(event.toolCall?.name, 'search');
      expect(event.toolCall?.argumentsText, contains('x'));
      expect(event.text, isNull);
    });

    test('maps AstrBot tool result plain frames by chain_type', () {
      final event = map(
        '{"type":"plain","chain_type":"tool_call_result",'
        '"data":"{\\"id\\":\\"c1\\",\\"result\\":\\"ok\\",\\"ts\\":2}"}',
      );

      expect(event.type, ChatStreamEventType.toolResult);
      expect(event.toolCall?.id, 'c1');
      expect(event.toolCall?.name, isEmpty);
      expect(event.toolCall?.resultText, 'ok');
      expect(event.toolCall?.status, ToolCallStatus.success);
      expect(event.text, isNull);
    });

    test('keeps answer text and reasoning aggregate from AstrBot complete', () {
      final event = map(
        '{"type":"complete","data":"最终回答","reasoning":"完整思考",'
        '"streaming":true}',
      );

      expect(event.type, ChatStreamEventType.text);
      expect(event.text, '最终回答');
      expect(event.isDelta, isFalse);
      expect(event.reasoning, '完整思考');
      expect(event.reasoningIsDelta, isFalse);
    });

    test('finishes an AstrBot stream on end', () {
      final event = map('{"type":"end","data":"","streaming":false}');
      expect(event.type, ChatStreamEventType.done);
    });

    test('exposes the database id saved for the bot message', () {
      final event = map(
        '{"type":"message_saved","data":{"id":44,'
        '"turn_id":"XHkNFaW8TLSjZIoAau4FqQ"}}',
      );
      expect(event.type, ChatStreamEventType.meta);
      expect(event.savedMessageId, '44');
    });

    test('treats AstrBot HTTP chat JSON error envelopes as errors', () {
      final event = map(
        '{"status":"error","message":"Missing key: session_id or conversation_id"}',
      );
      expect(event.type, ChatStreamEventType.error);
      expect(event.error, contains('session_id'));
      expect(event.text, isNull);
    });
  });
}
