/// Represents a configured AstrBot server connection profile.
class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    this.grantedScopes = const [],
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final List<String> grantedScopes;

  bool hasScope(String scope) => grantedScopes.contains(scope);
}
