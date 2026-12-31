import 'package:oh_my_astrbot/core/models/chat_models.dart';

class ParsedSession {
  const ParsedSession({
    required this.session,
    required this.messages,
    this.isRunning = false,
    this.activeRunIds = const [],
  });

  final ChatSession session;
  final List<ChatMessage> messages;

  /// Whether the server still has a generation running for this session.
  final bool isRunning;

  /// Run identifiers the server reports as active, used to resume or wait for
  /// the saved answer after the client lost its stream.
  final List<String> activeRunIds;
}

/// Tolerant parser for AstrBot session history payloads.
///
/// The OpenAPI schema does not pin a response model, so this parser accepts the
/// common OpenAI / AstrBot segment shapes and degrades gracefully.
class ChatHistoryParser {
  static final RegExp _whitespacePattern = RegExp(r'\s+');
  static final RegExp _markdownLinkPattern = RegExp(r'\[([^\]]+)\]\([^)]+\)');
  static final RegExp _blockquotePattern = RegExp(r'(^|\n)\s{0,3}>\s?');
  static final RegExp _hrLinePattern = RegExp(r'(^|\n)\s*-{3,}\s*(?=\n|$)');
  static final RegExp _emphasisCharsPattern = RegExp(r'[#*_`~]+');
  static final RegExp _listBulletPattern = RegExp(r'(^|\s)[-*+]\s+');
  static final RegExp _inlineHrPattern = RegExp(r'(^|\s)-{3,}(?=\s|$)');
  static const int _maxPreviewCacheEntries = 128;
  static final Map<String, String> _previewCache = {};

  static Map<String, dynamic> _asMap(Map raw) =>
      raw is Map<String, dynamic> ? raw : Map<String, dynamic>.from(raw);

  static ParsedSession parseSession(
    Map<String, dynamic> body, {
    String? fallbackSessionId,
  }) {
    final map = _unwrapMap(body);
    final sessionMap = _findMap(map, const ['session', 'conversation']) ?? map;

    final id = (sessionMap['id'] ??
            sessionMap['session_id'] ??
            sessionMap['conversation_id'] ??
            fallbackSessionId ??
            '')
        .toString();

    final title = (sessionMap['display_name'] ??
            sessionMap['title'] ??
            sessionMap['name'] ??
            sessionMap['summary'] ??
            '')
        .toString();

    final updatedAt = _date(sessionMap['updated_at'] ??
        sessionMap['updatedAt'] ??
        sessionMap['last_message_at'] ??
        sessionMap['created_at']);
    final createdAt =
        _date(sessionMap['created_at'] ?? sessionMap['createdAt']);

    final rawMessages = _findList(map, const [
      'messages',
      'history',
      'items',
      'data',
    ]);

    final messages = <ChatMessage>[];
    for (var index = 0; index < rawMessages.length; index++) {
      final raw = rawMessages[index];
      if (raw is Map) {
        final parsed = parseMessage(
          _asMap(raw),
          fallbackId: '$id-msg-$index',
          fallbackSessionId: id,
        );
        if (parsed != null) {
          messages.add(parsed);
        }
      }
    }
    messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final preview = _previewFromMessages(messages);
    final resolvedTitle =
        title.trim().isEmpty ? _titleFromMessages(messages) : title.trim();

    final isRunning = _bool(
          map['is_running'] ??
              map['isRunning'] ??
              sessionMap['is_running'] ??
              sessionMap['isRunning'],
        ) ??
        false;
    final activeRunIds = _runIds(
      map['active_runs'] ??
          map['activeRuns'] ??
          sessionMap['active_runs'] ??
          sessionMap['activeRuns'],
    );

    final session = ChatSession(
      id: id,
      title: resolvedTitle,
      preview: preview.length > 80 ? '${preview.substring(0, 80)}…' : preview,
      modelName: (sessionMap['model'] ?? sessionMap['model_name'])?.toString(),
      updatedAt: updatedAt ?? DateTime.now(),
      createdAt: createdAt,
      messageCount: messages.length,
    );

    return ParsedSession(
      session: session,
      messages: messages,
      isRunning: isRunning,
      activeRunIds: activeRunIds,
    );
  }

