import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/app/theme/app_theme.dart';
import 'package:oh_my_astrbot/shared/widgets/code_block.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';
import 'package:url_launcher/url_launcher.dart';

class _StyleSheetKey {
  const _StyleSheetKey(
    this.colors,
    this.bodyColorValue,
    this.size,
    this.compact,
  );

  final AppColors colors;
  final int bodyColorValue;
  final double size;
  final bool compact;

  @override
  bool operator ==(Object other) =>
      other is _StyleSheetKey &&
      identical(colors, other.colors) &&
      bodyColorValue == other.bodyColorValue &&
      size == other.size &&
      compact == other.compact;

  @override
  int get hashCode => Object.hash(
        identityHashCode(colors),
        bodyColorValue,
        size,
        compact,
      );
}

final Map<_StyleSheetKey, MarkdownStyleSheet> _styleSheetCache = {};
final Expando<_CodeElementBuilder> _codeBuilderCache =
    Expando<_CodeElementBuilder>('code_builder_cache');

MarkdownStyleSheet _styleSheetFor(
  AppColors colors,
  Color bodyColor,
  double size,
  bool compact,
) {
  final key = _StyleSheetKey(colors, bodyColor.toARGB32(), size, compact);
  return _styleSheetCache.putIfAbsent(key, () {
    // Keep cache bounded in case arbitrary custom colors are passed.
    if (_styleSheetCache.length > 16) {
      _styleSheetCache.clear();
    }
    final baseStyle = TextStyle(
      fontSize: size,
      height: compact ? 1.6 : 1.7,
      color: bodyColor,
      fontFamilyFallback: AppTheme.sansFallback,
    );
    return MarkdownStyleSheet(
      p: baseStyle,
      pPadding: const EdgeInsets.only(bottom: 2),
      a: baseStyle.copyWith(
        color: colors.accent,
        decoration: TextDecoration.underline,
        decorationColor: colors.accent.withValues(alpha: 0.4),
      ),
      em: baseStyle.copyWith(fontStyle: FontStyle.italic),
      strong: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.ink,
      ),
      del: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
      h1: AppTheme.serif(
        size: size + 7,
        color: colors.ink,
        height: 1.3,
      ),
      h1Padding: const EdgeInsets.only(top: 6, bottom: 4),
      h2: AppTheme.serif(size: size + 5, color: colors.ink, height: 1.3),
      h2Padding: const EdgeInsets.only(top: 5, bottom: 3),
      h3: AppTheme.serif(size: size + 3, color: colors.ink, height: 1.3),
      h3Padding: const EdgeInsets.only(top: 4, bottom: 2),
      h4: baseStyle.copyWith(fontWeight: FontWeight.w700, fontSize: size + 1),
      h5: baseStyle.copyWith(fontWeight: FontWeight.w700),
      h6: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        color: colors.muted,
      ),
      code: AppTheme.mono(
        size: size - 2.4,
        color: colors.codeFg,
        height: 1.5,
      ),
      codeblockPadding: EdgeInsets.zero,
      codeblockDecoration: const BoxDecoration(color: Colors.transparent),
      blockSpacing: compact ? 8 : 11,
      listBullet: baseStyle.copyWith(
        color: colors.accent,
        fontWeight: FontWeight.w700,
      ),
      listIndent: 20,
      listBulletPadding: const EdgeInsets.only(right: 7),
      blockquote: baseStyle.copyWith(color: colors.ink2),
      blockquotePadding: const EdgeInsets.fromLTRB(13, 2, 4, 2),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(
              color: colors.accent.withValues(alpha: 0.55), width: 3),
        ),
      ),
      tableHead: baseStyle.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: size - 1,
      ),
      tableBody: baseStyle.copyWith(fontSize: size - 1),
      tableBorder: TableBorder.all(color: colors.line, width: 1),
      tableCellsPadding:
          const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      tableColumnWidth: const IntrinsicColumnWidth(),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
    );
  });
}

