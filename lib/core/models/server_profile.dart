import 'package:oh_my_astrbot/core/models/scope.dart';

/// A configured AstrBot server connection profile.
class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    this.grantedScopes = const [],
    this.deniedScopes = const [],
    this.certFingerprint,
    this.configId,
    this.configName,
    this.displayModel,
    this.selectedProviderId,
    this.selectedModelId,
    this.lastConnectedAt,
    this.createdAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final List<String> grantedScopes;
  final List<String> deniedScopes;

  /// SHA-256 fingerprint (AA:BB:...) explicitly trusted by the user for this
  /// instance. Certificate pinning is per-profile; global SSL verification is
  /// never disabled.
  final String? certFingerprint;

  /// The Config Profile currently selected for this instance.
  final String? configId;
  final String? configName;
  final String? displayModel;

  /// Request-level model override sent as `selected_provider` / `selected_model`
  /// on `POST /chat`, matching AstrBot WebChat.
  final String? selectedProviderId;
  final String? selectedModelId;

  final DateTime? lastConnectedAt;
  final DateTime? createdAt;

  String get normalizedBaseUrl {
    var value = baseUrl.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.endsWith('/api/v1')) {
      return value;
    }
    return '$value/api/v1';
  }

  String get host {
    final uri = Uri.tryParse(baseUrl);
    return uri?.host ?? baseUrl;
  }

  bool get isHttps => baseUrl.trim().toLowerCase().startsWith('https://');

  bool hasScope(String scope) => grantedScopes.contains(scope);

  bool get hasChatScope => hasScope('chat');

  bool get hasAdminChatScope => hasScope('chat:admin');

  ScopeDefinition? definitionFor(String scope) {
    for (final definition in kAstrBotScopes) {
      if (definition.id == scope) {
        return definition;
      }
    }
    return null;
  }

  ServerProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? username,
    List<String>? grantedScopes,
    List<String>? deniedScopes,
    String? certFingerprint,
    bool clearCertFingerprint = false,
    String? configId,
    bool clearConfigId = false,
    String? configName,
    String? displayModel,
    String? selectedProviderId,
    String? selectedModelId,
    bool clearSelectedModel = false,
    DateTime? lastConnectedAt,
    DateTime? createdAt,
  }) =>
      ServerProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        username: username ?? this.username,
        grantedScopes: grantedScopes ?? this.grantedScopes,
        deniedScopes: deniedScopes ?? this.deniedScopes,
        certFingerprint: clearCertFingerprint
            ? null
            : (certFingerprint ?? this.certFingerprint),
        configId: clearConfigId ? null : (configId ?? this.configId),
        configName: configName ?? this.configName,
        displayModel: clearSelectedModel
            ? displayModel
            : (displayModel ?? this.displayModel),
        selectedProviderId: clearSelectedModel
            ? null
            : (selectedProviderId ?? this.selectedProviderId),
        selectedModelId: clearSelectedModel
            ? null
            : (selectedModelId ?? this.selectedModelId),
        lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
        createdAt: createdAt ?? this.createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'username': username,
        'grantedScopes': grantedScopes,
        'deniedScopes': deniedScopes,
        'certFingerprint': certFingerprint,
        'configId': configId,
        'configName': configName,
        'displayModel': displayModel,
        'selectedProviderId': selectedProviderId,
        'selectedModelId': selectedModelId,
        'lastConnectedAt': lastConnectedAt?.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
      };

  factory ServerProfile.fromJson(Map<String, dynamic> json) => ServerProfile(
        id: json['id'] as String? ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        name: json['name'] as String? ?? 'AstrBot',
        baseUrl: json['baseUrl'] as String? ?? '',
        username: json['username'] as String? ?? 'admin',
        grantedScopes: _stringList(json['grantedScopes']),
        deniedScopes: _stringList(json['deniedScopes']),
        certFingerprint: json['certFingerprint'] as String?,
        configId: json['configId'] as String?,
        configName: json['configName'] as String?,
        displayModel: json['displayModel'] as String?,
        selectedProviderId: json['selectedProviderId'] as String?,
        selectedModelId: json['selectedModelId'] as String?,
        lastConnectedAt: _parseDate(json['lastConnectedAt']),
        createdAt: _parseDate(json['createdAt']),
      );

  static List<String> _stringList(dynamic value) {
    if (value is List) {
      return value.map((e) => e.toString()).toList();
    }
    return const [];
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}