  static ChatMessage? parseMessage(
    Map<String, dynamic> raw, {
    required String fallbackId,
    String? fallbackSessionId,
  }) {
    final content = raw['content'] ?? raw['message'];
    final contentType =
        content is Map ? content['type']?.toString().toLowerCase() : null;
    final roleText =
        (raw['role'] ?? raw['sender'] ?? raw['author'] ?? contentType ?? '')
            .toString()
            .toLowerCase();
    final role = switch (roleText) {
      'user' || 'human' => ChatRole.user,
      'system' => ChatRole.system,
      'tool' => ChatRole.tool,
      _ => ChatRole.assistant,
    };

    final parts = <MessagePart>[];

    final rawParts = raw['parts'];
    if (rawParts is List) {
      for (final part in rawParts) {
        parts.addAll(_parseContentParts(part));
      }
    }

    if (content is Map && content['message'] is List) {
      for (final part in content['message'] as List) {
        parts.addAll(_parseContentParts(part));
      }
      final contentReasoning = content['reasoning'];
      if (contentReasoning is String && contentReasoning.trim().isNotEmpty) {
        parts.removeWhere((part) => part is ReasoningPart);
        parts.insert(0, ReasoningPart(text: contentReasoning));
      }
    } else if (parts.isEmpty && content != null) {
      if (content is List) {
        for (final part in content) {
          parts.addAll(_parseContentParts(part));
        }
      } else if (content is Map) {
        parts.addAll(_parseContentParts(content));
      } else if (content.toString().isNotEmpty) {
        parts.add(TextPart(content.toString()));
      }
    }

    final reasoning = raw['reasoning_content'] ?? raw['reasoning'];
    final hasReasoning = parts.any((part) => part is ReasoningPart);
    if (!hasReasoning && reasoning is String && reasoning.trim().isNotEmpty) {
      parts.insert(0, ReasoningPart(text: reasoning));
    } else if (!hasReasoning && reasoning is Map) {
      final text = reasoning['text'] ?? reasoning['content'];
      if (text is String && text.trim().isNotEmpty) {
        parts.insert(0, ReasoningPart(text: text));
      }
    }

    final toolCalls = raw['tool_calls'] ?? raw['tool_call'];
    if (toolCalls is List) {
      for (final call in toolCalls) {
        if (call is Map) {
          final map = _asMap(call);
          final function = map['function'];
          final fn = function is Map ? _asMap(function) : map;
          final name = (fn['name'] ?? map['name'] ?? 'tool').toString();
          parts.add(
            ToolCallPart(
              ToolCallInfo(
                id: (map['id'] ?? map['tool_call_id'] ?? name).toString(),
                name: name,
                argumentsText: _jsonText(fn['arguments'] ?? map['arguments']),
                resultText: _jsonText(map['result'] ?? map['output']),
                status: (map['result'] != null || map['output'] != null)
                    ? ToolCallStatus.success
                    : ToolCallStatus.running,
              ),
            ),
          );
        }
      }
    }

    final attachments = <AttachmentRef>[];
    final rawAttachments = raw['attachments'];
    if (rawAttachments is List) {
      for (final item in rawAttachments) {
        if (item is Map) {
          final attachment = AttachmentRef.fromJson(_asMap(item));
          attachments.add(attachment);
          if (attachment.isImage) {
            parts.add(ImagePart(attachment));
          }
        }
      }
    }

    final error = raw['error'] ?? raw['err_msg'] ?? raw['error_message'];
    if (error != null && error.toString().trim().isNotEmpty) {
      parts.add(ErrorPart(error.toString().trim()));
    }

    if (parts.isEmpty && attachments.isEmpty) {
      if (role == ChatRole.assistant || role == ChatRole.user) {
        // Keep empty turns: a stopped or unfinished reply still needs a
        // bubble so the user can regenerate after reopening the session.
        parts.add(const TextPart(''));
      } else {
        return null;
      }
    }

    final createdAt = _date(raw['created_at'] ??
            raw['createdAt'] ??
            raw['timestamp'] ??
            raw['time']) ??
        DateTime.now();

    return ChatMessage(
      id: (raw['id'] ?? raw['message_id'] ?? fallbackId).toString(),
      role: role,
      parts: parts,
      createdAt: createdAt,
      modelName: (raw['model'] ?? raw['model_name'])?.toString(),
      runId: raw['run_id']?.toString(),
      sessionId: (raw['session_id'] ?? fallbackSessionId)?.toString(),
      attachments: attachments,
    );
  }

