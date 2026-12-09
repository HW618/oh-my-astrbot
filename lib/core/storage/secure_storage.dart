import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Credential storage contract so auth logic can be tested without the
/// platform Keychain/Keystore plugin.
abstract class CredentialStore {
  Future<void> savePassword(String profileId, String password);
  Future<String?> readPassword(String profileId);
  Future<void> deletePassword(String profileId);

  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  );
  Future<String?> readToken(String profileId);
  Future<DateTime?> readTokenExpiry(String profileId);
  Future<void> deleteSession(String profileId);

  Future<void> deleteCredentials(String profileId);
}

/// Secure credential store backed by Android Keystore / iOS Keychain.
class SecureCredentialStorage implements CredentialStore {
  SecureCredentialStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String _passwordSlot(String profileId) =>
      'astrbot_dashboard_password_$profileId';
  static String _tokenSlot(String profileId) =>
      'astrbot_dashboard_token_$profileId';
  static String _expirySlot(String profileId) =>
      'astrbot_dashboard_token_expiry_$profileId';

  /// Pre-JWT releases stored an API key in this slot. It is no longer read,
  /// so remove it whenever credentials are refreshed or cleared.
  static String _legacyApiKeySlot(String profileId) =>
      'astrbot_api_key_$profileId';

  @override
  Future<void> savePassword(String profileId, String password) => Future.wait([
        _storage.write(key: _passwordSlot(profileId), value: password),
        _storage.delete(key: _legacyApiKeySlot(profileId)),
      ]);

  @override
  Future<String?> readPassword(String profileId) =>
      _storage.read(key: _passwordSlot(profileId));

  @override
  Future<void> deletePassword(String profileId) =>
      _storage.delete(key: _passwordSlot(profileId));

  @override
  Future<void> saveSession(
    String profileId,
    String token,
    DateTime expiresAt,
  ) =>
      Future.wait([
        _storage.write(key: _tokenSlot(profileId), value: token),
        _storage.write(
          key: _expirySlot(profileId),
          value: expiresAt.toIso8601String(),
        ),
      ]);

  @override
  Future<String?> readToken(String profileId) =>
      _storage.read(key: _tokenSlot(profileId));

  @override
  Future<DateTime?> readTokenExpiry(String profileId) async {
    final raw = await _storage.read(key: _expirySlot(profileId));
    return raw == null ? null : DateTime.tryParse(raw);
  }

  @override
  Future<void> deleteSession(String profileId) => Future.wait([
        _storage.delete(key: _tokenSlot(profileId)),
        _storage.delete(key: _expirySlot(profileId)),
      ]);

  @override
  Future<void> deleteCredentials(String profileId) => Future.wait([
        deletePassword(profileId),
        deleteSession(profileId),
        _storage.delete(key: _legacyApiKeySlot(profileId)),
      ]);
}
