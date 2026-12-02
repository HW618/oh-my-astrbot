import 'package:flutter/material.dart';

/// Onboarding screen for server URL, API Key (abk_xxx), and username setup.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text('Onboarding — Connect to AstrBot OpenAPI'),
      ),
    );
  }
}
