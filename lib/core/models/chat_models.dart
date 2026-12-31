import 'dart:convert';

enum ChatRole { user, assistant, system, tool }

enum ToolCallStatus { running, success, error }

class AttachmentRef {
  const AttachmentRef({
    required this.id,
    required this.name,
    this.mimeType,
    this.localPath,
    this.remoteUrl,
    this.size,
  });

  final String id;
  final String name;
  final String? mimeType;
  final String? localPath;
  final String? remoteUrl;
  final int? size;

  bool get isImage {
    final type = mimeType?.toLowerCase() ?? '';
    if (type.startsWith('image/')) {
      return true;
    }
    final lower = name.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.heic');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mimeType': mimeType,
        'localPath': localPath,
        'remoteUrl': remoteUrl,
        'size': size,
      };

  factory AttachmentRef.fromJson(Map<String, dynamic> json) => AttachmentRef(
        id: json['id']?.toString() ??
            json['attachment_id']?.toString() ??
            json['name']?.toString() ??
            '',
        name: json['name']?.toString() ??
            json['filename']?.toString() ??
            'attachment',
        mimeType:
            json['mimeType']?.toString() ?? json['content_type']?.toString(),
        localPath: json['localPath']?.toString(),
        remoteUrl: json['remoteUrl']?.toString() ?? json['url']?.toString(),
        size: json['size'] is num ? (json['size'] as num).toInt() : null,
      );
}

class ToolCallInfo {
  const ToolCallInfo({
    required this.id,
    required this.name,
    this.argumentsText,
    this.resultText,
    this.status = ToolCallStatus.running,
    this.durationMs,
    this.error,
  });

  final String id;
  final String name;
  final String? argumentsText;
  final String? resultText;
  final ToolCallStatus status;
  final int? durationMs;
  final String? error;

  ToolCallInfo copyWith({
    String? id,
    String? name,
    String? argumentsText,
    String? resultText,
    ToolCallStatus? status,
    int? durationMs,
    String? error,
  }) =>
      ToolCallInfo(
        id: id ?? this.id,
        name: name ?? this.name,
        argumentsText: argumentsText ?? this.argumentsText,
        resultText: resultText ?? this.resultText,
        status: status ?? this.status,
        durationMs: durationMs ?? this.durationMs,
        error: error ?? this.error,
      );

  static final RegExp _whitespacePattern = RegExp(r'\s+');

  String get argumentsSummary {
    final text = argumentsText;
    if (text == null || text.trim().isEmpty) {
      return '无参数';
    }
    final compact = text.replaceAll(_whitespacePattern, ' ').trim();
    return compact.length > 48 ? '${compact.substring(0, 48)}…' : compact;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'argumentsText': argumentsText,
        'resultText': resultText,
        'status': status.name,
        'durationMs': durationMs,
        'error': error,
      };

  factory ToolCallInfo.fromJson(Map<String, dynamic> json) => ToolCallInfo(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'tool',
        argumentsText: json['argumentsText']?.toString(),
        resultText: json['resultText']?.toString(),
        status: ToolCallStatus.values.firstWhere(
          (value) => value.name == json['status'],
          orElse: () => ToolCallStatus.success,
        ),
        durationMs: json['durationMs'] is num
            ? (json['durationMs'] as num).toInt()
            : null,
        error: json['error']?.toString(),
      );
}

/// A renderable artifact extracted from an assistant message.
class ArtifactDocument {
  const ArtifactDocument({
    required this.id,
    required this.title,
    required this.language,
    required this.code,
  });

  final String id;
  final String title;
  final String language;
  final String code;

  bool get isHtml => language == 'html' || language == 'htm';
  bool get isSvg => language == 'svg';
  bool get isMermaid => language == 'mermaid';

  String get displayLanguage => language.toUpperCase();

  static List<ArtifactDocument> extractFromMarkdown(
    String markdown, {
    String messageId = '',
  }) {
    if (!markdown.contains('```')) {
      return const [];
    }
    final artifacts = <ArtifactDocument>[];
    final length = markdown.length;
    var cursor = 0;
    while (cursor < length) {
      final open = markdown.indexOf('```', cursor);
      if (open == -1) {
        break;
      }
      var fenceEnd = open + 3;
      while (fenceEnd < length && markdown.codeUnitAt(fenceEnd) == 0x60) {
        fenceEnd++;
      }
      final langStart = fenceEnd;
      final lineEnd = markdown.indexOf('\n', langStart);
      if (lineEnd == -1) {
        break;
      }
      var langEnd = lineEnd;
      if (langEnd > langStart && markdown.codeUnitAt(langEnd - 1) == 0x0D) {
        langEnd--;
      }
      final rawLang = markdown.substring(langStart, langEnd);
      if (rawLang.isEmpty || !_isValidFenceLang(rawLang)) {
        cursor = fenceEnd;
        continue;
      }
      final bodyStart = lineEnd + 1;
      final close = markdown.indexOf('```', bodyStart);
      if (close == -1) {
        break;
      }
      final language = rawLang.toLowerCase();
      final isArtifactLang = language == 'html' ||
          language == 'htm' ||
          language == 'svg' ||
          language == 'mermaid';
      if (isArtifactLang) {
        final code = markdown.substring(bodyStart, close).trimRight();
        if (code.trim().isNotEmpty) {
          artifacts.add(
            ArtifactDocument(
              id: '$messageId-${artifacts.length}',
              title: _titleFor(language, artifacts.length),
              language: language,
              code: code,
            ),
          );
        }
      }
      cursor = close + 3;
    }
    return artifacts;
  }

