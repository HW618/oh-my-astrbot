/// The API scopes exposed by AstrBot OpenAPI v1.
///
/// Each scope maps to a representative probe endpoint. A 403 response means the
/// API key is missing the scope; a successful response means it is granted.
class ScopeDefinition {
  const ScopeDefinition({
    required this.id,
    required this.label,
    required this.probePath,
    required this.description,
    this.writable = false,
  });

  final String id;
  final String label;
  final String probePath;
  final String description;
  final bool writable;
}

const List<ScopeDefinition> kAstrBotScopes = [
  ScopeDefinition(
    id: 'chat',
    label: '对话',
    probePath: '/chat/configs',
    description: '发送消息、SSE 续流、会话管理',
  ),
  ScopeDefinition(
    id: 'chat:admin',
    label: '管理员对话',
    probePath: '/chat/sessions',
    description: '以管理员 username 发起对话时必须勾选',
  ),
  ScopeDefinition(
    id: 'file',
    label: '文件',
    probePath: '/file',
    description: '上传与读取图片、文档附件',
  ),
  ScopeDefinition(
    id: 'config',
    label: '配置',
    probePath: '/config-profiles',
    description: '切换 Config Profile 组合',
  ),
  ScopeDefinition(
    id: 'persona',
    label: '人格',
    probePath: '/personas',
    description: '读取与应用 Persona 人格',
  ),
  ScopeDefinition(
    id: 'provider',
    label: '模型',
    probePath: '/providers',
    description: '读取 Provider 与模型列表',
  ),
  ScopeDefinition(
    id: 'data',
    label: '会话规则',
    probePath: '/sessions/overrides',
    description: '会话级规则与人格覆盖',
  ),
  ScopeDefinition(
    id: 'bot',
    label: 'Bot',
    probePath: '/bots',
    description: 'Bot 状态、启停与连通测试',
    writable: true,
  ),
  ScopeDefinition(
    id: 'mcp',
    label: 'MCP',
    probePath: '/mcp/servers',
    description: 'MCP Server 状态、启停与测试',
    writable: true,
  ),
  ScopeDefinition(
    id: 'plugin',
    label: '插件',
    probePath: '/plugins',
    description: '插件状态、启停与重载',
    writable: true,
  ),
  ScopeDefinition(
    id: 'skill',
    label: 'Skill',
    probePath: '/skills',
    description: 'Skill 列表与启停',
    writable: true,
  ),
  ScopeDefinition(
    id: 'im',
    label: 'IM 消息',
    probePath: '/im/bots',
    description: '主动向 IM 用户发送消息',
    writable: true,
  ),
];

enum ScopeState { granted, denied, unknown }

class ScopeStatus {
  const ScopeStatus({
    required this.definition,
    required this.state,
    this.detail,
  });

  final ScopeDefinition definition;
  final ScopeState state;
  final String? detail;

  bool get granted => state == ScopeState.granted;
  bool get denied => state == ScopeState.denied;
}

class ScopeCheckResult {
  const ScopeCheckResult({
    required this.statuses,
    required this.reachable,
    this.fingerprint,
    this.host,
    this.message,
    this.requiresTrust = false,
  });

  final List<ScopeStatus> statuses;
  final bool reachable;
  final String? fingerprint;
  final String? host;
  final String? message;
  final bool requiresTrust;

  List<ScopeStatus> get granted =>
      statuses.where((s) => s.state == ScopeState.granted).toList();
  List<ScopeStatus> get denied =>
      statuses.where((s) => s.state == ScopeState.denied).toList();

  int get grantedCount => granted.length;
  int get deniedCount => denied.length;

  ScopeCheckResult copyWith({
    List<ScopeStatus>? statuses,
    bool? reachable,
    String? fingerprint,
    String? host,
    String? message,
    bool? requiresTrust,
  }) =>
      ScopeCheckResult(
        statuses: statuses ?? this.statuses,
        reachable: reachable ?? this.reachable,
        fingerprint: fingerprint ?? this.fingerprint,
        host: host ?? this.host,
        message: message ?? this.message,
        requiresTrust: requiresTrust ?? this.requiresTrust,
      );
}
