import 'package:flutter/material.dart';

/// Settings screen for server profiles, appearance, and API diagnostics.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: const Center(
        child: Text('Server Profiles & Preferences'),
      ),
    );
  }
}