  static bool _isValidFenceLang(String lang) {
    for (var i = 0; i < lang.length; i++) {
      final c = lang.codeUnitAt(i);
      final isAlpha = (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A);
      final isDigit = c >= 0x30 && c <= 0x39;
      if (!isAlpha && !isDigit && c != 0x5F && c != 0x2B && c != 0x2D) {
        return false;
      }
    }
    return true;
  }

  static String _titleFor(String language, int index) {
    switch (language) {
      case 'html':
      case 'htm':
        return index == 0 ? 'HTML 预览' : 'HTML 预览 ${index + 1}';
      case 'svg':
        return index == 0 ? 'SVG 图形' : 'SVG 图形 ${index + 1}';
      case 'mermaid':
        return index == 0 ? 'Mermaid 图表' : 'Mermaid 图表 ${index + 1}';
      default:
        return 'Artifact';
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'language': language,
        'code': code,
      };

  factory ArtifactDocument.fromJson(Map<String, dynamic> json) =>
      ArtifactDocument(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Artifact',
        language: json['language']?.toString() ?? 'html',
        code: json['code']?.toString() ?? '',
      );
}

abstract class MessagePart {
  const MessagePart();

  String get type;

  Map<String, dynamic> toJson();

  static MessagePart fromJson(Map<String, dynamic> json) {
    switch (json['type']) {
      case 'reasoning':
        return ReasoningPart(
          text: json['text']?.toString() ?? '',
          durationMs: json['durationMs'] is num
              ? (json['durationMs'] as num).toInt()
              : null,
        );
      case 'tool':
        final raw = json['tool'];
        if (raw is Map) {
          return ToolCallPart(
            ToolCallInfo.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
        return const TextPart('');
      case 'image':
        final raw = json['attachment'];
        if (raw is Map) {
          return ImagePart(
              AttachmentRef.fromJson(Map<String, dynamic>.from(raw)));
        }
        return const TextPart('');
      case 'artifact':
        final raw = json['artifact'];
        if (raw is Map) {
          return ArtifactPart(
            ArtifactDocument.fromJson(Map<String, dynamic>.from(raw)),
          );
        }
        return const TextPart('');
      case 'error':
        return ErrorPart(json['text']?.toString() ?? '发生未知错误');
      default:
        return TextPart(json['text']?.toString() ?? '');
    }
  }
}

class TextPart extends MessagePart {
  const TextPart(this.text);

  final String text;

  @override
  String get type => 'text';

  @override
  Map<String, dynamic> toJson() => {'type': type, 'text': text};
}

class ReasoningPart extends MessagePart {
  const ReasoningPart({required this.text, this.durationMs});

  final String text;
  final int? durationMs;

  ReasoningPart copyWith({String? text, int? durationMs}) => ReasoningPart(
        text: text ?? this.text,
        durationMs: durationMs ?? this.durationMs,
      );

  @override
  String get type => 'reasoning';

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'text': text,
        'durationMs': durationMs,
      };
}

class ToolCallPart extends MessagePart {
  const ToolCallPart(this.call);

  final ToolCallInfo call;

  ToolCallPart copyWith({ToolCallInfo? call}) =>
      ToolCallPart(call ?? this.call);

  @override
  String get type => 'tool';

  @override
  Map<String, dynamic> toJson() => {'type': type, 'tool': call.toJson()};
}

class ImagePart extends MessagePart {
  const ImagePart(this.attachment);

  final AttachmentRef attachment;

  @override
  String get type => 'image';

  @override
  Map<String, dynamic> toJson() =>
      {'type': type, 'attachment': attachment.toJson()};
}

class ArtifactPart extends MessagePart {
  const ArtifactPart(this.artifact);

  final ArtifactDocument artifact;

  @override
  String get type => 'artifact';

  @override
  Map<String, dynamic> toJson() =>
      {'type': type, 'artifact': artifact.toJson()};
}

class ErrorPart extends MessagePart {
  const ErrorPart(this.message);

  final String message;

