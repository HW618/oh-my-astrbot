class ApiException implements Exception {
  ApiException({
    required this.message,
    this.statusCode,
    this.scope,
    this.isNetworkError = false,
    this.isTlsError = false,
    this.fingerprint,
    this.host,
  });

  final String message;
  final int? statusCode;
  final String? scope;
  final bool isNetworkError;
  final bool isTlsError;
  final String? fingerprint;
  final String? host;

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
        message: message ?? 'API Key 无效或已过期，请重新生成后填写。',
        statusCode: status,
      );
    }
    if (status == 403) {
      final scope = _extractScope(body);
      return ApiException(
        message: message ?? '当前 API Key 缺少所需权限（Scope）。',
        statusCode: status,
        scope: scope,
      );
    }
    return ApiException(
      message: message ?? '请求失败${status != null ? '（HTTP $status）' : ''}',
      statusCode: status,
    );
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
