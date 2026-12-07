/// Authentication primitives shared by the login flow and the API client.
class AuthSession {
  const AuthSession({
    required this.token,
    required this.username,
    required this.expiresAt,
    this.changePasswordHint = false,
    this.passwordUpgradeRequired = false,
  });

  /// Dashboard JWT returned by `POST /api/v1/auth/login`.
  final String token;

  /// Dashboard username that owns the session.
  final String username;

  /// Parsed `exp` claim; AstrBot issues seven-day tokens.
  final DateTime expiresAt;

  /// The server asks the user to change the default/admin password.
  final bool changePasswordHint;

  /// The stored password hash predates AstrBot's current storage format.
  final bool passwordUpgradeRequired;

  /// Treats a token as expired shortly before its real deadline so a request
  /// never races the server's `exp` check.
  bool isExpired({
    DateTime? now,
    Duration skew = const Duration(minutes: 5),
  }) {
    final at = now ?? DateTime.now();
    return !at.isBefore(expiresAt.subtract(skew));
  }
}

/// Raised when the dashboard login flow cannot produce a usable session.
class AuthException implements Exception {
  const AuthException(
    this.message, {
    this.statusCode,
    this.totpRequired = false,
    this.requiresLogin = false,
    this.isNetworkError = false,
    this.isTlsError = false,
  });

  final String message;
  final int? statusCode;

  /// The account has TOTP enabled and needs a six-digit code.
  final bool totpRequired;

  /// No stored password, or the server rejected it; the user must re-enter it.
  final bool requiresLogin;

  final bool isNetworkError;
  final bool isTlsError;

  @override
  String toString() => message;
}

/// Supplies a dashboard JWT to [AstrBotApiClient].
abstract class AccessTokenProvider {
  /// Returns a valid bearer token, refreshing it when necessary.
  ///
  /// When [forceRefresh] is true the cached token is ignored and a new login
  /// is attempted.
  Future<String> accessToken({bool forceRefresh = false});
}