  static List<MessagePart> _parseContentParts(dynamic part) {
    if (part == null) {
      return const [];
    }
    if (part is String) {
      return part.isEmpty ? const [] : [TextPart(part)];
    }
    if (part is! Map) {
      return [TextPart(part.toString())];
    }
    final map = _asMap(part);
    final type =
        (map['type'] ?? map['segment_type'] ?? '').toString().toLowerCase();

    switch (type) {
      case 'text':
      case 'plain':
      case 'markdown':
      case 'md':
        final text = map['text'] ?? map['content'] ?? map['data'];
        return text == null ? const [] : [TextPart(text.toString())];
      case 'reasoning':
      case 'thinking':
      case 'think':
        final text =
            map['text'] ?? map['content'] ?? map['reasoning'] ?? map['think'];
        final duration = map['duration_ms'] ?? map['elapsed_ms'];
        return [
          ReasoningPart(
            text: text?.toString() ?? '',
            durationMs: duration is num ? duration.toInt() : null,
          ),
        ];
      case 'tool':
      case 'tool_call':
      case 'tool_result':
      case 'function_call':
        return _parseToolParts(map);
      case 'image':
        final raw = map['attachment'] ?? map;
        if (raw is Map) {
          return [
            ImagePart(AttachmentRef.fromJson(_asMap(raw))),
          ];
        }
        return const [];
      case 'artifact':
      case 'inline_genui':
        final raw = map['artifact'] ?? map;
        if (raw is Map) {
          return [
            ArtifactPart(ArtifactDocument.fromJson(_asMap(raw))),
          ];
        }
        return const [];
      case 'error':
        return [ErrorPart(map['message']?.toString() ?? '生成失败')];
      case 'at':
      case 'face':
      case 'reply':
        return const [];
      default:
        final text = map['text'] ?? map['content'] ?? map['data'];
        if (text is String && text.isNotEmpty) {
          return [TextPart(text)];
        }
        if (type.isNotEmpty) {
          return [TextPart('[$type]')];
        }
        return const [];
    }
  }

  /// AstrBot stores tool activity as a single `tool_call` part carrying a
  /// `tool_calls` list whose entries already hold `name`, `args`, `result`
  /// and `finished_ts`. Flatten it into one [ToolCallPart] per call.
  static List<MessagePart> _parseToolParts(Map<String, dynamic> map) {
    final calls = map['tool_calls'];
    if (calls is List) {
      final parsed = <MessagePart>[];
      for (final call in calls) {
        if (call is Map) {
          parsed.add(ToolCallPart(_toolInfo(_asMap(call))));
        }
      }
      if (parsed.isNotEmpty) {
        return parsed;
      }
    }

    final raw = map['tool_call'] ?? map['tool'] ?? map['function'];
    if (raw is Map) {
      return [ToolCallPart(_toolInfo(_asMap(raw)))];
    }
    return [ToolCallPart(_toolInfo(map))];
  }

  static ToolCallInfo _toolInfo(Map<String, dynamic> map) {
    final function = map['function'];
    final fnMap = function is Map ? _asMap(function) : map;
    final nameValue =
        fnMap['name'] ?? map['name'] ?? map['tool_name'] ?? fnMap['tool_name'];
    final name = (nameValue ?? 'tool').toString();
    final id = (map['id'] ??
            map['tool_call_id'] ??
            map['call_id'] ??
            nameValue ??
            name)
        .toString();
    final arguments = fnMap['arguments'] ??
        fnMap['arguments_json'] ??
        map['arguments'] ??
        map['args'] ??
        map['input'] ??
        map['params'];
    final result = map['result'] ?? map['output'] ?? map['response'];
    final error = map['error'];
    final finished = map['finished_ts'] != null || map['finished_at'] != null;
    final status = error != null
        ? ToolCallStatus.error
        : (result != null || finished)
            ? ToolCallStatus.success
            : ToolCallStatus.running;
    final duration = map['duration_ms'] ?? map['elapsed_ms'];

    return ToolCallInfo(
      id: id,
      name: name,
      argumentsText: _jsonText(arguments),
      resultText: _jsonText(result),
      status: status,
      durationMs: duration is num
          ? duration.toInt()
          : (duration is String ? int.tryParse(duration) : null),
      error: error?.toString(),
    );
  }

