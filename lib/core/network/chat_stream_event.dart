import 'dart:convert';

import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/sse_parser.dart';

enum ChatStreamEventType {
  meta,
  text,
  reasoning,
  toolCall,
  toolResult,
  artifact,
  done,
  error,
  unknown,
}

class ChatStreamEvent {
  const ChatStreamEvent({
    required this.type,
    this.text,
    this.isDelta = true,
    this.reasoning,
    this.reasoningIsDelta = true,
    this.toolCall,
    this.error,
    this.runId,
    this.sessionId,
    this.messageId,
    this.savedMessageId,
    this.conversationId,
    this.raw = const {},
  });

  final ChatStreamEventType type;
  final String? text;

  /// `true` when [text] is an incremental chunk, `false` when it is the full
  /// accumulated text reported by the server.
  final bool isDelta;
  final String? reasoning;
  final bool reasoningIsDelta;
  final ToolCallInfo? toolCall;
  final String? error;
  final String? runId;
  final String? sessionId;
  final String? messageId;
  final String? savedMessageId;
  final String? conversationId;
  final Map<String, dynamic> raw;
}

/// Normalizes the many possible AstrBot / OpenAI-compatible SSE shapes into a
/// small set of renderable events.
class ChatStreamEventMapper {
  static Map<String, dynamic> _asMap(Map raw) =>
      raw is Map<String, dynamic> ? raw : Map<String, dynamic>.from(raw);

  static ChatStreamEvent fromSse(SseEvent sse) {
    final payload = sse.data.trim();
    if (payload.isEmpty) {
      return const ChatStreamEvent(type: ChatStreamEventType.unknown);
    }
    if (payload == '[DONE]') {
      return const ChatStreamEvent(type: ChatStreamEventType.done);
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      if (sse.event != null && sse.event!.toLowerCase().contains('done')) {
        return const ChatStreamEvent(type: ChatStreamEventType.done);
      }
      return ChatStreamEvent(
        type: ChatStreamEventType.text,
        text: payload,
        raw: {'text': payload},
      );
    }

    if (decoded is String) {
      return ChatStreamEvent(
        type: ChatStreamEventType.text,
        text: decoded,
        raw: {'text': decoded},
      );
    }

    if (decoded is List) {
      final buffer = StringBuffer();
      for (final item in decoded) {
        if (item is Map) {
          final event = _fromMap(_asMap(item), sse.event);
          if (event.text != null) {
            buffer.write(event.text);
          }
        } else if (item != null) {
          buffer.write(item);
        }
      }
      return ChatStreamEvent(
        type: ChatStreamEventType.text,
        text: buffer.toString(),
        raw: {'list': decoded},
      );
    }

    if (decoded is Map) {
      return _fromMap(_asMap(decoded), sse.event);
    }

    return ChatStreamEvent(
      type: ChatStreamEventType.text,
      text: decoded.toString(),
    );
  }