  @override
  String get type => 'error';

  @override
  Map<String, dynamic> toJson() => {'type': type, 'text': message};
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.role,
    required this.parts,
    required this.createdAt,
    this.modelName,
    this.streaming = false,
    this.stopped = false,
    this.error,
    this.runId,
    this.sessionId,
    this.attachments = const [],
    this.metadata = const {},
  });

  final String id;
  final ChatRole role;
  final List<MessagePart> parts;
  final DateTime createdAt;
  final String? modelName;
  final bool streaming;
  final bool stopped;
  final String? error;
  final String? runId;
  final String? sessionId;
  final List<AttachmentRef> attachments;
  final Map<String, dynamic> metadata;

  String? _cachedText;
  String? _cachedReasoningText;
  List<ReasoningPart>? _cachedReasoningParts;
  List<ToolCallPart>? _cachedToolParts;
  List<ImagePart>? _cachedImageParts;
  List<ArtifactDocument>? _cachedArtifacts;
  bool? _cachedIsEmpty;

  bool get isUser => role == ChatRole.user;
  bool get isAssistant => role == ChatRole.assistant;

  String get text => _cachedText ??= _computeText();

  String _computeText() {
    String? single;
    StringBuffer? buffer;
    for (final part in parts) {
      if (part is TextPart) {
        if (single == null) {
          single = part.text;
        } else {
          buffer ??= StringBuffer(single);
          buffer.write(part.text);
        }
      }
    }
    if (buffer != null) {
      return buffer.toString();
    }
    return single ?? '';
  }

  String get reasoningText => _cachedReasoningText ??= _computeReasoningText();

  String _computeReasoningText() {
    String? single;
    StringBuffer? buffer;
    for (final part in parts) {
      if (part is ReasoningPart) {
        if (single == null) {
          single = part.text;
        } else {
          buffer ??= StringBuffer(single);
          buffer.write('\n\n');
          buffer.write(part.text);
        }
      }
    }
    if (buffer != null) {
      return buffer.toString();
    }
    return single ?? '';
  }

  List<ReasoningPart> get reasoningParts =>
      _cachedReasoningParts ??= parts.whereType<ReasoningPart>().toList();

  List<ToolCallPart> get toolParts =>
      _cachedToolParts ??= parts.whereType<ToolCallPart>().toList();

  List<ImagePart> get imageParts =>
      _cachedImageParts ??= parts.whereType<ImagePart>().toList();

  List<ArtifactDocument> get artifacts =>
      _cachedArtifacts ??= _computeArtifacts();

  List<ArtifactDocument> _computeArtifacts() {
    final embedded = <ArtifactDocument>[];
    for (final part in parts) {
      if (part is ArtifactPart) {
        embedded.add(part.artifact);
      }
    }
    if (embedded.isNotEmpty) {
      return embedded;
    }
    final content = text;
    // Fast pre-check avoids RegExp scanning when there are no code fences.
    if (!content.contains('```')) {
      return const [];
    }
    return ArtifactDocument.extractFromMarkdown(content, messageId: id);
  }

  bool get isEmpty => _cachedIsEmpty ??= text.trim().isEmpty &&
      reasoningText.trim().isEmpty &&
      toolParts.isEmpty &&
      imageParts.isEmpty &&
      !parts.any((part) => part is ArtifactPart);

  ChatMessage copyWith({
    String? id,
    ChatRole? role,
    List<MessagePart>? parts,
    DateTime? createdAt,
    String? modelName,
    bool? streaming,
    bool? stopped,
    String? error,
    bool clearError = false,
    String? runId,
    String? sessionId,
    List<AttachmentRef>? attachments,
    Map<String, dynamic>? metadata,
  }) =>
      ChatMessage(
        id: id ?? this.id,
        role: role ?? this.role,
        parts: parts ?? this.parts,
        createdAt: createdAt ?? this.createdAt,
        modelName: modelName ?? this.modelName,
        streaming: streaming ?? this.streaming,
        stopped: stopped ?? this.stopped,
        error: clearError ? null : (error ?? this.error),
        runId: runId ?? this.runId,
        sessionId: sessionId ?? this.sessionId,
        attachments: attachments ?? this.attachments,
        metadata: metadata ?? this.metadata,
      );

  /// Replaces the last text part, creating one when needed.
  ChatMessage withText(String value, {bool append = false}) {
    final updated = [...parts];
    final index = updated.lastIndexWhere((part) => part is TextPart);
    if (index == -1) {
      updated.add(TextPart(value));
    } else {
      final existing = updated[index] as TextPart;
      updated[index] = TextPart(append ? existing.text + value : value);
    }
    return copyWith(parts: updated);
  }

