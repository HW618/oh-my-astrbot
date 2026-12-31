import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_astrbot/app/providers.dart';
import 'package:oh_my_astrbot/core/models/ops_models.dart';
import 'package:oh_my_astrbot/core/network/api_exception.dart';

class OpsState {
  const OpsState({
    this.snapshot = const OpsSnapshot(),
    this.loading = false,
    this.error,
    this.warnings = const [],
    this.busy = const {},
    this.lastUpdated,
    this.loadedProfileId,
  });

  final OpsSnapshot snapshot;
  final bool loading;
  final String? error;
  final List<String> warnings;
  final Set<String> busy;
  final DateTime? lastUpdated;
  final String? loadedProfileId;

  bool isBusy(String id) => busy.contains(id);

  OpsState copyWith({
    OpsSnapshot? snapshot,
    bool? loading,
    String? error,
    bool clearError = false,
    List<String>? warnings,
    Set<String>? busy,
    DateTime? lastUpdated,
    String? loadedProfileId,
    bool clearLoadedProfileId = false,
  }) =>
      OpsState(
        snapshot: snapshot ?? this.snapshot,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        warnings: warnings ?? this.warnings,
        busy: busy ?? this.busy,
        lastUpdated: lastUpdated ?? this.lastUpdated,
        loadedProfileId: clearLoadedProfileId
            ? null
            : (loadedProfileId ?? this.loadedProfileId),
      );
}

class OpsController extends StateNotifier<OpsState> {
  OpsController(this._ref) : super(const OpsState());

  final Ref _ref;
  bool _loading = false;
  String? _loadingProfileId;

  Future<void> ensurePluginsLoaded() async {
    final profileId = _ref.read(activeProfileProvider)?.id;
    if (profileId == null) {
      return;
    }
    if (state.loadedProfileId != profileId) {
      state = const OpsState();
    }
    if (state.loadedProfileId == profileId &&
        state.snapshot.plugins.isNotEmpty) {
      return;
    }
    await load(silent: state.snapshot.plugins.isNotEmpty);
  }

  Future<void> load({bool silent = false}) async {
    final profileId = _ref.read(activeProfileProvider)?.id;
    if (_loading && _loadingProfileId == profileId) {
      return;
    }
    if (state.loadedProfileId != null && state.loadedProfileId != profileId) {
      state = const OpsState();
    }
    _loading = true;
    _loadingProfileId = profileId;
    state = state.copyWith(loading: !silent, clearError: true);
    final client = await _ref.read(apiClientProvider.future);
    if (!mounted || _ref.read(activeProfileProvider)?.id != profileId) {
      if (_loadingProfileId == profileId) {
        _loading = false;
        _loadingProfileId = null;
      }
      return;
    }
    if (client == null) {
      _loading = false;
      _loadingProfileId = null;
      state = state.copyWith(
        loading: false,
        error: '尚未配置可用的 AstrBot 实例。',
      );
      return;
    }

    final warnings = <String>[];

    final botsFuture = _guard(client.fetchBots(), 'Bot', warnings);
    final mcpFuture = _guard(client.fetchMcpServers(), 'MCP', warnings);
    final pluginsFuture = _guard(client.fetchPlugins(), '插件', warnings);
    final skillsFuture = _guard(client.fetchSkills(), 'Skill', warnings);
    final imFuture = _guard(client.fetchImBots(), 'IM', warnings);
    final statsFuture = _guard(client.fetchBotStats(), '运行统计', warnings);

    final bots = await botsFuture;
    final mcp = await mcpFuture;
    final plugins = await pluginsFuture;
    final skills = await skillsFuture;
    final imBots = await imFuture;
    final stats = await statsFuture;

    if (_loadingProfileId == profileId) {
      _loading = false;
      _loadingProfileId = null;
    }
    if (!mounted || _ref.read(activeProfileProvider)?.id != profileId) {
      return;
    }
    final summary = stats?['summary'] is Map
        ? Map<String, dynamic>.from(stats!['summary'] as Map)
        : (stats ?? const <String, dynamic>{});
    final snapshot = OpsSnapshot(
      bots: applyPlatformStatus(bots ?? const [], stats ?? const {}),
      mcpServers: mcp ?? const [],
      plugins: plugins ?? const [],
      skills: skills ?? const [],
      imBots: imBots ?? const [],
      uptimeText: _string(stats, const ['uptime', 'uptime_text', 'runtime']),
      lastRestartText: _string(
          stats, const ['last_restart', 'last_restart_at', 'started_at']),
      todayMessages: _int(
        summary,
        const ['today_messages', 'messages_today', 'total_messages'],
      ),
      activeSessions:
          _int(summary, const ['active_sessions', 'sessions']),
      toolCalls: _int(summary, const ['tool_calls', 'total_tool_calls']),
      errors: _int(
        summary,
        const ['total_errors', 'errors', 'error_count', 'failed_plugins'],
      ),
      warnings: warnings,
    );
    state = OpsState(
      snapshot: snapshot,
      loading: false,
      error: warnings.isNotEmpty && bots == null && mcp == null
          ? warnings.first
          : null,
      warnings: warnings,
      lastUpdated: DateTime.now(),
      busy: state.busy,
      loadedProfileId: profileId,
    );
  }

