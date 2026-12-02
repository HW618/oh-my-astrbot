import 'package:flutter/material.dart';

/// Lightweight AstrBot operations panel (Bots, MCP/Plugins, IM proactive push).
class OpsPanelScreen extends StatelessWidget {
  const OpsPanelScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AstrBot Ops')),
      body: const Center(
        child: Text('Bots, Plugins, MCP & IM Message Panel'),
      ),
    );
  }
}