  ChatMessage withReasoning(String value,
      {bool append = false, int? durationMs}) {
    final updated = [...parts];
    final index = updated.lastIndexWhere((part) => part is ReasoningPart);
    if (index == -1) {
      final textIndex = updated.indexWhere((part) => part is TextPart);
      updated.insert(
        textIndex == -1 ? updated.length : textIndex,
        ReasoningPart(text: value, durationMs: durationMs),
      );
    } else {
      final existing = updated[index] as ReasoningPart;
      updated[index] = existing.copyWith(
        text: append ? existing.text + value : value,
        durationMs: durationMs ?? existing.durationMs,
      );
    }
    return copyWith(parts: updated);
  }

  ChatMessage upsertToolCall(ToolCallInfo call) {
    final updated = [...parts];
    final index = updated.indexWhere(
      (part) => part is ToolCallPart && part.call.id == call.id,
    );
    if (index == -1) {
      updated.add(ToolCallPart(call));
    } else {
      final existing = updated[index] as ToolCallPart;
      updated[index] = existing.copyWith(
        call: existing.call.copyWith(
          name: call.name.trim().isEmpty ? null : call.name,
          argumentsText: _mergeToolArguments(
            existing.call.argumentsText,
            call.argumentsText,
          ),
          resultText: call.resultText,
          status: call.status,
          durationMs: call.durationMs,
          error: call.error,
        ),
      );
    }
    return copyWith(parts: updated);
  }

  /// Streamed tool arguments arrive as JSON fragments; concatenate them while
  /// still allowing a later event to replace the value with a complete payload.
  static String? _mergeToolArguments(String? existing, String? incoming) {
    if (incoming == null || incoming.isEmpty) {
      return existing;
    }
    if (existing == null || existing.isEmpty) {
      return incoming;
    }
    if (incoming.startsWith(existing) || existing.endsWith(incoming)) {
      return incoming.length >= existing.length ? incoming : existing;
    }
    final trimmed = incoming.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      return incoming;
    }
    return '$existing$incoming';
  }

  ChatMessage addImage(AttachmentRef attachment) {
    return copyWith(parts: [...parts, ImagePart(attachment)]);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'parts': parts.map((part) => part.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'modelName': modelName,
        'streaming': streaming,
        'stopped': stopped,
        'error': error,
        'runId': runId,
        'sessionId': sessionId,
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'metadata': metadata,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id']?.toString() ?? '',
        role: ChatRole.values.firstWhere(
          (role) => role.name == json['role'],
          orElse: () => ChatRole.assistant,
        ),
        parts: (json['parts'] as List? ?? const [])
            .whereType<Map>()
            .map(
                (part) => MessagePart.fromJson(Map<String, dynamic>.from(part)))
            .toList(),
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.now(),
        modelName: json['modelName']?.toString(),
        streaming: json['streaming'] == true,
        stopped: json['stopped'] == true,
        error: json['error']?.toString(),
        runId: json['runId']?.toString(),
        sessionId: json['sessionId']?.toString(),
        attachments: (json['attachments'] as List? ?? const [])
            .whereType<Map>()
            .map((a) => AttachmentRef.fromJson(Map<String, dynamic>.from(a)))
            .toList(),
        metadata: json['metadata'] is Map
            ? Map<String, dynamic>.from(json['metadata'] as Map)
            : const {},
      );
}

class ChatSession {
  const ChatSession({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.preview = '',
    this.modelName,
    this.createdAt,
    this.messageCount = 0,
  });

  final String id;
  final String title;
  final String preview;
  final String? modelName;
  final DateTime updatedAt;
  final DateTime? createdAt;
  final int messageCount;

  ChatSession copyWith({
    String? id,
    String? title,
    String? preview,
    String? modelName,
    DateTime? updatedAt,
    DateTime? createdAt,
    int? messageCount,
  }) =>
      ChatSession(
        id: id ?? this.id,
        title: title ?? this.title,
        preview: preview ?? this.preview,
        modelName: modelName ?? this.modelName,
        updatedAt: updatedAt ?? this.updatedAt,
        createdAt: createdAt ?? this.createdAt,
        messageCount: messageCount ?? this.messageCount,
      );

  String get displayTitle {
    if (hasCustomTitle) {
      return title.trim();
    }
    final fromPreview = preview.trim();
    if (fromPreview.isNotEmpty) {
      return fromPreview;
    }
    if (title.trim() == '新对话') {
      return '新对话';
    }
    return '未命名对话';
  }

  bool get hasCustomTitle {
    final named = title.trim();
    return named.isNotEmpty && named != '未命名对话' && named != '新对话';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'preview': preview,
        'modelName': modelName,
        'updatedAt': updatedAt.toIso8601String(),
        'createdAt': createdAt?.toIso8601String(),
        'messageCount': messageCount,
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) => ChatSession(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '未命名对话',
        preview: json['preview']?.toString() ?? '',
        modelName: json['modelName']?.toString(),
        updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
            DateTime.now(),
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
        messageCount: json['messageCount'] is num
            ? (json['messageCount'] as num).toInt()
            : 0,
      );
}

