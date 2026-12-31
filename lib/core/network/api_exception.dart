import 'dart:convert';

class ApiException implements Exception {
  ApiException({
    required this.message,
    this.statusCode,
    this.scope,
    this.isNetworkError = false,
    this.isTlsError = false,
    this.fingerprint,
    this.host,
    this.totpRequired = false,
  });

  final String message;
  final int? statusCode;
  final String? scope;
  final bool isNetworkError;
  final bool isTlsError;
  final String? fingerprint;
  final String? host;
  final bool totpRequired;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isScopeError =>
      isForbidden && message.toLowerCase().contains('scope');

  @override
  String toString() => message;

  factory ApiException.fromStatus(int? status, dynamic body) {
    final message = extractMessage(body);
    if (status == 401) {
      return ApiException(
        message: totpRequiredFromBody(body)
            ? (message ?? '该操作需要 TOTP 验证码。')
            : (message ?? '登录已失效，请重新输入面板密码。'),
        statusCode: status,
        totpRequired: totpRequiredFromBody(body),
      );
    }
    if (status == 403) {
      final scope = _extractScope(body);
      return ApiException(
        message: message ?? '当前登录态权限不足。',
        statusCode: status,
        scope: scope,
      );
    }
    if (status == 524 || status == 522 || status == 504) {
      return ApiException(
        message: message ?? '实例响应超时，请稍后重试。',
        statusCode: status,
        isNetworkError: true,
      );
    }
    return ApiException(
      message: message ?? '请求失败${status != null ? '（HTTP $status）' : ''}',
      statusCode: status,
    );
  }

  static bool totpRequiredFromBody(dynamic body) {
    final data = parseEnvelopeData(body);
    return data?['totp_required'] == true;
  }

  /// Parses String / Map / nested `data` envelopes the same way as
  /// [AstrBotAuthService.dataMap].
  static Map<String, dynamic>? parseEnvelopeData(dynamic body) {
    dynamic current = body;
    if (current is String) {
      try {
        current = jsonDecode(current);
      } catch (_) {
        return null;
      }
    }
    if (current is! Map) {
      return null;
    }
    final map = Map<String, dynamic>.from(current);
    final data = map['data'];
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return map;
  }

  static String? extractMessage(dynamic body) {
    if (body == null) {
      return null;
    }
    if (body is String) {
      return body.trim().isEmpty ? null : body.trim();
    }
    if (body is Map) {
      for (final key in const [
        'message',
        'detail',
        'error',
        'msg',
        'error_message',
      ]) {
        final value = body[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
        if (value is Map) {
          final nested = extractMessage(value);
          if (nested != null) {
            return nested;
          }
        }
        if (value is List && value.isNotEmpty) {
          final first = value.first;
          if (first is String) {
            return first;
          }
          if (first is Map) {
            final nested = extractMessage(first);
            if (nested != null) {
              return nested;
            }
          }
        }
      }
      final data = body['data'];
      if (data != null && !identical(data, body)) {
        return extractMessage(data);
      }
    }
    return null;
  }

  static String? _extractScope(dynamic body) {
    if (body is Map) {
      for (final key in const ['scope', 'required_scope', 'missing_scope']) {
        final value = body[key];
        if (value is String && value.isNotEmpty) {
          return value;
        }
      }
      final data = body['data'];
      if (data is Map) {
        return _extractScope(data);
      }
    }
    return null;
  }
}
