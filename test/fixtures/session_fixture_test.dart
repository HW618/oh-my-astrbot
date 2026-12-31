import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';

import '../support/fixture_loader.dart';

void main() {
  test('replays a sanitized session detail fixture', () {
    final body = FixtureLoader().readJson('session_detail.json') as Map;
    final parsed = ChatHistoryParser.parseSession(
      Map<String, dynamic>.from(body),
      fallbackSessionId: 'fallback',
    );

    expect(parsed.session.id, '<session_id>-5');
    expect(parsed.session.title, '<text>');
    expect(parsed.messages, hasLength(2));
    expect(parsed.messages.first.text, '<text>');
    expect(parsed.messages.last.text, '<text>');
    expect(parsed.messages.last.reasoningText, '<reasoning>');
    expect(parsed.messages.last.role, ChatRole.assistant);
  });

  test('reports whether the session still has an active run', () {
    final body = <String, dynamic>{
      'status': 'ok',
      'data': {
        'session': {'session_id': 's1', 'display_name': '测试'},
        'history': [
          {
            'id': 1,
            'content': {
              'type': 'user',
              'message': [
                {'type': 'plain', 'text': '问题'},
              ],
            },
          },
        ],
        'is_running': true,
        'active_runs': [
          {'run_id': 'run-1'},
          'run-2',
        ],
      },
    };

    final parsed = ChatHistoryParser.parseSession(body);

    expect(parsed.isRunning, isTrue);
    expect(parsed.activeRunIds, ['run-1', 'run-2']);
  });

  test('a finished session is not reported as running', () {
    final body = FixtureLoader().readJson('session_detail.json') as Map;
    final parsed = ChatHistoryParser.parseSession(
      Map<String, dynamic>.from(body),
      fallbackSessionId: 'fallback',
    );

    expect(parsed.isRunning, isFalse);
    expect(parsed.activeRunIds, isEmpty);
  });
}