/// A chat command registered by AstrBot or one of its plugins.
///
/// Mirrors the dashboard `/commands` payload so the composer can offer the
/// same `/` autocomplete as the web chat, including plugin attribution.
class ChatCommand {
  const ChatCommand({
    required this.name,
    this.description = '',
    this.plugin = '',
    this.pluginDisplayName,
    this.aliases = const [],
    this.permission = 'everyone',
    this.enabled = true,
    this.isGroup = false,
  });

  /// The command the user actually types after `/`.
  final String name;
  final String description;

  /// Plugin identifier, used when the display name is missing.
  final String plugin;
  final String? pluginDisplayName;
  final List<String> aliases;

  /// AstrBot permission tier: `everyone`, `admin`, ...
  final String permission;
  final bool enabled;
  final bool isGroup;

  String get pluginLabel {
    final display = pluginDisplayName?.trim();
    if (display != null && display.isNotEmpty) {
      return display;
    }
    if (plugin == 'builtin_commands' || plugin.isEmpty) {
      return '内置命令';
    }
    return plugin;
  }

  bool get isAdminOnly => permission.contains('admin');

  /// Case-insensitive match against the command name, aliases, description and
  /// plugin label so both `/help` and `/HELP` and `/视频` find the right entry.
  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      return true;
    }
    if (name.toLowerCase().contains(needle)) {
      return true;
    }
    for (final alias in aliases) {
      if (alias.toLowerCase().contains(needle)) {
        return true;
      }
    }
    if (description.toLowerCase().contains(needle)) {
      return true;
    }
    return pluginLabel.toLowerCase().contains(needle);
  }

  factory ChatCommand.fromJson(Map<String, dynamic> json) => ChatCommand(
        name: (json['effective_command'] ??
                json['command'] ??
                json['name'] ??
                json['current_fragment'] ??
                '')
            .toString()
            .trim(),
        description: (json['description'] ?? '').toString(),
        plugin: (json['plugin'] ?? '').toString(),
        pluginDisplayName: json['plugin_display_name']?.toString(),
        aliases: [
          for (final alias in (json['aliases'] as List?) ?? const [])
            if (alias != null) alias.toString(),
        ],
        permission: (json['permission'] ?? 'everyone').toString(),
        enabled: json['enabled'] != false && json['plugin_activated'] != false,
        isGroup: json['is_group'] == true,
      );
}

class SessionGroup {
  const SessionGroup({required this.label, required this.sessions});

  final String label;
  final List<ChatSession> sessions;

  static List<SessionGroup> group(List<ChatSession> sessions, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final today = <ChatSession>[];
    final week = <ChatSession>[];
    final earlier = <ChatSession>[];
    for (final session in sessions) {
      final date = session.updatedAt;
      final difference = current.difference(date);
      if (date.year == current.year &&
          date.month == current.month &&
          date.day == current.day) {
        today.add(session);
      } else if (difference.inDays < 7 && difference.inDays >= 0) {
        week.add(session);
      } else {
        earlier.add(session);
      }
    }
    return [
      if (today.isNotEmpty) SessionGroup(label: '今天', sessions: today),
      if (week.isNotEmpty) SessionGroup(label: '7 天内', sessions: week),
      if (earlier.isNotEmpty) SessionGroup(label: '更早', sessions: earlier),
    ];
  }
}

class ChatConfigProfile {
  const ChatConfigProfile({
    required this.id,
    required this.name,
    this.modelName,
    this.description,
    this.isDefault = false,
    this.path,
  });

  final String id;
  final String name;
  final String? modelName;
  final String? description;
  final bool isDefault;
  final String? path;

  String get subtitle {
    final model = modelName?.trim();
    final desc = description?.trim();
    if (model != null && model.isNotEmpty && desc != null && desc.isNotEmpty) {
      return '$model · $desc';
    }
    return model?.isNotEmpty == true ? model! : (desc ?? '');
  }

  factory ChatConfigProfile.fromJson(Map<String, dynamic> json) =>
      ChatConfigProfile(
        id: (json['id'] ?? json['config_id'] ?? json['name'] ?? '').toString(),
        name: (json['name'] ?? json['config_name'] ?? '配置').toString(),
        modelName:
            (json['model'] ?? json['model_name'] ?? json['display_model'])
                ?.toString(),
        description:
            (json['description'] ?? json['desc'] ?? json['prompt_type'])
                ?.toString(),
        isDefault: json['is_default'] == true ||
            json['default'] == true ||
            (json['id']?.toString() == 'default'),
        path: json['path']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (modelName != null) 'model': modelName,
        if (description != null) 'description': description,
        'is_default': isDefault,
        if (path != null) 'path': path,
      };
}