/// Result of splitting a markdown document into finalized prefix chunks and
/// one active trailing chunk.
class MarkdownBlockSplit {
  const MarkdownBlockSplit({
    required this.prefixChunks,
    required this.tail,
    required this.tailStart,
    required this.committedPrefix,
    this.targetChunkSize = 360,
  });

  final List<String> prefixChunks;
  final String tail;

  /// Character offset in `data` where [tail] starts.
  final int tailStart;

  /// Exact prefix `data.substring(0, tailStart)` captured when [prefixChunks]
  /// was finalized, used to validate incremental splits without re-scanning.
  final String committedPrefix;

  /// Chunk threshold used to compute this split.
  final int targetChunkSize;

  int get length => prefixChunks.length + 1;

  String chunkAt(int index) =>
      index < prefixChunks.length ? prefixChunks[index] : tail;

  List<String> get chunks => prefixChunks.isEmpty
      ? <String>[tail]
      : <String>[...prefixChunks, tail];
}

/// Splits long markdown documents into stable, self-contained chunks at safe
/// top-level block boundaries (never inside fenced code blocks, lists,
/// blockquotes, tables, or indented blocks).
///
/// During streaming, completed prefix chunks remain unchanged and skip
/// re-parsing while only the trailing active chunk updates.
List<String> splitMarkdownBlocks(String data, {int targetChunkSize = 900}) =>
    splitMarkdownBlocksWithOffset(data, targetChunkSize: targetChunkSize).chunks;

/// Splits [data] into finalized prefix chunks plus an active trailing chunk,
/// retaining the character offset so subsequent streaming appends only scan
/// the tail.
MarkdownBlockSplit splitMarkdownBlocksWithOffset(
  String data, {
  int targetChunkSize = 360,
}) {
  if (data.length <= targetChunkSize) {
    return MarkdownBlockSplit(
      prefixChunks: const [],
      tail: data,
      tailStart: 0,
      committedPrefix: '',
      targetChunkSize: targetChunkSize,
    );
  }
  // If the document might contain reference link definitions, keep it intact
  // so link resolution across sections always works.
  if (data.contains(']:')) {
    return MarkdownBlockSplit(
      prefixChunks: const [],
      tail: data,
      tailStart: 0,
      committedPrefix: '',
      targetChunkSize: targetChunkSize,
    );
  }

  final prefixChunks = <String>[];
  var chunkStart = 0;
  var lineStart = 0;
  var inFence = false;
  var fenceChar = 0;
  var fenceLength = 0;
  var prevLineWasSafe = false;
  var lastLineEmpty = false;

  final length = data.length;
  while (lineStart < length) {
    var lineEnd = data.indexOf('\n', lineStart);
    final hasNewline = lineEnd != -1;
    if (!hasNewline) {
      lineEnd = length;
    }
    var trimmedEnd = lineEnd;
    if (trimmedEnd > lineStart && data.codeUnitAt(trimmedEnd - 1) == 0x0D) {
      trimmedEnd--;
    }

    final line = data.substring(lineStart, trimmedEnd);
    final trimmedLeft = line.trimLeft();

    if (trimmedLeft.startsWith('```') || trimmedLeft.startsWith('~~~')) {
      final char = trimmedLeft.codeUnitAt(0);
      var count = 0;
      while (count < trimmedLeft.length && trimmedLeft.codeUnitAt(count) == char) {
        count++;
      }
      if (!inFence) {
        final canStartNewChunk = lastLineEmpty &&
            prevLineWasSafe &&
            (lineStart - chunkStart) >= targetChunkSize &&
            !line.startsWith(' ') &&
            !line.startsWith('\t');
        if (canStartNewChunk) {
          final slice = data.substring(chunkStart, lineStart).trimRight();
          if (slice.isNotEmpty) {
            prefixChunks.add(slice);
            chunkStart = lineStart;
          }
        }
        inFence = true;
        fenceChar = char;
        fenceLength = count;
        prevLineWasSafe = false;
      } else if (char == fenceChar &&
          count >= fenceLength &&
          trimmedLeft.substring(count).trim().isEmpty) {
        inFence = false;
        prevLineWasSafe = true;
      }
      lastLineEmpty = false;
    } else if (!inFence) {
      final isEmpty = trimmedLeft.isEmpty;
      if (isEmpty) {
        lastLineEmpty = true;
      } else {
        final canStartNewChunk = lastLineEmpty &&
            prevLineWasSafe &&
            (lineStart - chunkStart) >= targetChunkSize &&
            _isSafeChunkStart(line, trimmedLeft);
        if (canStartNewChunk) {
          final slice = data.substring(chunkStart, lineStart).trimRight();
          if (slice.isNotEmpty) {
            prefixChunks.add(slice);
            chunkStart = lineStart;
          }
        }
        lastLineEmpty = false;
        prevLineWasSafe = true;
      }
    } else {
      lastLineEmpty = false;
    }

    lineStart = hasNewline ? lineEnd + 1 : length;
  }

  final tail = data.substring(chunkStart);
  if (prefixChunks.isEmpty) {
    return MarkdownBlockSplit(
      prefixChunks: const [],
      tail: tail,
      tailStart: 0,
      committedPrefix: '',
      targetChunkSize: targetChunkSize,
    );
  }
  return MarkdownBlockSplit(
    prefixChunks: List.unmodifiable(prefixChunks),
    tail: tail,
    tailStart: chunkStart,
    committedPrefix: data.substring(0, chunkStart),
    targetChunkSize: targetChunkSize,
  );
}

