import 'package:oh_my_astrbot/core/models/chat_models.dart';

enum QueuePhase { idle, running, paused }

enum SendOrigin { user, queueAuto }

class QueuedPrompt {
  const QueuedPrompt({
    required this.id,
    required this.profileId,
    required this.sessionId,
    required this.text,
    required this.attachments,
    required this.createdAt,
    required this.seq,
  });

  final String id;
  final String profileId;
  final String sessionId;
  final String text;
  final List<AttachmentRef> attachments;
  final DateTime createdAt;
  final int seq;

  String get summary {
    final trimmed = text.trim();
    if (trimmed.isNotEmpty) {
      return trimmed.length > 48 ? '${trimmed.substring(0, 48)}…' : trimmed;
    }
    if (attachments.isNotEmpty) {
      return attachments.first.name;
    }
    return '空消息';
  }

  QueuedPrompt copyWith({
    String? sessionId,
    String? text,
    List<AttachmentRef>? attachments,
  }) =>
      QueuedPrompt(
        id: id,
        profileId: profileId,
        sessionId: sessionId ?? this.sessionId,
        text: text ?? this.text,
        attachments: attachments ?? this.attachments,
        createdAt: createdAt,
        seq: seq,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'sessionId': sessionId,
        'text': text,
        'attachments': attachments.map((item) => item.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'seq': seq,
      };

  factory QueuedPrompt.fromJson(Map<String, dynamic> json) => QueuedPrompt(
        id: json['id']?.toString() ?? '',
        profileId: json['profileId']?.toString() ?? '',
        sessionId: json['sessionId']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        attachments: [
          for (final item in (json['attachments'] as List? ?? const []))
            if (item is Map)
              AttachmentRef.fromJson(Map<String, dynamic>.from(item)),
        ],
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        seq: json['seq'] is num ? (json['seq'] as num).toInt() : 0,
      );
}

int compareQueuedPrompt(QueuedPrompt a, QueuedPrompt b) {
  final byTime = a.createdAt.compareTo(b.createdAt);
  if (byTime != 0) {
    return byTime;
  }
  return a.seq.compareTo(b.seq);
}
