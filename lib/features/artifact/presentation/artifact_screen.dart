import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';
import 'package:oh_my_astrbot/core/models/chat_models.dart';
import 'package:oh_my_astrbot/shared/widgets/code_block.dart';
import 'package:oh_my_astrbot/shared/widgets/common.dart';

class ArtifactScreen extends StatefulWidget {
  const ArtifactScreen({super.key, this.artifact});

  final ArtifactDocument? artifact;

  @override
  State<ArtifactScreen> createState() => _ArtifactScreenState();
}

class _ArtifactScreenState extends State<ArtifactScreen> {
  static final RegExp _headPattern = RegExp('<head>', caseSensitive: false);
  static final RegExp _htmlPattern = RegExp('<html[^>]*>', caseSensitive: false);
  static final RegExp _unsafeNamePattern = RegExp(r'[^\w一-龥-]+');

  late final WebViewController _controller;
  bool _preview = true;
  bool _webError = false;
  bool _loading = true;

  ArtifactDocument? get artifact => widget.artifact;

  @override
  void initState() {
    super.initState();
    if (artifact == null) {
      return;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url;
            if (url == 'about:blank' || url.startsWith('data:')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) {
            if (mounted) {
              setState(() => _loading = false);
            }
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() {
                _webError = true;
                _loading = false;
              });
            }
          },
        ),
      );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreview());
  }

  Future<void> _loadPreview() async {
    final document = artifact;
    if (document == null) {
      return;
    }
    final colors = AppColors.of(context);
    final background =
        Theme.of(context).brightness == Brightness.dark ? '#1A1917' : '#FFFFFF';
    final html = _buildHtml(
      document,
      background: background,
      foreground: _hex(colors.ink),
      accent: _hex(colors.accent),
      dark: Theme.of(context).brightness == Brightness.dark,
    );
    await _controller.loadHtmlString(html);
  }

  String _hex(Color color) {
    final value = color.toARGB32() & 0xFFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0')}';
  }

  String _buildHtml(
    ArtifactDocument document, {
    required String background,
    required String foreground,
    required String accent,
    required bool dark,
  }) {
    const viewport =
        '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=3">';
    final baseStyle = '''
    <style>
      html, body { margin:0; padding:0; background:$background; color:$foreground;
        font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC",system-ui,sans-serif;
        -webkit-text-size-adjust:100%; }
      body { padding:18px; box-sizing:border-box; }
      img, svg, video { max-width:100%; height:auto; }
      a { color:$accent; }
      pre { overflow:auto; }
      .mermaid { text-align:center; }
    </style>
    ''';

    if (document.isHtml) {
      final code = document.code;
      if (code.toLowerCase().contains('<html')) {
        if (code.toLowerCase().contains('<head>')) {
          return code.replaceFirst(
            _headPattern,
            '<head>$viewport$baseStyle',
          );
        }
        return code.replaceFirstMapped(
          _htmlPattern,
          (match) => '${match.group(0)}$viewport$baseStyle',
        );
      }
      return '<!doctype html><html><head>$viewport$baseStyle</head><body>$code</body></html>';
    }

    if (document.isSvg) {
      return '''
<!doctype html><html><head>$viewport$baseStyle</head>
<body style="display:flex;align-items:center;justify-content:center;min-height:90vh">
${document.code}
</body></html>''';
    }

    // Mermaid
    final theme = dark ? 'dark' : 'default';
    final escaped = document.code
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '''
<!doctype html><html><head>$viewport$baseStyle
<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
</head><body>
<pre class="mermaid">$escaped</pre>
<script>
  try {
    mermaid.initialize({ startOnLoad: true, securityLevel: 'strict', theme: '$theme' });
  } catch (e) {
    document.body.innerHTML = '<pre style="white-space:pre-wrap;font-size:12px">' + ${_jsonString(document.code)} + '</pre>';
  }
</script>
</body></html>''';
  }

  String _jsonString(String value) {
    final escaped = value
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '');
    return "'$escaped'";
  }

  Future<void> _copy() async {
    final document = artifact;
    if (document == null) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: document.code));
    if (mounted) {
      showAppSnack(context, '代码已复制');
    }
  }

  Future<void> _share() async {
    final document = artifact;
    if (document == null) {
      return;
    }
    try {
      final directory = await getTemporaryDirectory();
      final extension = switch (document.language) {
        'svg' => 'svg',
        'mermaid' => 'mmd',
        _ => 'html',
      };
      final name = '${_safeName(document.title)}.$extension';
      final file = File('${directory.path}/$name');
      await file.writeAsString(document.code);
      await Share.shareXFiles([
        XFile(file.path, mimeType: 'text/plain'),
      ]);
    } catch (error) {
      if (mounted) {
        showAppSnack(context, '导出失败：$error', error: true);
      }
    }
  }

  String _safeName(String value) {
    final cleaned = value.replaceAll(_unsafeNamePattern, '_');
    return cleaned.isEmpty ? 'artifact' : cleaned;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final document = artifact;
    if (document == null) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
          title: const Text('Artifact'),
        ),
        body: Center(
          child: Text(
            '未找到可预览的 Artifact。',
            style: TextStyle(color: colors.muted),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded, size: 21),
        ),
        title: Column(
          children: [
            Text(
              document.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const StatusDot(size: 5),
                const SizedBox(width: 4),
                Text(
                  '沙箱 · ${document.displayLanguage}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w400,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _share,
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            tooltip: '分享',
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.line),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: _Segmented(
              preview: _preview,
              onChanged: (value) => setState(() => _preview = value),
            ),
          ),
          if (_preview)
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 9),
                    child: Row(
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 13,
                          color: colors.subtle,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '沙箱预览 · 外部跳转与原生桥接已拦截',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: colors.subtle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.line),
                      ),
                      child: Stack(
                        children: [
                          WebViewWidget(controller: _controller),
                          if (_loading)
                            const Center(child: CircularProgressIndicator()),
                          if (_webError)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  '预览加载失败，请切换到源码查看。',
                                  style: TextStyle(color: colors.muted),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Expanded(
              child: SelectionArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: CodeBlock(
                    code: document.code,
                    language: document.language,
                    showHeader: false,
                  ),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: BoxDecoration(
              color: colors.bg,
              border: Border(top: BorderSide(color: colors.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    onPressed: _share,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text('导出 ${document.displayLanguage}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制代码'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.preview, required this.onChanged});

  final bool preview;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Row(
        children: [
          _tab(context, '预览', preview, () => onChanged(true)),
          _tab(context, '源码', !preview, () => onChanged(false)),
        ],
      ),
    );
  }

  Widget _tab(
      BuildContext context, String label, bool active, VoidCallback onTap) {
    final colors = AppColors.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: colors.shadow,
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? colors.ink : colors.muted,
            ),
          ),
        ),
      ),
    );
  }
}
