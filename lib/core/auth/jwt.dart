import 'dart:convert';

/// Reads the `exp` claim from a JWT without verifying its signature.
///
/// AstrBot issues HS256 dashboard tokens containing `exp` (seconds since the
/// Unix epoch). The client only uses this to refresh proactively; the server
/// remains the authority on token validity.
DateTime? jwtExpiry(String token) {
  final parts = token.split('.');
  if (parts.length != 3) {
    return null;
  }
  try {
    final normalized = base64Url.normalize(parts[1]);
    final decoded = base64Url.decode(normalized);
    final payload = jsonDecode(utf8.decode(decoded));
    if (payload is! Map) {
      return null;
    }
    final exp = payload['exp'];
    if (exp is! num) {
      return null;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      (exp.toInt() * 1000),
      isUtc: true,
    ).toLocal();
  } catch (_) {
    return null;
  }
}
