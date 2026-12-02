import 'package:flutter/material.dart';

/// Bottom sheet for switching active Persona and Provider/Model.
class PersonaModelSelectorSheet extends StatelessWidget {
  const PersonaModelSelectorSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return const SafeArea(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Text('Select Persona / Model'),
      ),
    );
  }
}
