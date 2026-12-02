import 'package:flutter/material.dart';
import 'package:oh_my_astrbot/features/sessions/presentation/sessions_drawer.dart';

/// Main Claude-style conversational workspace screen.
class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AstrBot'),
      ),
      drawer: const SessionsDrawer(),
      body: const Center(
        child: Text('Chat Workspace — Ready for SSE Streaming'),
      ),
    );
  }
}
