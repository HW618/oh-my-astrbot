import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

void main() {
  group('SseParser', () {
    test('parses framed events with multi-line data', () async {
      const payload = 'event: message\n'
          'data: {"delta":\n'
          'data: {"content":"hi"}}\n'
          '\n'
          'data: [DONE]\n'
          '\n';
      final events = await SseParser.parse(
        Stream.value(utf8.encode(payload)),
      ).toList();

      expect(events, hasLength(2));
      expect(events.first.event, 'message');
      expect(
        events.first.data,
        '{"delta":\n{"content":"hi"}}',
      );
      expect(events.last.isDone, isTrue);
    });

    test('accepts bare JSON lines without SSE framing', () async {
      final events = await SseParser.parse(
        Stream.value(utf8.encode('{"content":"hello"}\n')),
      ).toList();

      expect(events, hasLength(1));
      expect(events.single.data, '{"content":"hello"}');
    });

    test('ignores comments and retry hints', () async {
      final events = await SseParser.parse(
        Stream.value(
          utf8.encode(': keep-alive\nretry: 3000\ndata: {"ok":true}\n\n'),
        ),
      ).toList();

      expect(events, hasLength(1));
      expect(events.single.data, '{"ok":true}');
    });

    test('reassembles events split across network chunks', () async {
      final events = await SseParser.parse(
        Stream.fromIterable([
          utf8.encode('data: {"content":"he'),
          utf8.encode('llo"}\n'),
          utf8.encode('\n'),
        ]),
      ).toList();

      expect(events, hasLength(1));
      expect(events.single.data, '{"content":"hello"}');
    });
  });
}
