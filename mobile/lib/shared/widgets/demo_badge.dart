import 'package:flutter/material.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/theme/app_theme.dart';

/// Étiquette « Démonstration » : affichée seulement en mode démo, pour qu'une
/// simulation ne soit jamais prise pour une vraie opération backend.
class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    if (!AlloConfig.isDemo) return const SizedBox.shrink();
    return Semantics(
      label: 'Mode démonstration : données fictives',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AlloSpace.md,
            vertical: AlloSpace.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AlloRadius.pill),
            border: Border.all(color: AlloColors.amber.fade(0.6)),
          ),
          child: Text(
            'Démonstration',
            style: AlloText.caption.copyWith(color: AlloColors.amber),
          ),
        ),
      ),
    );
  }
}
