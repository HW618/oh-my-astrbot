import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/network/chat_stream_event.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

import '../support/fixture_loader.dart';

void main() {
  test('replays a sanitized SSE fixture through the parser and mapper',
      () async {
    final bytes = Uint8List.fromList(
      FixtureLoader().readBytes('chat_stream.sse'),
    );
    final events = await SseParser.parse(Stream.value(bytes))
        .map(ChatStreamEventMapper.fromSse)
        .toList();

    expect(events, hasLength(5));
    expect(events[0].type, ChatStreamEventType.text);
    expect(events[0].text, 'Fixture ');
    expect(events[1].type, ChatStreamEventType.reasoning);
    expect(events[1].reasoning, 'Fixture reasoning');
    expect(events[2].type, ChatStreamEventType.toolCall);
    expect(events[2].toolCall?.name, 'search');
    expect(events[3].type, ChatStreamEventType.text);
    expect(events[3].text, 'Fixture answer');
    expect(events[3].isDelta, isFalse);
    expect(events[4].type, ChatStreamEventType.done);
  });
}