class PersonaSelectionEntry {
  const PersonaSelectionEntry.legacy(String this.legacyName)
      : kind = null,
        source = null,
        sourceId = null,
        items = null;

  const PersonaSelectionEntry.group({
    required String this.kind,
    required String this.source,
    this.sourceId,
    required this.items,
  }) : legacyName = null;

  /// Legacy wire format: a bare tool/skill name string.
  final String? legacyName;

  /// Source-qualified wire format (`SourceSelectionGroup`).
  final String? kind;
  final String? source;
  final String? sourceId;

  /// Null means every member of the source; otherwise a member name list.
  final List<String>? items;

  bool get isLegacy => legacyName != null;
  bool get isGroup => legacyName == null;

  PersonaSelectionEntry copyWithItems(List<String>? items) =>
      PersonaSelectionEntry.group(
        kind: kind ?? '',
        source: source ?? '',
        sourceId: sourceId,
        items: items,
      );

  Object toJson() {
    if (isLegacy) {
      return legacyName!;
    }
    return <String, dynamic>{
      'kind': kind,
      'source': source,
      'source_id': sourceId,
      'items': items,
    };
  }

  factory PersonaSelectionEntry.fromJson(dynamic value) {
    if (value is String) {
      return PersonaSelectionEntry.legacy(value);
    }
    if (value is Map) {
      final map = value is Map<String, dynamic>
          ? value
          : Map<String, dynamic>.from(value);
      final rawItems = map['items'];
      final items = rawItems is List
          ? [for (final item in rawItems) item.toString()]
          : null;
      final rawSourceId = map['source_id'];
      return PersonaSelectionEntry.group(
        kind: map['kind']?.toString() ?? '',
        source: map['source']?.toString() ?? '',
        sourceId: rawSourceId == null || rawSourceId.toString().isEmpty
            ? null
            : rawSourceId.toString(),
        items: items,
      );
    }
    return PersonaSelectionEntry.legacy(value?.toString() ?? '');
  }

  @override
  bool operator ==(Object other) =>
      other is PersonaSelectionEntry &&
      other.legacyName == legacyName &&
      other.kind == kind &&
      other.source == source &&
      other.sourceId == sourceId &&
      _sameStringList(other.items, items);

  @override
  int get hashCode => Object.hash(
        legacyName,
        kind,
        source,
        sourceId,
        items == null ? null : Object.hashAll(items!),
      );
}

class PersonaCapabilityOption {
  const PersonaCapabilityOption({
    required this.kind,
    required this.name,
    required this.legacyName,
    required this.key,
    required this.source,
    this.sourceId,
    required this.label,
    this.description,
    this.active = true,
  });

  final String kind;
  final String name;
  final String legacyName;
  final String key;
  final String source;
  final String? sourceId;
  final String label;
  final String? description;
  final bool active;

  bool get isActive => active;
}

/// Payload used to create or update a persona through the dashboard REST API.
class PersonaDraft {
  const PersonaDraft({
    required this.personaId,
    required this.systemPrompt,
    this.beginDialogs = const [],
    this.tools,
    this.skills,
    this.customErrorMessage,
    this.folderId,
  });

  final String personaId;
  final String systemPrompt;
  final List<String> beginDialogs;
  final List<PersonaSelectionEntry>? tools;
  final List<PersonaSelectionEntry>? skills;
  final String? customErrorMessage;
  final String? folderId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'persona_id': personaId,
        'system_prompt': systemPrompt,
        'begin_dialogs': beginDialogs,
        'tools': tools?.map((entry) => entry.toJson()).toList(),
        'skills': skills?.map((entry) => entry.toJson()).toList(),
        'custom_error_message': customErrorMessage,
        'folder_id': folderId,
      };

  PersonaInfo toPersona({PersonaInfo? existing, DateTime? now}) {
    final normalizedId = personaId.trim();
    final normalizedPrompt = systemPrompt.trim();
    final rawError = customErrorMessage?.trim();
    return PersonaInfo(
      id: normalizedId,
      name: existing?.name ?? normalizedId,
      systemPrompt: normalizedPrompt.isEmpty ? null : normalizedPrompt,
      description: existing?.description,
      beginDialogs: List<String>.unmodifiable(beginDialogs),
      tools: tools == null
          ? null
          : List<PersonaSelectionEntry>.unmodifiable(tools!),
      skills: skills == null
          ? null
          : List<PersonaSelectionEntry>.unmodifiable(skills!),
      customErrorMessage:
          rawError == null || rawError.isEmpty ? null : rawError,
      folderId: folderId,
      emoji: existing?.emoji,
      sortOrder: existing?.sortOrder,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now ?? existing?.updatedAt,
    );
  }
}

