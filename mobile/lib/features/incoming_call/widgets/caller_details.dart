import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Langue de l'appelant et langue que l'utilisateur entendra, séparées
/// par un filet vertical.
class LanguagePair extends StatelessWidget {
  const LanguagePair({super.key, required this.call});

  final IncomingCall call;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Il parle ${call.caller.language.frenchName}. '
          'Vous entendrez en ${call.targetLanguage.frenchName}.',
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: _Block(
                label: 'Il parle',
                value: call.caller.language.nativeName,
              ),
            ),
            const SizedBox(width: AlloSpace.lg),
            Container(width: 1, height: 40, color: AlloColors.lineStrong),
            const SizedBox(width: AlloSpace.lg),
            Flexible(
              child: _Block(
                label: 'Vous entendrez',
                value: call.targetLanguage.nativeName,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          style: AlloText.label.copyWith(color: AlloColors.mist),
        ),
        const SizedBox(height: AlloSpace.xs),
        Text(value, textAlign: TextAlign.center, style: AlloText.title),
      ],
    );
  }
}

/// « Traduction vocale prête » ou message d'indisponibilité.
class TranslationBadge extends StatelessWidget {
  const TranslationBadge({super.key, required this.ready});

  final bool ready;

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return Text(
        'Traduction vocale indisponible pour cet appel : audio original seulement.',
        textAlign: TextAlign.center,
        style: AlloText.label.copyWith(color: AlloColors.stone),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AlloRadius.pill),
        border: Border.all(color: AlloColors.verdigris.fade(0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AlloSpace.lg,
          vertical: AlloSpace.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AlloIcon(AlloGlyph.check, size: 18, color: AlloColors.verdigris),
            const SizedBox(width: AlloSpace.sm),
            Flexible(
              child: Text(
                'Traduction vocale prête',
                style: AlloText.label.copyWith(color: AlloColors.verdigris),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
