import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/auth/jwt.dart';

String _token(Map<String, dynamic> payload) {
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${encode({
        'alg': 'HS256',
        'typ': 'JWT'
      })}.${encode(payload)}.signature';
}

void main() {
  group('jwtExpiry', () {
    test('reads exp from a JWT payload', () {
      final expiresAt = DateTime.utc(2026, 12, 9, 8, 30);
      final token = _token({
        'username': 'admin',
        'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
      });

      expect(jwtExpiry(token), expiresAt.toLocal());
    });

    test('returns null when the token has no exp claim', () {
      expect(jwtExpiry(_token({'username': 'admin'})), isNull);
    });

    test('returns null for malformed tokens', () {
      expect(jwtExpiry('not-a-jwt'), isNull);
      expect(jwtExpiry('a.b'), isNull);
      expect(jwtExpiry(''), isNull);
    });
  });
}