  static ChatStreamEvent _fromMap(
    Map<String, dynamic> original,
    String? sseEvent,
  ) {
    var map = original;
    final nestedData = map['data'];
    if (nestedData is Map) {
      // Merge the envelope so metadata such as run_id survives while the
      // nested payload supplies the readable content.
      final nested = _asMap(nestedData);
      map = {...nested, ...map};
    }

    final eventName = (sseEvent ??
            map['event']?.toString() ??
            map['type']?.toString() ??
            map['event_type']?.toString() ??
            '')
        .toLowerCase();
    // AstrBot marks reasoning and tool frames as `plain` and discriminates
    // them with `chain_type`; `type` alone cannot tell them from the answer.
    final chainType = map['chain_type']?.toString().toLowerCase();

    final runId = _firstString(map, const ['run_id', 'runId']);
    final sessionId =
        _firstString(map, const ['session_id', 'sessionId', 'conversation_id']);
    final messageId = _firstString(map, const ['message_id', 'messageId']);
    final savedMessageId =
        eventName == 'message_saved' ? _firstString(map, const ['id']) : null;
    final conversationId =
        _firstString(map, const ['conversation_id', 'conversationId']);

    if (_isDoneEvent(map, eventName)) {
      return ChatStreamEvent(
        type: ChatStreamEventType.done,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        conversationId: conversationId,
        raw: original,
      );
    }

    final error = _extractError(map, eventName);
    if (error != null) {
      return ChatStreamEvent(
        type: ChatStreamEventType.error,
        error: error,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        raw: original,
      );
    }

    final isReasoningFrame =
        eventName.contains('reason') || chainType == 'reasoning';
    final reasoning = _extractReasoning(
      map,
      eventName,
      isReasoningEvent: isReasoningFrame,
    );
    final tool = _extractTool(map, eventName, chainType: chainType);
    // A reasoning frame's `content`/`data` is its thinking text, never the
    // answer; the same holds for AstrBot's reasoning/tool `chain_type` frames.
    final text = (isReasoningFrame || _isActivityChain(chainType))
        ? null
        : _extractText(map, eventName);

    if (tool != null) {
      final isResult = eventName.contains('result') ||
          map['result'] != null ||
          map['tool_result'] != null ||
          map['status'] == 'success' ||
          map['status'] == 'error' ||
          chainType == 'tool_call_result';
      return ChatStreamEvent(
        type: isResult
            ? ChatStreamEventType.toolResult
            : ChatStreamEventType.toolCall,
        toolCall: tool,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        conversationId: conversationId,
        raw: original,
      );
    }

    final hasReasoning = reasoning != null && reasoning.text.trim().isNotEmpty;
    final hasText = text != null && text.text.isNotEmpty;

    // AstrBot's `complete` frame carries the accumulated answer in `data` and
    // the reasoning aggregate in `reasoning`. Both must reach the controller;
    // treating the frame as reasoning only would drop the final answer and
    // leave the thinking rendered in the body instead of the activity group.
    if (hasText && hasReasoning) {
      return ChatStreamEvent(
        type: ChatStreamEventType.text,
        text: text.text,
        isDelta: text.isDelta,
        reasoning: reasoning.text,
        reasoningIsDelta: reasoning.isDelta,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        conversationId: conversationId,
        raw: original,
      );
    }

    if (hasReasoning) {
      return ChatStreamEvent(
        type: ChatStreamEventType.reasoning,
        reasoning: reasoning.text,
        reasoningIsDelta: reasoning.isDelta,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        conversationId: conversationId,
        raw: original,
      );
    }

    if (hasText) {
      return ChatStreamEvent(
        type: ChatStreamEventType.text,
        text: text.text,
        isDelta: text.isDelta,
        runId: runId,
        sessionId: sessionId,
        messageId: messageId,
        savedMessageId: savedMessageId,
        conversationId: conversationId,
        raw: original,
      );
    }

    return ChatStreamEvent(
      type: ChatStreamEventType.meta,
      runId: runId,
      sessionId: sessionId,
      messageId: messageId,
      savedMessageId: savedMessageId,
      conversationId: conversationId,
      raw: original,
    );
  }

  static bool _isDoneEvent(Map<String, dynamic> map, String eventName) {
    if (map['done'] == true ||
        map['finished'] == true ||
        map['is_finished'] == true) {
      return true;
    }
    if (map['finish_reason'] != null && map['finish_reason'] != '') {
      return true;
    }
    const doneNames = {
      'done',
      'end',
      'finished',
      'finish',
      'stopped',
      'message_end',
      'run_end',
    };
    return doneNames.contains(eventName);
  }

  static String? _extractError(Map<String, dynamic> map, String eventName) {
    final error = map['error'];
    if (error is String && error.trim().isNotEmpty) {
      return error.trim();
    }
    if (error is Map) {
      final message = error['message'] ?? error['detail'] ?? error['msg'];
      if (message != null) {
        return message.toString();
      }
    }
    if (eventName == 'error' || eventName.endsWith('_error')) {
      final message = map['message'] ?? map['detail'] ?? map['msg'];
      return message?.toString() ?? '生成失败';
    }
    // `/chat` reports ChatServiceError as HTTP 200 JSON, not SSE. Those
    // envelopes have no event type, so they must be recognized here or the
    // `message` field is rendered as assistant text and then wiped by recovery.
    final status = map['status']?.toString().toLowerCase();
    if (eventName.isEmpty && (status == 'error' || map['success'] == false)) {
      final message = map['message'] ?? map['error'] ?? map['detail'];
      if (message is Map) {
        return (message['message'] ?? message['detail'] ?? '请求失败').toString();
      }
      return message?.toString() ?? '请求失败';
    }
    return null;
  }

