import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';

void main() {
  group('ChatHistoryParser', () {
    test('parses session metadata and AstrBot segments', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'session': {
            'id': 's-1',
            'display_name': '周报整理',
            'created_at': '2026-11-01T09:30:00Z',
            'updated_at': '2026-11-02T10:00:00Z',
          },
          'messages': [
            {
              'id': 'm-1',
              'role': 'user',
              'content': [
                {'type': 'plain', 'text': '帮我整理本周进展'},
              ],
              'created_at': '2026-11-01T09:31:00Z',
            },
            {
              'id': 'm-2',
              'role': 'assistant',
              'content': [
                {'type': 'reasoning', 'text': '先回顾提交记录'},
                {'type': 'plain', 'text': '好的。'},
              ],
              'created_at': '2026-11-01T09:32:00Z',
            },
          ],
        },
      );

      expect(parsed.session.id, 's-1');
      expect(parsed.session.title, '周报整理');
      expect(parsed.messages, hasLength(2));
      expect(parsed.messages.first.role, ChatRole.user);
      expect(parsed.messages.first.text, '帮我整理本周进展');
      expect(parsed.messages.last.text, '好的。');
      expect(parsed.messages.last.reasoningText, '先回顾提交记录');
      expect(parsed.session.preview, '好的。');
    });

    test('accepts a bare list wrapped in data and uses fallback id', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'data': {
            'items': [
              {'role': 'user', 'content': 'hello'},
              {'role': 'assistant', 'content': 'world'},
            ],
          },
        },
        fallbackSessionId: 'fallback',
      );

      expect(parsed.session.id, 'fallback');
      expect(
          parsed.messages.map((message) => message.text), ['hello', 'world']);
    });

    test('parses AstrBot history tool_call parts with their result', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'session': {'session_id': 's-9', 'display_name': '工具调用'},
          'history': [
            {
              'id': 'bot-1',
              'content': {
                'type': 'bot',
                'message': [
                  {'type': 'think', 'think': '先搜索再回答。'},
                  {
                    'type': 'tool_call',
                    'tool_calls': [
                      {
                        'id': 'c1',
                        'name': 'search',
                        'args': {'q': 'astrbot'},
                        'result': 'ok',
                        'finished_ts': 2,
                      },
                    ],
                  },
                  {'type': 'plain', 'text': '搜索完成。'},
                ],
                'reasoning': '先搜索再回答。',
              },
            },
          ],
        },
        fallbackSessionId: 's-9',
      );

      final message = parsed.messages.single;
      expect(message.text, '搜索完成。');
      expect(message.reasoningText, '先搜索再回答。');
      expect(message.toolParts, hasLength(1));
      final call = message.toolParts.single.call;
      expect(call.id, 'c1');
      expect(call.name, 'search');
      expect(call.argumentsText, contains('astrbot'));
      expect(call.resultText, 'ok');
      expect(call.status, ToolCallStatus.success);
    });

    test('keeps an unfinished history tool call as running', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'history': [
            {
              'id': 'bot-1',
              'content': {
                'type': 'bot',
                'message': [
                  {
                    'type': 'tool_call',
                    'tool_calls': [
                      {'id': 'c2', 'name': 'weather', 'phase': 'unknown'},
                    ],
                  },
                  {'type': 'plain', 'text': '没有查到。'},
                ],
              },
            },
          ],
        },
        fallbackSessionId: 's-9',
      );

      final call = parsed.messages.single.toolParts.single.call;
      expect(call.id, 'c2');
      expect(call.name, 'weather');
      expect(call.status, ToolCallStatus.running);
    });

    test('drops malformed messages instead of throwing', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'messages': [
            null,
            'not-a-map',
            {'role': 'assistant', 'content': 'ok'},
          ],
        },
        fallbackSessionId: 's',
      );

      expect(parsed.messages, hasLength(1));
      expect(parsed.messages.single.text, 'ok');
    });

    test('keeps an empty assistant reply so a stopped turn can be retried', () {
      final parsed = ChatHistoryParser.parseSession(
        {
          'messages': [
            {'id': 'u1', 'role': 'user', 'content': '请只回复：收到'},
            {'id': 'a1', 'role': 'assistant', 'content': ''},
          ],
        },
        fallbackSessionId: 's-empty',
      );

      expect(parsed.messages, hasLength(2));
      expect(parsed.messages.last.role, ChatRole.assistant);
      expect(parsed.messages.last.id, 'a1');
      expect(parsed.messages.last.text, isEmpty);
    });
  });
}