class PersonaInfo {
  const PersonaInfo({
    required this.id,
    required this.name,
    this.systemPrompt,
    this.description,
    this.beginDialogs = const [],
    this.tools,
    this.skills,
    this.customErrorMessage,
    this.folderId,
    this.emoji,
    this.sortOrder,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? systemPrompt;
  final String? description;
  final List<String> beginDialogs;
  final List<PersonaSelectionEntry>? tools;
  final List<PersonaSelectionEntry>? skills;
  final String? customErrorMessage;
  final String? folderId;
  final String? emoji;
  final int? sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isDefault => id == 'default';

  static final RegExp _personaWhitespace = RegExp(r'\s+');

  String get promptPreview {
    final source =
        (systemPrompt ?? '').replaceAll(_personaWhitespace, ' ').trim();
    if (source.isEmpty) {
      return '';
    }
    if (source.length <= 80) {
      return source;
    }
    return '${source.substring(0, 79)}…';
  }

  factory PersonaInfo.fromJson(Map<String, dynamic> json) {
    final rawPrompt = json['system_prompt']?.toString();
    final systemPrompt =
        rawPrompt == null || rawPrompt.isEmpty ? null : rawPrompt;

    final rawDescription =
        (json['description'] ?? json['desc'])?.toString().trim();
    final description = rawDescription == null || rawDescription.isEmpty
        ? null
        : rawDescription;

    final rawCustomError = json['custom_error_message']?.toString();
    final customErrorMessage =
        rawCustomError == null || rawCustomError.trim().isEmpty
            ? null
            : rawCustomError;

    return PersonaInfo(
      id: (json['persona_id'] ?? json['id'] ?? json['name'] ?? '').toString(),
      name: (json['name'] ?? json['persona_name'] ?? json['persona_id'] ?? '人格')
          .toString(),
      systemPrompt: systemPrompt,
      description: description,
      beginDialogs: _stringList(json['begin_dialogs']) ?? const [],
      tools: _selectionList(json['tools']),
      skills: _selectionList(json['skills']),
      customErrorMessage: customErrorMessage,
      folderId: json['folder_id']?.toString(),
      emoji: json['emoji']?.toString(),
      sortOrder: json['sort_order'] is num
          ? (json['sort_order'] as num).toInt()
          : int.tryParse(json['sort_order']?.toString() ?? ''),
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  static List<String>? _stringList(dynamic value) {
    if (value is! List) {
      return null;
    }
    return [
      for (final item in value)
        if (item != null) item.toString(),
    ];
  }

  static List<PersonaSelectionEntry>? _selectionList(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is! List) {
      return const [];
    }
    return [
      for (final item in value)
        if (item is String || item is Map) PersonaSelectionEntry.fromJson(item),
    ];
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}

bool _sameStringList(List<String>? a, List<String>? b) {
  if (identical(a, b)) {
    return true;
  }
  if (a == null || b == null || a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

class ModelInfo {
  const ModelInfo({
    required this.id,
    required this.name,
    this.providerId,
    this.providerName,
    this.contextWindow,
    this.supportsThinking = false,
  });

  final String id;
  final String name;
  final String? providerId;
  final String? providerName;
  final int? contextWindow;
  final bool supportsThinking;

  String get subtitle {
    final parts = <String>[];
    if (contextWindow != null) {
      final k = contextWindow! >= 1000
          ? '${(contextWindow! / 1000).round()}K'
          : contextWindow.toString();
      parts.add('$k 上下文');
    }
    if (supportsThinking) {
      parts.add('支持 Thinking');
    }
    if (providerName != null && providerName!.isNotEmpty) {
      parts.add(providerName!);
    }
    return parts.join(' · ');
  }

  factory ModelInfo.fromJson(
    Map<String, dynamic> json, {
    String? providerId,
    String? providerName,
  }) =>
      ModelInfo(
        id: (json['id'] ?? json['model'] ?? json['name'] ?? '').toString(),
        name: (json['name'] ?? json['model'] ?? json['id'] ?? '模型').toString(),
        providerId: providerId ?? json['provider_id']?.toString(),
        providerName: providerName ?? json['provider_name']?.toString(),
        contextWindow: json['context_window'] is num
            ? (json['context_window'] as num).toInt()
            : (json['context_length'] is num
                ? (json['context_length'] as num).toInt()
                : null),
        supportsThinking: json['supports_thinking'] == true ||
            json['enable_reasoning'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (providerId != null) 'provider_id': providerId,
        if (providerName != null) 'provider_name': providerName,
        if (contextWindow != null) 'context_window': contextWindow,
        'supports_thinking': supportsThinking,
      };
}

class ProviderInfo {
  const ProviderInfo({
    required this.id,
    required this.name,
    this.sourceId = '',
    this.providerKey = '',
    this.models = const [],
  });

  final String id;
  final String name;
  final String sourceId;
  final String providerKey;
  final List<ModelInfo> models;

  /// Label used in model lists. Prefer the provider id (`nvidia`) over the
  /// currently configured `provider · model` pair, which would otherwise repeat
  /// on every model from that source.
  String get catalogLabel {
    final key = providerKey.trim();
    if (key.isNotEmpty) {
      return key;
    }
    return name;
  }

  factory ProviderInfo.fromJson(Map<String, dynamic> json) {
    final explicitName = (json['name'] ?? json['provider_name'])?.toString();
    final provider = json['provider']?.toString();
    final model = json['model']?.toString();
    final derivedName = [provider, model]
        .where((value) => value != null && value.trim().isNotEmpty)
        .join(' · ');
    final name = explicitName != null && explicitName.trim().isNotEmpty
        ? explicitName
        : derivedName;
    return ProviderInfo(
      id: (json['id'] ?? json['provider_id'] ?? json['name'] ?? '').toString(),
      name: name.isEmpty ? 'Provider' : name,
      sourceId:
          (json['provider_source_id'] ?? json['provider_id'] ?? '').toString(),
      providerKey: (provider ?? json['type'] ?? '').toString(),
      models: (json['models'] as List? ?? const [])
          .whereType<Map>()
          .map((model) => ModelInfo.fromJson(Map<String, dynamic>.from(model)))
          .toList(),
    );
  }
}

/// A lightweight snapshot used by the top status capsule.
class ChatSelection {
  const ChatSelection({
    this.configId,
    this.configName,
    this.personaId,
    this.personaName,
    this.providerId,
    this.providerName,
    this.modelId,
    this.modelName,
  });

  final String? configId;
  final String? configName;
  final String? personaId;
  final String? personaName;
  final String? providerId;
  final String? providerName;
  final String? modelId;
  final String? modelName;

  String get configLabel =>
      (configName?.trim().isNotEmpty == true) ? configName! : '默认配置';

  String get modelLabel {
    if (modelName?.trim().isNotEmpty == true) {
      return modelName!;
    }
    return '默认模型';
  }

  ChatSelection copyWith({
    String? configId,
    String? configName,
    String? personaId,
    String? personaName,
    String? providerId,
    String? providerName,
    String? modelId,
    String? modelName,
    bool clearPersona = false,
    bool clearModel = false,
  }) =>
      ChatSelection(
        configId: configId ?? this.configId,
        configName: configName ?? this.configName,
        personaId: clearPersona ? null : (personaId ?? this.personaId),
        personaName: clearPersona ? null : (personaName ?? this.personaName),
        providerId: clearModel ? null : (providerId ?? this.providerId),
        providerName: clearModel ? null : (providerName ?? this.providerName),
        modelId: clearModel ? null : (modelId ?? this.modelId),
        modelName: clearModel ? null : (modelName ?? this.modelName),
      );

  Map<String, dynamic> toJson() => {
        'configId': configId,
        'configName': configName,
        'personaId': personaId,
        'personaName': personaName,
        'providerId': providerId,
        'providerName': providerName,
        'modelId': modelId,
        'modelName': modelName,
      };

  factory ChatSelection.fromJson(Map<String, dynamic> json) => ChatSelection(
        configId: json['configId']?.toString(),
        configName: json['configName']?.toString(),
        personaId: json['personaId']?.toString(),
        personaName: json['personaName']?.toString(),
        providerId: json['providerId']?.toString(),
        providerName: json['providerName']?.toString(),
        modelId: json['modelId']?.toString(),
        modelName: json['modelName']?.toString(),
      );
}

const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

String encodePrettyJson(dynamic value) {
  try {
    return _prettyJsonEncoder.convert(value);
  } catch (_) {
    return value.toString();
  }
}

final Map<String, String> _prettyJsonCache = {};

String prettyJson(String raw) {
  final trimmed = raw.trimLeft();
  if (trimmed.isEmpty) {
    return raw;
  }
  final first = trimmed.codeUnitAt(0);
  // Skip jsonDecode + exception handling when payload is not a JSON object/array.
  if (first != 0x7B /* { */ && first != 0x5B /* [ */) {
    return raw;
  }
  final cached = _prettyJsonCache[raw];
  if (cached != null) {
    return cached;
  }
  // Avoid redundant decode+encode if already pretty-printed by encodePrettyJson.
  if (trimmed.contains('\n  ')) {
    return raw;
  }
  try {
    final decoded = jsonDecode(raw);
    final formatted = _prettyJsonEncoder.convert(decoded);
    if (_prettyJsonCache.length >= 64) {
      _prettyJsonCache.clear();
    }
    _prettyJsonCache[raw] = formatted;
    return formatted;
  } catch (_) {
    return raw;
  }
}
