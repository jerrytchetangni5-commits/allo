import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Trois actions empilées dans la zone du pouce : répondre avec traduction
/// (principale), audio original, refuser (distincte, en garance).
class IncomingActions extends StatelessWidget {
  const IncomingActions({
    super.key,
    required this.translationReady,
    required this.onAcceptTranslated,
    required this.onAcceptOriginal,
    required this.onDecline,
  });

  final bool translationReady;
  final VoidCallback onAcceptTranslated;
  final VoidCallback onAcceptOriginal;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AlloButton(
          label: translationReady
              ? 'Répondre avec traduction'
              : 'Traduction indisponible',
          glyph: AlloGlyph.translate,
          haptic: HapticKind.medium,
          height: 60,
          onPressed: translationReady ? onAcceptTranslated : null,
        ),
        const SizedBox(height: AlloSpace.md),
        Row(
          children: [
            Expanded(
              child: AlloButton(
                label: 'Audio original',
                variant: AlloButtonVariant.outline,
                glyph: AlloGlyph.speaker,
                compact: true,
                haptic: HapticKind.medium,
                onPressed: onAcceptOriginal,
              ),
            ),
            const SizedBox(width: AlloSpace.md),
            Expanded(
              child: AlloButton(
                label: 'Refuser',
                variant: AlloButtonVariant.danger,
                glyph: AlloGlyph.hangup,
                compact: true,
                haptic: HapticKind.heavy,
                onPressed: onDecline,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