  static _TextValue? _extractReasoning(
    Map<String, dynamic> map,
    String eventName, {
    required bool isReasoningEvent,
  }) {
    for (final key in const [
      'reasoning_content',
      'reasoning',
      'thinking',
      'think',
    ]) {
      final value = map[key];
      final text = _stringValue(value);
      if (text != null && text.isNotEmpty) {
        return _TextValue(text, !_isFullPayload(map, eventName));
      }
    }
    final delta = map['delta'];
    if (delta is Map) {
      final text =
          _stringValue(delta['reasoning_content'] ?? delta['reasoning']);
      if (text != null && text.isNotEmpty) {
        return _TextValue(text, true);
      }
    }
    final choices = map['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final choiceDelta = first['delta'];
        if (choiceDelta is Map) {
          final text = _stringValue(
            choiceDelta['reasoning_content'] ?? choiceDelta['reasoning'],
          );
          if (text != null && text.isNotEmpty) {
            return _TextValue(text, true);
          }
        }
      }
    }
    if (isReasoningEvent) {
      final text = _stringValue(
        map['content'] ?? map['text'] ?? map['message'] ?? map['data'],
      );
      if (text != null && text.isNotEmpty) {
        return _TextValue(text, !_isFullPayload(map, eventName));
      }
    }
    return null;
  }

  static bool _isActivityChain(String? chainType) =>
      chainType == 'reasoning' ||
      chainType == 'tool_call' ||
      chainType == 'tool_call_result';

  static ToolCallInfo? _extractTool(
    Map<String, dynamic> map,
    String eventName, {
    String? chainType,
  }) {
    if (chainType == 'tool_call' || chainType == 'tool_call_result') {
      final decoded = _decodeJson(map['data']);
      if (decoded is Map) {
        final data = _asMap(decoded);
        final name = _firstString(data, const ['name', 'tool_name']);
        final id = _firstString(
              data,
              const ['id', 'tool_call_id', 'call_id'],
            ) ??
            name ??
            '工具调用';
        final arguments = data['arguments'] ??
            data['args'] ??
            data['input'] ??
            data['params'];
        final result = data['result'] ?? data['output'] ?? data['response'];
        final error = data['error'];
        final isResult = chainType == 'tool_call_result';
        return ToolCallInfo(
          id: id,
          // A result frame only carries the call id and result; leaving the
          // name empty lets the upsert keep the name from the start frame.
          name: name ?? '',
          argumentsText: _jsonText(arguments),
          resultText: _jsonText(result),
          status: isResult
              ? (error != null ? ToolCallStatus.error : ToolCallStatus.success)
              : ToolCallStatus.running,
          durationMs: _intValue(data['duration_ms'] ?? data['elapsed_ms']),
          error: error?.toString(),
        );
      }
    }

    final rawTool = map['tool_call'] ??
        map['tool_result'] ??
        map['function_call'] ??
        map['tool'];
    Map<String, dynamic>? toolMap;
    if (rawTool is Map) {
      toolMap = _asMap(rawTool);
    } else if (rawTool is List && rawTool.isNotEmpty && rawTool.first is Map) {
      toolMap = _asMap(rawTool.first as Map);
    }

    final toolCalls = map['tool_calls'];
    if (toolMap == null &&
        toolCalls is List &&
        toolCalls.isNotEmpty &&
        toolCalls.first is Map) {
      toolMap = _asMap(toolCalls.first as Map);
    }

    // OpenAI-compatible streams nest tool call deltas under choices[0].
    if (toolMap == null) {
      final choices = map['choices'];
      if (choices is List && choices.isNotEmpty && choices.first is Map) {
        final choice = choices.first as Map;
        for (final container in [choice['delta'], choice['message']]) {
          if (container is! Map) {
            continue;
          }
          final calls = container['tool_calls'];
          if (calls is List && calls.isNotEmpty && calls.first is Map) {
            toolMap = _asMap(calls.first as Map);
            break;
          }
          final single = container['tool_call'] ?? container['function_call'];
          if (single is Map) {
            toolMap = _asMap(single);
            break;
          }
        }
      }
    }

    if (toolMap == null && eventName.contains('tool')) {
      toolMap = map;
    }
    if (toolMap == null) {
      return null;
    }

    final function = toolMap['function'];
    final functionMap = function is Map ? _asMap(function) : null;

    final name = _firstString(
          toolMap,
          const ['name', 'tool_name', 'server_name'],
        ) ??
        (functionMap != null
            ? _firstString(functionMap, const ['name'])
            : null) ??
        '工具调用';

    final id = _firstString(
          toolMap,
          const ['id', 'tool_call_id', 'call_id'],
        ) ??
        name;

    final arguments = toolMap['arguments'] ??
        toolMap['args'] ??
        toolMap['input'] ??
        functionMap?['arguments'] ??
        functionMap?['arguments_json'];
    final result = toolMap['result'] ??
        toolMap['output'] ??
        toolMap['response'] ??
        map['tool_result'] ??
        map['result'];

    final statusText = (toolMap['status'] ?? map['status'])?.toString();
    final hasError = toolMap['error'] != null ||
        map['error'] != null ||
        statusText == 'error' ||
        statusText == 'failed' ||
        toolMap['success'] == false;
    final isResult =
        result != null || eventName.contains('result') || statusText != null;

    final status = hasError
        ? ToolCallStatus.error
        : (isResult ? ToolCallStatus.success : ToolCallStatus.running);

    return ToolCallInfo(
      id: id,
      name: name,
      argumentsText: _jsonText(arguments),
      resultText: _jsonText(result),
      status: status,
      durationMs: _intValue(toolMap['duration_ms'] ?? toolMap['elapsed_ms']),
      error: hasError
          ? _stringValue(toolMap['error'] ?? map['error']) ?? '工具调用失败'
          : null,
    );
  }

  static _TextValue? _extractText(Map<String, dynamic> map, String eventName) {
    final delta = map['delta'];
    if (delta is String && delta.isNotEmpty) {
      return _TextValue(delta, true);
    }
    if (delta is Map) {
      final text = _stringValue(delta['content'] ?? delta['text']);
      if (text != null && text.isNotEmpty) {
        return _TextValue(text, true);
      }
    }

    final choices = map['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final choiceDelta = first['delta'];
        if (choiceDelta is Map) {
          final text = _stringValue(choiceDelta['content']);
          if (text != null && text.isNotEmpty) {
            return _TextValue(text, true);
          }
        }
        final text = _stringValue(
          first['text'] ?? first['message'] ?? first['content'],
        );
        if (text != null && text.isNotEmpty) {
          return _TextValue(text, false);
        }
      }
    }

    for (final key in const [
      'text',
      'content',
      'message',
      'plain',
      'answer',
      'output',
    ]) {
      final value = map[key];
      final text = _stringValue(value);
      if (text != null) {
        return _TextValue(text, !_isFullPayload(map, eventName));
      }
    }

    final data = map['data'];
    if (data is String) {
      return _TextValue(data, !_isFullPayload(map, eventName));
    }

    return null;
  }

  static bool _isFullPayload(Map<String, dynamic> map, String eventName) {
    if (map['full'] == true ||
        map['accumulated'] == true ||
        map['replace'] == true) {
      return true;
    }
    const fullNames = {
      'message',
      'answer',
      'final',
      'result',
      'message_done',
      'complete',
      'completed',
    };
    return fullNames.contains(eventName);
  }

  static String? _firstString(Map<String, dynamic> map, List<String> keys) {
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

  static String? _stringValue(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      return value;
    }
    if (value is num || value is bool) {
      return value.toString();
    }
    if (value is Map) {
      for (final key in const ['text', 'content', 'value', 'message']) {
        final nested = value[key];
        if (nested is String) {
          return nested;
        }
      }
    }
    return null;
  }

  static dynamic _decodeJson(dynamic value) {
    if (value is String) {
      try {
        return jsonDecode(value);
      } catch (_) {
        return null;
      }
    }
    return value;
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

  static int? _intValue(dynamic value) {
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }
}

class _TextValue {
  const _TextValue(this.text, this.isDelta);

  final String text;
  final bool isDelta;
}