/// Reuses finalized prefix chunks from [previous] and only scans from
/// [previous.tailStart] when [data] still starts with the committed prefix and
/// introduces no reference-link definitions in the appended tail.
MarkdownBlockSplit splitMarkdownBlocksIncremental(
  String data, {
  required MarkdownBlockSplit? previous,
  int targetChunkSize = 360,
}) {
  if (previous == null ||
      previous.tailStart == 0 ||
      previous.targetChunkSize != targetChunkSize) {
    return splitMarkdownBlocksWithOffset(data, targetChunkSize: targetChunkSize);
  }
  if (data.length < previous.tailStart ||
      !data.startsWith(previous.committedPrefix) ||
      data.contains(']:', previous.tailStart)) {
    return splitMarkdownBlocksWithOffset(data, targetChunkSize: targetChunkSize);
  }

  final tailInput = data.substring(previous.tailStart);
  final tailSplit =
      splitMarkdownBlocksWithOffset(tailInput, targetChunkSize: targetChunkSize);
  if (tailSplit.prefixChunks.isEmpty) {
    return MarkdownBlockSplit(
      prefixChunks: previous.prefixChunks,
      tail: tailSplit.tail,
      tailStart: previous.tailStart,
      committedPrefix: previous.committedPrefix,
      targetChunkSize: targetChunkSize,
    );
  }
  final nextTailStart = previous.tailStart + tailSplit.tailStart;
  return MarkdownBlockSplit(
    prefixChunks: List.unmodifiable([
      ...previous.prefixChunks,
      ...tailSplit.prefixChunks,
    ]),
    tail: tailSplit.tail,
    tailStart: nextTailStart,
    committedPrefix: data.substring(0, nextTailStart),
    targetChunkSize: targetChunkSize,
  );
}

bool _isSafeChunkStart(String rawLine, String trimmedLeft) {
  if (rawLine.startsWith(' ') || rawLine.startsWith('\t')) {
    return false;
  }
  if (trimmedLeft.startsWith('|') ||
      trimmedLeft.startsWith('>') ||
      _startsWithListMarker(trimmedLeft)) {
    return false;
  }
  return true;
}

