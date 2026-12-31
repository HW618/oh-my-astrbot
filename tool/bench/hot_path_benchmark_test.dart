// Manual hot-path benchmark. Run with:
//   flutter test tool/bench/hot_path_benchmark_test.dart
//
// It prints per-operation timings for the paths the chat UI runs while a reply
// streams in. Timings come from the debug VM, so compare runs on the same
// machine rather than reading them as production frame budgets. Assertions
// only guard correctness, which keeps the suite stable on slow CI machines.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oh_my_astrbot/core/models/activity_display.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/core/network/chat_history_parser.dart';
import 'package:oh_my_astrbot/features/chat/presentation/widgets/message_view.dart';
import 'package:oh_my_astrbot/shared/widgets/markdown_message.dart';

String _longAnswer(int sections) {
  final buffer = StringBuffer();
  for (var i = 0; i < sections; i++) {
    buffer.writeln('## Section $i');
    buffer.writeln();
    buffer.writeln(
      'Paragraph $i explains the streaming render path with enough words to '
      'wrap across several lines on a phone screen so layout work is realistic. '
      'It also links to [the docs](https://example.com/$i) and quotes `code`.',
    );
    buffer.writeln();
    buffer.writeln('```dart');
    buffer.writeln('final value = $i;');
    buffer.writeln('```');
    buffer.writeln();
  }
  return buffer.toString();
}

Map<String, dynamic> _sessionPayload(int messages) => {
      'session': {'id': 's1', 'title': 'Bench'},
      'messages': [
        for (var i = 0; i < messages; i++)
          {
            'id': 'm$i',
            'role': i.isEven ? 'user' : 'assistant',
            'content': 'Message $i with some text and a little more.',
            'created_at': DateTime(2026, 12, 9, 10, 0, i % 60).toIso8601String(),
          },
      ],
    };

double _medianMs(List<int> micros) {
  final sorted = [...micros]..sort();
  return sorted[sorted.length ~/ 2] / 1000.0;
}

double _meanMs(List<int> micros) =>
    micros.reduce((a, b) => a + b) / micros.length / 1000.0;

void main() {
  test('benchmark: splitMarkdownBlocks on a growing answer', () {
    final doc = _longAnswer(40); // ~10k chars
    final samples = <int>[];
    for (var i = 0; i < 5; i++) {
      splitMarkdownBlocks(doc);
    }
    for (var i = 0; i < 40; i++) {
      final watch = Stopwatch()..start();
      splitMarkdownBlocks(doc);
      watch.stop();
      samples.add(watch.elapsedMicroseconds);
    }
    // ignore: avoid_print
    print('BENCH splitMarkdownBlocks(${doc.length} chars): '
        '${_medianMs(samples).toStringAsFixed(3)} ms/call');
    expect(splitMarkdownBlocks(doc).length, greaterThan(1));
  });

  test('benchmark: ChatHistoryParser.parseSession', () {
    final payload = _sessionPayload(500);
    final samples = <int>[];
    for (var i = 0; i < 2; i++) {
      ChatHistoryParser.parseSession(payload);
    }
    for (var i = 0; i < 8; i++) {
      final watch = Stopwatch()..start();
      ChatHistoryParser.parseSession(payload);
      watch.stop();
      samples.add(watch.elapsedMicroseconds);
    }
    // ignore: avoid_print
    print('BENCH parseSession(500 messages): '
        '${_medianMs(samples).toStringAsFixed(3)} ms/call');
    expect(ChatHistoryParser.parseSession(payload).messages, hasLength(500));
  });

  testWidgets('benchmark: streaming bubble growth, markdown vs plain',
      (tester) async {
    Future<void> measure(ChatRole role) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final createdAt = DateTime(2026, 12, 9, 10);
      ChatMessage message(String text) => ChatMessage(
            id: 'stream',
            role: role,
            parts: [TextPart(text)],
            createdAt: createdAt,
            streaming: true,
          );
      Widget build(ChatMessage value) => MaterialApp(
            home: Scaffold(
              body: MessageListView(
                messages: [value],
                scrollController: controller,
                activityDisplay: ActivityDisplay.autoCollapse,
              ),
            ),
          );

      final paragraph = _longAnswer(1);
      var text = '';
      await tester.pumpWidget(build(message(text)));
      final samples = <int, List<int>>{};
      for (var frame = 0; frame < 160; frame++) {
        text += paragraph;
        final watch = Stopwatch()..start();
        await tester.pumpWidget(build(message(text)));
        watch.stop();
        (samples[text.length ~/ 10000] ??= []).add(watch.elapsedMicroseconds);
      }
      for (final entry in samples.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key))) {
        // ignore: avoid_print
        print('BENCH ${role.name} ~${entry.key * 10}-${(entry.key + 1) * 10}k '
            'chars: ${_meanMs(entry.value).toStringAsFixed(3)} ms/frame');
      }
    }

    await measure(ChatRole.assistant);
    await measure(ChatRole.user);
  });

  test('benchmark: incremental split, artifact scan, and preview formatting',
      () {
    final paragraph = _longAnswer(1);
    final growing = StringBuffer();
    MarkdownBlockSplit? prev;
    final fullSamples = <int>[];
    final incSamples = <int>[];
    for (var i = 0; i < 200; i++) {
      growing.write(paragraph);
      final current = growing.toString();
      if (i >= 160) {
        final w1 = Stopwatch()..start();
        splitMarkdownBlocks(current, targetChunkSize: 360);
        w1.stop();
        fullSamples.add(w1.elapsedMicroseconds);

        final w2 = Stopwatch()..start();
        prev = splitMarkdownBlocksIncremental(
          current,
          previous: prev,
          targetChunkSize: 360,
        );
        w2.stop();
        incSamples.add(w2.elapsedMicroseconds);
      } else {
        prev = splitMarkdownBlocksIncremental(
          current,
          previous: prev,
          targetChunkSize: 360,
        );
      }
    }
    final largeDoc = growing.toString();
    // ignore: avoid_print
    print('BENCH splitMarkdownBlocks(${largeDoc.length} chars): '
        '${_medianMs(fullSamples).toStringAsFixed(3)} ms/call');
    // ignore: avoid_print
    print('BENCH splitMarkdownBlocksIncremental(${largeDoc.length} chars): '
        '${_medianMs(incSamples).toStringAsFixed(3)} ms/call');

    final artifactSamples = <int>[];
    for (var i = 0; i < 20; i++) {
      final w = Stopwatch()..start();
      ArtifactDocument.extractFromMarkdown(largeDoc, messageId: 'b');
      w.stop();
      artifactSamples.add(w.elapsedMicroseconds);
    }
    // ignore: avoid_print
    print('BENCH extractFromMarkdown(${largeDoc.length} chars): '
        '${_medianMs(artifactSamples).toStringAsFixed(3)} ms/call');

    final previews = List.generate(
      500,
      (i) => '## Title ${i % 50} **bold** [link](https://example.com/$i) `code`',
    );
    final previewWatch = Stopwatch()..start();
    for (final preview in previews) {
      ChatHistoryParser.plainPreviewText(preview);
    }
    previewWatch.stop();
    // ignore: avoid_print
    print('BENCH plainPreviewText(500 previews, repeated): '
        '${(previewWatch.elapsedMicroseconds / 1000.0).toStringAsFixed(3)} ms');

    expect(prev?.chunks, splitMarkdownBlocks(largeDoc, targetChunkSize: 360));
  });
}