  static Map<String, dynamic> _unwrapMap(dynamic body) {
    if (body is Map) {
      final map = _asMap(body);
      final data = map['data'];
      if (data is Map &&
          !map.containsKey('messages') &&
          !map.containsKey('session')) {
        return _asMap(data);
      }
      return map;
    }
    return {};
  }

  static Map<String, dynamic>? _findMap(
    Map<String, dynamic> map,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = map[key];
      if (value is Map) {
        return _asMap(value);
      }
    }
    return null;
  }

  static String plainPreviewText(String raw) {
    if (raw.length > 512) {
      return _plainPreviewText(raw);
    }
    final cached = _previewCache.remove(raw);
    if (cached != null) {
      _previewCache[raw] = cached;
      return cached;
    }
    final result = _plainPreviewText(raw);
    if (_previewCache.length >= _maxPreviewCacheEntries) {
      _previewCache.remove(_previewCache.keys.first);
    }
    _previewCache[raw] = result;
    return result;
  }

  static String _plainPreviewText(String raw) {
    return raw
        .replaceAllMapped(
          _markdownLinkPattern,
          (match) => match.group(1) ?? '',
        )
        .replaceAll(_blockquotePattern, '\n')
        .replaceAll(_hrLinePattern, '\n')
        .replaceAll(_emphasisCharsPattern, ' ')
        .replaceAll('|', ' ')
        .replaceAll(_listBulletPattern, ' ')
        .replaceAll(_inlineHrPattern, ' ')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }

  static String _previewFromMessages(List<ChatMessage> messages) {
    for (final message in messages.reversed) {
      final text = _plainPreviewText(message.text);
      if (text.isNotEmpty) {
        return text;
      }
      for (final part in message.parts.reversed) {
        if (part is ErrorPart && part.message.trim().isNotEmpty) {
          return part.message.replaceAll(_whitespacePattern, ' ').trim();
        }
      }
    }
    return '';
  }

  static String _titleFromMessages(List<ChatMessage> messages) {
    for (final message in messages) {
      if (message.role != ChatRole.user) {
        continue;
      }
      final text = _plainPreviewText(message.text);
      if (text.isEmpty) {
        continue;
      }
      return text.length > 24 ? '${text.substring(0, 24)}…' : text;
    }
    return '';
  }

  static List<dynamic> _findList(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is List) {
        return value;
      }
    }
    final data = map['data'];
    if (data is List) {
      return data;
    }
    if (data is Map) {
      return _findList(_asMap(data), keys);
    }
    return const [];
  }

  static DateTime? _date(dynamic value) {
    if (value is String) {
      return DateTime.tryParse(value);
    }
    if (value is num) {
      final milliseconds = value > 1000000000000 ? value : value * 1000;
      return DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt());
    }
    return null;
  }

  static bool? _bool(dynamic value) {
    if (value is bool) {
      return value;
    }
    if (value is String) {
      switch (value.toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
          return true;
        case 'false':
        case '0':
        case 'no':
          return false;
      }
    }
    if (value is num) {
      return value != 0;
    }
    return null;
  }

  static List<String> _runIds(dynamic value) {
    if (value is! List) {
      return const [];
    }
    final ids = <String>[];
    for (final item in value) {
      if (item is String && item.trim().isNotEmpty) {
        ids.add(item.trim());
      } else if (item is Map) {
        final id = item['run_id'] ?? item['runId'] ?? item['id'];
        if (id != null && id.toString().trim().isNotEmpty) {
          ids.add(id.toString().trim());
        }
      }
    }
    return ids;
  }

  static String? _jsonText(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value;
    }
    return encodePrettyJson(value);
  }
}
