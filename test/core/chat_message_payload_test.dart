import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/api_client.dart';

void main() {
  group('AstrBotApiClient.buildChatMessagePayload', () {
    test('keeps a plain string when there are no attachments', () {
      final payload = AstrBotApiClient.buildChatMessagePayload('你好', const []);
      expect(payload, '你好');
    });

    test('embeds images as message parts', () {
      const attachment = AttachmentRef(
        id: 'att-1',
        name: 'photo.png',
        mimeType: 'image/png',
      );

      final payload = AstrBotApiClient.buildChatMessagePayload(
        '描述这张图',
        const [attachment],
      ) as List<Map<String, dynamic>>;

      expect(payload, hasLength(2));
      expect(payload.first, {'type': 'plain', 'text': '描述这张图'});
      expect(payload.last, {
        'type': 'image',
        'attachment_id': 'att-1',
        'filename': 'photo.png',
      });
    });

    test('embeds non-image files as file parts', () {
      const attachment = AttachmentRef(
        id: 'att-2',
        name: 'notes.pdf',
        mimeType: 'application/pdf',
      );

      final payload = AstrBotApiClient.buildChatMessagePayload(
        '',
        const [attachment],
      ) as List<Map<String, dynamic>>;

      expect(payload, hasLength(1));
      expect(payload.single['type'], 'file');
      expect(payload.single['attachment_id'], 'att-2');
    });
  });

  group('AstrBotApiClient.errorMessageFromPayload', () {
    test('detects business errors returned with HTTP 200', () {
      expect(
        AstrBotApiClient.errorMessageFromPayload({
          'status': 'error',
          'message': 'Permission denied',
        }),
        'Permission denied',
      );
    });

    test('ignores successful envelopes', () {
      expect(
        AstrBotApiClient.errorMessageFromPayload({
          'status': 'ok',
          'message': null,
          'data': {'sessions': []},
        }),
        isNull,
      );
    });
  });
}