  Future<T?> _guard<T>(
    Future<T> future,
    String label,
    List<String> warnings,
  ) async {
    try {
      return await future;
    } on ApiException catch (error) {
      warnings.add('$label：${error.message}');
    } catch (error) {
      warnings.add('$label：$error');
    }
    return null;
  }

  Future<void> toggleBot(BotInfo bot, bool enabled) async {
    await _act(bot.id, () async {
      final client = await _ref.read(apiClientProvider.future);
      if (client == null) {
        return;
      }
      await client.setBotEnabled(bot.id, enabled);
      state = state.copyWith(
        snapshot: state.snapshot.copyWith(
          bots: [
            for (final item in state.snapshot.bots)
              item.id == bot.id ? item.copyWith(enabled: enabled) : item,
          ],
        ),
      );
    });
  }

  Future<void> testBot(BotInfo bot) async {
    await _act(bot.id, () async {
      final client = await _ref.read(apiClientProvider.future);
      await client?.testBot(bot.id);
    });
  }

  Future<void> toggleMcp(McpServerInfo server, bool enabled) async {
    await _act('mcp-${server.name}', () async {
      final client = await _ref.read(apiClientProvider.future);
      if (client == null) {
        return;
      }
      await client.setMcpEnabled(server.name, enabled);
      state = state.copyWith(
        snapshot: state.snapshot.copyWith(
          mcpServers: [
            for (final item in state.snapshot.mcpServers)
              item.name == server.name ? item.copyWith(enabled: enabled) : item,
          ],
        ),
      );
    });
  }

  Future<void> testMcp(McpServerInfo server) async {
    await _act('mcp-${server.name}', () async {
      final client = await _ref.read(apiClientProvider.future);
      await client?.testMcp(server.name);
    });
  }

  Future<void> togglePlugin(PluginInfo plugin, bool enabled) async {
    await _act('plugin-${plugin.id}', () async {
      final client = await _ref.read(apiClientProvider.future);
      if (client == null) {
        return;
      }
      await client.setPluginEnabled(plugin.id, enabled);
      state = state.copyWith(
        snapshot: state.snapshot.copyWith(
          plugins: [
            for (final item in state.snapshot.plugins)
              item.id == plugin.id ? item.copyWith(enabled: enabled) : item,
          ],
        ),
      );
    });
  }

  Future<void> reloadPlugin(PluginInfo plugin) async {
    await _act('plugin-${plugin.id}', () async {
      final client = await _ref.read(apiClientProvider.future);
      await client?.reloadPlugin(plugin.id);
    });
  }

  Future<void> toggleSkill(SkillInfo skill, bool enabled) async {
    await _act('skill-${skill.name}', () async {
      final client = await _ref.read(apiClientProvider.future);
      if (client == null) {
        return;
      }
      await client.setSkillEnabled(skill.name, enabled);
      state = state.copyWith(
        snapshot: state.snapshot.copyWith(
          skills: [
            for (final item in state.snapshot.skills)
              item.name == skill.name ? item.copyWith(enabled: enabled) : item,
          ],
        ),
      );
    });
  }

  Future<void> sendImMessage({
    required String umo,
    required String message,
  }) async {
    await _act('im-send', () async {
      final client = await _ref.read(apiClientProvider.future);
      if (client == null) {
        throw ApiException(message: '尚未配置可用实例。');
      }
      await client.sendImMessage(umo: umo, message: message);
    });
  }

  Future<void> _act(String id, Future<void> Function() action) async {
    if (state.busy.contains(id)) {
      return;
    }
    state = state.copyWith(busy: {...state.busy, id}, clearError: true);
    try {
      await action();
    } on ApiException catch (error) {
      state = state.copyWith(error: error.message);
    } catch (error) {
      state = state.copyWith(error: error.toString());
    } finally {
      if (mounted) {
        state = state.copyWith(busy: {...state.busy}..remove(id));
      }
    }
  }

  void clearError() => state = state.copyWith(clearError: true);

  static String? _string(Map<String, dynamic>? map, List<String> keys) {
    if (map == null) {
      return null;
    }
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) {
        return value;
      }
      if (value is num) {
        return value.toString();
      }
    }
    return null;
  }

  static int? _int(Map<String, dynamic>? map, List<String> keys) {
    if (map == null) {
      return null;
    }
    for (final key in keys) {
      final value = map[key];
      if (value is num) {
        return value.toInt();
      }
      if (value is String) {
        return int.tryParse(value);
      }
    }
    return null;
  }
}

final opsControllerProvider =
    StateNotifierProvider<OpsController, OpsState>((ref) {
  return OpsController(ref);
});