bool _startsWithListMarker(String trimmedLeft) {
  if (trimmedLeft.startsWith('- ') ||
      trimmedLeft.startsWith('* ') ||
      trimmedLeft.startsWith('+ ')) {
    return true;
  }
  final dotIndex = trimmedLeft.indexOf('. ');
  if (dotIndex > 0 && dotIndex <= 4) {
    for (var i = 0; i < dotIndex; i++) {
      final c = trimmedLeft.codeUnitAt(i);
      if (c < 0x30 || c > 0x39) {
        return false;
      }
    }
    return true;
  }
  return false;
}

class MarkdownMessage extends StatefulWidget {
  const MarkdownMessage({
    super.key,
    required this.data,
    this.selectable = true,
    this.compact = false,
    this.color,
    this.fontSize,
  });

  final String data;
  final bool selectable;
  final bool compact;
  final Color? color;
  final double? fontSize;

  @override
  State<MarkdownMessage> createState() => _MarkdownMessageState();
}

class _MarkdownMessageState extends State<MarkdownMessage> {
  static const int _targetChunkSize = 360;

  /// Cached incremental split so streaming only scans the live tail.
  MarkdownBlockSplit? _lastSplit;

  /// Single memoized widget holding every finalized prefix chunk, keeping the
  /// outer Column at O(1) children regardless of message length.
  Widget? _memoizedPrefixWidget;
  List<String> _prefixChunks = const [];
  MarkdownStyleSheet? _prefixStyleSheet;
  _CodeElementBuilder? _prefixCodeBuilder;
  bool _prefixSelectable = true;
  bool _prefixCompact = false;

  static bool _sameChunks(List<String> a, List<String> b) {
    if (identical(a, b)) {
      return true;
    }
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bodyColor = widget.color ?? colors.ink;
    final size = widget.fontSize ?? (widget.compact ? 13.5 : 15.2);
    final styleSheet = _styleSheetFor(colors, bodyColor, size, widget.compact);
    final codeBuilder =
        _codeBuilderCache[colors] ??= _CodeElementBuilder(colors: colors);

    final split = _lastSplit = splitMarkdownBlocksIncremental(
      widget.data,
      previous: _lastSplit,
      targetChunkSize: _targetChunkSize,
    );
    if (split.prefixChunks.isEmpty) {
      _memoizedPrefixWidget = null;
      _prefixChunks = const [];
      return _MarkdownChunk(
        data: split.tail,
        selectable: widget.selectable,
        styleSheet: styleSheet,
        codeBuilder: codeBuilder,
        colors: colors,
      );
    }

    final prefix = split.prefixChunks;
    final gap = widget.compact ? 8.0 : 11.0;
    if (_memoizedPrefixWidget == null ||
        !identical(styleSheet, _prefixStyleSheet) ||
        !identical(codeBuilder, _prefixCodeBuilder) ||
        widget.selectable != _prefixSelectable ||
        widget.compact != _prefixCompact ||
        !_sameChunks(prefix, _prefixChunks)) {
      _prefixStyleSheet = styleSheet;
      _prefixCodeBuilder = codeBuilder;
      _prefixSelectable = widget.selectable;
      _prefixCompact = widget.compact;
      _prefixChunks = prefix;
      _memoizedPrefixWidget = RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < prefix.length; index++) ...[
              if (index > 0) SizedBox(height: gap),
              _MarkdownChunk(
                key: ValueKey<int>(index),
                data: prefix[index],
                selectable: widget.selectable,
                styleSheet: styleSheet,
                codeBuilder: codeBuilder,
                colors: colors,
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _memoizedPrefixWidget!,
        SizedBox(height: gap),
        RepaintBoundary(
          key: ValueKey<int>(prefix.length),
          child: _MarkdownChunk(
            data: split.tail,
            selectable: widget.selectable,
            styleSheet: styleSheet,
            codeBuilder: codeBuilder,
            colors: colors,
          ),
        ),
      ],
    );
  }
}

