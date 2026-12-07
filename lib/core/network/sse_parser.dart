import 'dart:async';
import 'dart:convert';

/// A single Server-Sent Event frame.
class SseEvent {
  const SseEvent({this.event, required this.data, this.id});

  final String? event;
  final String data;
  final String? id;

  bool get isDone => data.trim() == '[DONE]';
}

/// Tolerant SSE parser for `text/event-stream` responses.
///
/// Handles comments, multi-line `data:` fields, CRLF, and servers that emit
/// bare JSON lines without SSE framing.
class SseParser {
  static Stream<SseEvent> parse(Stream<List<int>> bytes) {
    final controller = StreamController<SseEvent>();
    late StreamSubscription<String> subscription;

    String? eventName;
    String? eventId;
    final dataLines = <String>[];

    void dispatch() {
      if (dataLines.isEmpty) {
        eventName = null;
        eventId = null;
        return;
      }
      final data = dataLines.join('\n');
      controller.add(SseEvent(event: eventName, data: data, id: eventId));
      dataLines.clear();
      eventName = null;
      eventId = null;
    }

    subscription =
        utf8.decoder.bind(bytes).transform(const LineSplitter()).listen(
              (line) {
                if (line.isEmpty) {
                  dispatch();
                  return;
                }
                if (line.startsWith(':')) {
                  return;
                }
                if (line.startsWith('event:')) {
                  eventName = line.substring(6).trim();
                  return;
                }
                if (line.startsWith('id:')) {
                  eventId = line.substring(3).trim();
                  return;
                }
                if (line.startsWith('data:')) {
                  var value = line.substring(5);
                  if (value.startsWith(' ')) {
                    value = value.substring(1);
                  }
                  dataLines.add(value);
                  return;
                }
                if (line.startsWith('retry:')) {
                  return;
                }
                final trimmed = line.trim();
                if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
                  if (dataLines.isNotEmpty) {
                    dispatch();
                  }
                  controller.add(
                      SseEvent(event: eventName, data: trimmed, id: eventId));
                }
              },
              onError: controller.addError,
              onDone: () {
                dispatch();
                controller.close();
              },
              cancelOnError: false,
            );

    controller.onCancel = () => subscription.cancel();
    return controller.stream;
  }

  /// Convenience helper used by tests: parses a pre-split list of lines.
  static List<SseEvent> parseLines(Iterable<String> lines) {
    final events = <SseEvent>[];
    String? eventName;
    final dataLines = <String>[];

    void dispatch() {
      if (dataLines.isEmpty) {
        eventName = null;
        return;
      }
      events.add(SseEvent(event: eventName, data: dataLines.join('\n')));
      dataLines.clear();
      eventName = null;
    }

    for (final line in lines) {
      if (line.isEmpty) {
        dispatch();
        continue;
      }
      if (line.startsWith(':')) {
        continue;
      }
      if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
        continue;
      }
      if (line.startsWith('data:')) {
        var value = line.substring(5);
        if (value.startsWith(' ')) {
          value = value.substring(1);
        }
        dataLines.add(value);
        continue;
      }
      final trimmed = line.trim();
      if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
        dispatch();
        events.add(SseEvent(event: eventName, data: trimmed));
      }
    }
    dispatch();
    return events;
  }
}
