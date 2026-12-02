class BotInfo {
  const BotInfo({
    required this.id,
    required this.name,
    this.platform,
    this.enabled = true,
    this.online = false,
    this.messageCount,
    this.lastOnlineText,
  });

  final String id;
  final String name;
  final String? platform;
  final bool enabled;
  final bool online;
  final int? messageCount;
  final String? lastOnlineText;

  String get subtitle {
    final parts = <String>[];
    if (platform != null && platform!.isNotEmpty) {
      parts.add(platform!);
    }
    if (messageCount != null) {
      parts.add('${messageCount!} 条 / 今日');
    }
    if (!online && lastOnlineText != null) {
      parts.add('上次在线 $lastOnlineText');
    }
    return parts.join(' · ');
  }

  BotInfo copyWith({bool? enabled, bool? online}) => BotInfo(
        id: id,
        name: name,
        platform: platform,
        enabled: enabled ?? this.enabled,
        online: online ?? this.online,
        messageCount: messageCount,
        lastOnlineText: lastOnlineText,
      );
}

class McpServerInfo {
  const McpServerInfo({
    required this.name,
    this.enabled = true,
    this.online = false,
    this.toolCount,
    this.statusText,
    this.averageResponse,
    this.lastError,
  });

  final String name;
  final bool enabled;
  final bool online;
  final int? toolCount;
  final String? statusText;
  final String? averageResponse;
  final String? lastError;

  String get subtitle {
    final parts = <String>[];
    if (toolCount != null) {
      parts.add('$toolCount 个工具');
    }
    if (averageResponse != null) {
      parts.add('$averageResponse 平均响应');
    }
    if (lastError != null) {
      parts.add(lastError!);
    }
    return parts.isEmpty ? (statusText ?? 'MCP Server') : parts.join(' · ');
  }

  McpServerInfo copyWith({bool? enabled, bool? online}) => McpServerInfo(
        name: name,
        enabled: enabled ?? this.enabled,
        online: online ?? this.online,
        toolCount: toolCount,
        statusText: statusText,
        averageResponse: averageResponse,
        lastError: lastError,
      );
}

class PluginInfo {
  const PluginInfo({
    required this.id,
    required this.name,
    this.version,
    this.enabled = true,
    this.failed = false,
    this.description,
  });

  final String id;
  final String name;
  final String? version;
  final bool enabled;
  final bool failed;
  final String? description;

  String get subtitle {
    final parts = <String>[];
    if (version != null && version!.isNotEmpty) {
      parts.add('v$version');
    }
    if (description != null && description!.isNotEmpty) {
      parts.add(description!);
    }
    if (failed) {
      parts.add('加载失败');
    }
    return parts.isEmpty ? 'AstrBot 插件' : parts.join(' · ');
  }

  PluginInfo copyWith({bool? enabled}) => PluginInfo(
        id: id,
        name: name,
        version: version,
        enabled: enabled ?? this.enabled,
        failed: failed,
        description: description,
      );
}

class SkillInfo {
  const SkillInfo({
    required this.name,
    this.enabled = true,
    this.description,
  });

  final String name;
  final bool enabled;
  final String? description;

  SkillInfo copyWith({bool? enabled}) => SkillInfo(
        name: name,
        enabled: enabled ?? this.enabled,
        description: description,
      );
}

class ImBotInfo {
  const ImBotInfo({
    required this.id,
    required this.name,
    this.platform,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String? platform;
  final bool enabled;

  String get subtitle {
    if (platform != null && platform!.isNotEmpty) {
      return platform!;
    }
    return 'IM Bot';
  }
}

class OpsSnapshot {
  const OpsSnapshot({
    this.bots = const [],
    this.mcpServers = const [],
    this.plugins = const [],
    this.skills = const [],
    this.imBots = const [],
    this.uptimeText,
    this.lastRestartText,
    this.todayMessages,
    this.activeSessions,
    this.toolCalls,
    this.errors,
    this.warnings = const [],
  });

  final List<BotInfo> bots;
  final List<McpServerInfo> mcpServers;
  final List<PluginInfo> plugins;
  final List<SkillInfo> skills;
  final List<ImBotInfo> imBots;
  final String? uptimeText;
  final String? lastRestartText;
  final int? todayMessages;
  final int? activeSessions;
  final int? toolCalls;
  final int? errors;
  final List<String> warnings;

  int get onlineMcpCount => mcpServers.where((s) => s.online).length;
  int get enabledPluginCount => plugins.where((p) => p.enabled).length;
  int get failedPluginCount => plugins.where((p) => p.failed).length;
  int get onlineBotCount => bots.where((b) => b.online).length;

  OpsSnapshot copyWith({
    List<BotInfo>? bots,
    List<McpServerInfo>? mcpServers,
    List<PluginInfo>? plugins,
    List<SkillInfo>? skills,
    List<ImBotInfo>? imBots,
    List<String>? warnings,
  }) =>
      OpsSnapshot(
        bots: bots ?? this.bots,
        mcpServers: mcpServers ?? this.mcpServers,
        plugins: plugins ?? this.plugins,
        skills: skills ?? this.skills,
        imBots: imBots ?? this.imBots,
        uptimeText: uptimeText,
        lastRestartText: lastRestartText,
        todayMessages: todayMessages,
        activeSessions: activeSessions,
        toolCalls: toolCalls,
        errors: errors,
        warnings: warnings ?? this.warnings,
      );
}
