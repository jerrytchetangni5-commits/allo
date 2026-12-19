import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Gabarit d'une étape : contenu défilant (pour les grands textes système)
/// et actions fixées en bas, à portée du pouce.
class OnboardingStepScaffold extends StatelessWidget {
  const OnboardingStepScaffold({
    super.key,
    required this.body,
    required this.actions,
  });

  final Widget body;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AlloSpace.gutter,
              AlloSpace.lg,
              AlloSpace.gutter,
              AlloSpace.lg,
            ),
            child: body,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.gutter,
            AlloSpace.sm,
            AlloSpace.gutter,
            AlloSpace.xl,
          ),
          child: actions,
        ),
      ],
    );
  }
}
