import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure credential store backed by Android Keystore / iOS Keychain.
class SecureCredentialStorage {
  SecureCredentialStorage({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String _apiKeySlot(String profileId) => 'astrbot_api_key_$profileId';

  Future<void> saveApiKey(String profileId, String apiKey) =>
      _storage.write(key: _apiKeySlot(profileId), value: apiKey);

  Future<String?> readApiKey(String profileId) =>
      _storage.read(key: _apiKeySlot(profileId));

  Future<void> deleteApiKey(String profileId) =>
      _storage.delete(key: _apiKeySlot(profileId));
}