/// Renders one pre-split markdown chunk using the shared cached stylesheet and
/// code builder. Used by virtualized sliver lists for long assistant messages.
class MarkdownChunkView extends StatelessWidget {
  const MarkdownChunkView({
    super.key,
    required this.data,
    this.selectable = false,
    this.compact = false,
    this.color,
    this.fontSize,
  });

  final String data;
  final bool selectable;
  final bool compact;
  final Color? color;
  final double? fontSize;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bodyColor = color ?? colors.ink;
    final size = fontSize ?? (compact ? 13.5 : 15.2);
    final styleSheet = _styleSheetFor(colors, bodyColor, size, compact);
    final codeBuilder =
        _codeBuilderCache[colors] ??= _CodeElementBuilder(colors: colors);
    return _MarkdownChunk(
      data: data,
      selectable: selectable,
      styleSheet: styleSheet,
      codeBuilder: codeBuilder,
      colors: colors,
    );
  }
}

class _MarkdownChunk extends StatefulWidget {
  const _MarkdownChunk({
    super.key,
    required this.data,
    required this.selectable,
    required this.styleSheet,
    required this.codeBuilder,
    required this.colors,
  });

  final String data;
  final bool selectable;
  final MarkdownStyleSheet styleSheet;
  final _CodeElementBuilder codeBuilder;
  final AppColors colors;

  @override
  State<_MarkdownChunk> createState() => _MarkdownChunkState();
}

class _MarkdownChunkState extends State<_MarkdownChunk> {
  Widget? _cached;

  @override
  void didUpdateWidget(covariant _MarkdownChunk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data != oldWidget.data ||
        widget.selectable != oldWidget.selectable ||
        widget.styleSheet != oldWidget.styleSheet ||
        !identical(widget.colors, oldWidget.colors)) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _cached ??= MarkdownBody(
      data: widget.data,
      selectable: widget.selectable,
      styleSheet: widget.styleSheet,
      builders: {'code': widget.codeBuilder},
      onTapLink: (text, href, title) => _openLink(context, href),
      sizedImageBuilder: (config) =>
          _buildImage(context, widget.colors, config.uri, config.alt),
    );
  }

  Future<void> _openLink(BuildContext context, String? href) async {
    final value = href?.trim();
    if (value == null || value.isEmpty) {
      return;
    }
    final uri = Uri.tryParse(value);
    if (uri == null) {
      return;
    }
    if (!const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      showAppSnack(context, '无法打开该链接', error: true);
    }
  }

  Widget _buildImage(
    BuildContext context,
    AppColors colors,
    Uri uri,
    String? alt,
  ) {
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return Builder(
        builder: (imgContext) {
          final width = MediaQuery.maybeSizeOf(imgContext)?.width ?? 400.0;
          final dpr = MediaQuery.maybeDevicePixelRatioOf(imgContext) ?? 2.0;
          final cacheWidth = (width * dpr).round().clamp(320, 1440);
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              uri.toString(),
              fit: BoxFit.contain,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              errorBuilder: (context, error, stackTrace) => Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  alt ?? '图片加载失败',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ),
            ),
          );
        },
      );
    }
    return Text(alt ?? uri.toString());
  }
}

class _CodeElementBuilder extends MarkdownElementBuilder {
  _CodeElementBuilder({required this.colors});

  final AppColors colors;

  @override
  Widget? visitElementAfter(md.Element element, TextStyle? preferredStyle) {
    final text = element.textContent;
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }
    final isBlock =
        element.attributes.containsKey('class') || text.contains('\n');
    if (!isBlock) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: colors.surfaceSoft,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          text,
          style: AppTheme.mono(
            size: 12.3,
            color: colors.accentDeep,
            height: 1.45,
          ),
        ),
      );
    }
    final rawClass = element.attributes['class'] ?? '';
    final language = rawClass.replaceFirst('language-', '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: CodeBlock(code: text, language: language),
    );
  }
}
