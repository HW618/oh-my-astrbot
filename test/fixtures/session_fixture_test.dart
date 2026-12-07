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

    expect(parsed.session.id, 'session-fixture-1');
    expect(parsed.session.title, 'Fixture session');
    expect(parsed.messages, hasLength(2));
    expect(parsed.messages.first.text, 'Hello fixture');
    expect(parsed.messages.last.text, 'Fixture answer');
    expect(parsed.messages.last.reasoningText, 'Fixture reasoning');
    expect(parsed.messages.last.role, ChatRole.assistant);
  });
}
