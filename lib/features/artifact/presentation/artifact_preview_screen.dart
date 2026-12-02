import 'package:flutter/material.dart';

/// Sandboxed WebView preview for HTML, SVG, and Mermaid artifacts.
class ArtifactPreviewScreen extends StatelessWidget {
  const ArtifactPreviewScreen({
    super.key,
    required this.title,
    required this.content,
  });

  final String title;
  final String content;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(
        child: Text('Artifact Sandbox Preview'),
      ),
    );
  }
}
