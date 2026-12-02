import 'package:flutter/material.dart';

/// Slide-over drawer for browsing, searching, and managing chat sessions.
class SessionsDrawer extends StatelessWidget {
  const SessionsDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return const Drawer(
      child: SafeArea(
        child: Center(
          child: Text('Sessions History'),
        ),
      ),
    );
  }
}
