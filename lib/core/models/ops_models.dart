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
    this.pluginName,
    this.version,
    this.enabled = true,
    this.failed = false,
    this.description,
    this.repo,
    this.author,
    this.rootDirName,
    this.marketPluginId,
    this.installMethod,
    this.updatesEnabled = false,
    this.updateDisabledReason,
    this.installedAt,
    this.logoUrl,
    this.supportPlatforms = const [],
    this.astrbotVersion,
  });

  final String id;
  final String name;
  final String? pluginName;
  final String? version;
  final bool enabled;
  final bool failed;
  final String? description;
  final String? repo;
  final String? author;
  final String? rootDirName;
  final String? marketPluginId;
  final String? installMethod;
  final bool updatesEnabled;
  final String? updateDisabledReason;
  final DateTime? installedAt;
  final String? logoUrl;
  final List<String> supportPlatforms;
  final String? astrbotVersion;

  /// Server-side plugin identifier used by update/uninstall/readme endpoints.
  ///
  /// [name] is the display name, which may be localised, so it must never be
  /// used as an API path segment.
  String get apiHandle {
    final handle = pluginName;
    return handle != null && handle.isNotEmpty ? handle : id;
  }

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

  PluginInfo copyWith({
    bool? enabled,
    bool? failed,
    String? version,
    String? description,
  }) =>
      PluginInfo(
        id: id,
        name: name,
        pluginName: pluginName,
        version: version ?? this.version,
        enabled: enabled ?? this.enabled,
        failed: failed ?? this.failed,
        description: description ?? this.description,
        repo: repo,
        author: author,
        rootDirName: rootDirName,
        marketPluginId: marketPluginId,
        installMethod: installMethod,
        updatesEnabled: updatesEnabled,
        updateDisabledReason: updateDisabledReason,
        installedAt: installedAt,
        logoUrl: logoUrl,
        supportPlatforms: supportPlatforms,
        astrbotVersion: astrbotVersion,
      );
}

class SkillInfo {
  const SkillInfo({
    required this.name,
    this.enabled = true,
    this.description,
    this.source,
    this.sourceId,
    this.resourceName,
    this.resourceKey,
    this.sourceType,
    this.sourceLabel,
    this.pluginName,
    this.pluginDisplayName,
    this.pluginActive = true,
  });

  final String name;
  final bool enabled;
  final String? description;
  final String? source;
  final String? sourceId;
  final String? resourceName;
  final String? resourceKey;
  final String? sourceType;
  final String? sourceLabel;
  final String? pluginName;
  final String? pluginDisplayName;
  final bool pluginActive;

  SkillInfo copyWith({bool? enabled}) => SkillInfo(
        name: name,
        enabled: enabled ?? this.enabled,
        description: description,
        source: source,
        sourceId: sourceId,
        resourceName: resourceName,
        resourceKey: resourceKey,
        sourceType: sourceType,
        sourceLabel: sourceLabel,
        pluginName: pluginName,
        pluginDisplayName: pluginDisplayName,
        pluginActive: pluginActive,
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

/// Joins `/bots/stats` platform rows onto the bot list from `/bots`.
///
/// `/bots` stores adapter configuration without a live status, while
/// `/bots/stats` reports a `status` per platform id. Bots without a matching
/// platform row keep their previous online value.
List<BotInfo> applyPlatformStatus(
  List<BotInfo> bots,
  Map<String, dynamic> stats,
) {
  final platforms = stats['platforms'];
  if (platforms is! List) {
    return bots;
  }
  final running = <String>{};
  for (final platform in platforms) {
    if (platform is! Map) {
      continue;
    }
    final status = platform['status']?.toString().toLowerCase();
    if (status != 'running' && status != 'online') {
      continue;
    }
    final id = (platform['id'] ?? platform['platform_id'] ?? '').toString();
    if (id.isNotEmpty) {
      running.add(id);
    }
  }
  if (running.isEmpty) {
    return bots;
  }
  return [
    for (final bot in bots) bot.copyWith(online: running.contains(bot.id)),
  ];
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
