import 'dart:convert';

import 'package:oh_my_astrbot/core/models/chat_models.dart';

class ParsedSession {
  const ParsedSession({required this.session, required this.messages});

  final ChatSession session;
  final List<ChatMessage> messages;
}

/// Tolerant parser for AstrBot session history payloads.
///
/// The OpenAPI schema does not pin a response model, so this parser accepts the
/// common OpenAI / AstrBot segment shapes and degrades gracefully.
class ChatHistoryParser {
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
          Map<String, dynamic>.from(raw),
          fallbackId: '$id-msg-$index',
          fallbackSessionId: id,
        );
        if (parsed != null) {
          messages.add(parsed);
        }
      }
    }
    messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final preview = messages.isNotEmpty
        ? messages.last.text.replaceAll(RegExp(r'\s+'), ' ').trim()
        : '';

    final session = ChatSession(
      id: id,
      title: title,
      preview: preview.length > 80 ? '${preview.substring(0, 80)}…' : preview,
      modelName: (sessionMap['model'] ?? sessionMap['model_name'])?.toString(),
      updatedAt: updatedAt ?? DateTime.now(),
      createdAt: createdAt,
      messageCount: messages.length,
    );

    return ParsedSession(session: session, messages: messages);
  }

  static ChatMessage? parseMessage(
    Map<String, dynamic> raw, {
    required String fallbackId,
    String? fallbackSessionId,
  }) {
    final content = raw['content'] ?? raw['message'];
    final contentType =
        content is Map ? content['type']?.toString().toLowerCase() : null;
    final roleText = (raw['role'] ??
            raw['sender'] ??
            raw['author'] ??
            contentType ??
            '')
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
        final parsed = _parseContentPart(part);
        if (parsed != null) {
          parts.add(parsed);
        }
      }
    }

    if (content is Map && content['message'] is List) {
      for (final part in content['message'] as List) {
        final parsed = _parseContentPart(part);
        if (parsed != null) {
          parts.add(parsed);
        }
      }
      final contentReasoning = content['reasoning'];
      if (contentReasoning is String &&
          contentReasoning.trim().isNotEmpty) {
        parts.removeWhere((part) => part is ReasoningPart);
        parts.insert(0, ReasoningPart(text: contentReasoning));
      }
    } else if (parts.isEmpty && content != null) {
      if (content is List) {
        for (final part in content) {
          final parsed = _parseContentPart(part);
          if (parsed != null) {
            parts.add(parsed);
          }
        }
      } else if (content is Map) {
        final parsed = _parseContentPart(content);
        if (parsed != null) {
          parts.add(parsed);
        }
      } else if (content.toString().isNotEmpty) {
        parts.add(TextPart(content.toString()));
      }
    }

    final reasoning = raw['reasoning_content'] ?? raw['reasoning'];
    final hasReasoning = parts.any((part) => part is ReasoningPart);
    if (!hasReasoning &&
        reasoning is String &&
        reasoning.trim().isNotEmpty) {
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
          final map = Map<String, dynamic>.from(call);
          final function = map['function'];
          final fn =
              function is Map ? Map<String, dynamic>.from(function) : map;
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
          final attachment = AttachmentRef.fromJson(
            Map<String, dynamic>.from(item),
          );
          attachments.add(attachment);
          if (attachment.isImage) {
            parts.add(ImagePart(attachment));
          }
        }
      }
    }

    if (parts.isEmpty && attachments.isEmpty) {
      return null;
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

  static MessagePart? _parseContentPart(dynamic part) {
    if (part == null) {
      return null;
    }
    if (part is String) {
      return part.isEmpty ? null : TextPart(part);
    }
    if (part is! Map) {
      return TextPart(part.toString());
    }
    final map = Map<String, dynamic>.from(part);
    final type =
        (map['type'] ?? map['segment_type'] ?? '').toString().toLowerCase();

    switch (type) {
      case 'text':
      case 'plain':
      case 'markdown':
      case 'md':
        final text = map['text'] ?? map['content'] ?? map['data'];
        return text == null ? null : TextPart(text.toString());
      case 'reasoning':
      case 'thinking':
      case 'think':
        final text = map['text'] ??
            map['content'] ??
            map['reasoning'] ??
            map['think'];
        final duration = map['duration_ms'] ?? map['elapsed_ms'];
        return ReasoningPart(
          text: text?.toString() ?? '',
          durationMs: duration is num ? duration.toInt() : null,
        );
      case 'tool':
      case 'tool_call':
      case 'tool_result':
      case 'function_call':
        final raw = map['tool_call'] ?? map['tool'] ?? map['function'] ?? map;
        if (raw is Map) {
          final toolMap = Map<String, dynamic>.from(raw);
          final fn = toolMap['function'];
          final fnMap = fn is Map ? Map<String, dynamic>.from(fn) : toolMap;
          final name = (fnMap['name'] ?? toolMap['name'] ?? 'tool').toString();
          return ToolCallPart(
            ToolCallInfo(
              id: (toolMap['id'] ?? toolMap['tool_call_id'] ?? name).toString(),
              name: name,
              argumentsText:
                  _jsonText(fnMap['arguments'] ?? toolMap['arguments']),
              resultText: _jsonText(toolMap['result'] ?? toolMap['output']),
              status: toolMap['result'] != null || toolMap['output'] != null
                  ? ToolCallStatus.success
                  : ToolCallStatus.running,
              error: toolMap['error']?.toString(),
            ),
          );
        }
        return null;
      case 'image':
        final raw = map['attachment'] ?? map;
        if (raw is Map) {
          return ImagePart(
            AttachmentRef.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
        return null;
      case 'artifact':
      case 'inline_genui':
        final raw = map['artifact'] ?? map;
        if (raw is Map) {
          return ArtifactPart(
            ArtifactDocument.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
        return null;
      case 'error':
        return ErrorPart(map['message']?.toString() ?? '生成失败');
      case 'at':
      case 'face':
      case 'reply':
        return null;
      default:
        final text = map['text'] ?? map['content'] ?? map['data'];
        if (text is String && text.isNotEmpty) {
          return TextPart(text);
        }
        if (type.isNotEmpty) {
          return TextPart('[$type]');
        }
        return null;
    }
  }

  static Map<String, dynamic> _unwrapMap(dynamic body) {
    if (body is Map) {
      final map = Map<String, dynamic>.from(body);
      final data = map['data'];
      if (data is Map &&
          !map.containsKey('messages') &&
          !map.containsKey('session')) {
        return Map<String, dynamic>.from(data);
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
        return Map<String, dynamic>.from(value);
      }
    }
    return null;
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
      return _findList(Map<String, dynamic>.from(data), keys);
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

  static String? _jsonText(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value;
    }
    try {
      return prettyJson(jsonEncode(value));
    } catch (_) {
      return value.toString();
    }
  }
}
