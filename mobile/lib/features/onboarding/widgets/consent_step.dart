import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/onboarding/providers/onboarding_controller.dart';
import 'package:allo/features/onboarding/widgets/onboarding_step_scaffold.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Étape 1 : consentement vocal. Quatre points courts, une case à cocher
/// obligatoire, aucun jargon juridique.
class ConsentStep extends ConsumerWidget {
  const ConsentStep({super.key});

  static const List<(String, String)> _points = [
    (
      'Votre voix, et seulement la vôtre',
      'Allo enregistre quelques phrases lues par vous pour créer votre profil vocal.',
    ),
    (
      'Pour parler dans votre voix',
      'Ce profil permet de restituer vos traductions avec votre propre timbre.',
    ),
    (
      'Un usage limité',
      'Il ne sert qu’aux fonctions d’Allo que vous activez, jamais à autre chose.',
    ),
    (
      'Vous gardez la main',
      'Vous pouvez retirer votre consentement et demander la suppression de votre profil à tout moment.',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consent = ref.watch(onboardingProvider.select((s) => s.consent));
    final notice = ref.watch(onboardingProvider.select((s) => s.notice));
    final controller = ref.read(onboardingProvider.notifier);

    return OnboardingStepScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notice != null) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                notice,
                style: AlloText.body.copyWith(color: AlloColors.stone),
              ),
            ),
            const SizedBox(height: AlloSpace.lg),
            const Divider(),
            const SizedBox(height: AlloSpace.lg),
          ],
          Text('Votre voix, avec votre accord', style: AlloText.display),
          const SizedBox(height: AlloSpace.md),
          Text(
            'Pour traduire dans votre voix, Allo doit d’abord la connaître.',
            style: AlloText.bodyLarge.copyWith(color: AlloColors.stone),
          ),
          const SizedBox(height: AlloSpace.xl),
          for (var i = 0; i < _points.length; i++) ...[
            if (i == 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AlloSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_points[i].$1, style: AlloText.heading),
                  const SizedBox(height: AlloSpace.xs),
                  Text(
                    _points[i].$2,
                    style: AlloText.body.copyWith(color: AlloColors.stone),
                  ),
                ],
              ),
            ),
            const Divider(),
          ],
          const SizedBox(height: AlloSpace.lg),
          _ConsentCheck(value: consent, onChanged: controller.setConsent),
        ],
      ),
      actions: AlloButton(
        label: 'Continuer',
        onPressed: consent ? controller.next : null,
      ),
    );
  }
}

class _ConsentCheck extends StatelessWidget {
  const _ConsentCheck({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  static const String _text =
      'J’ai compris et je consens à la création de mon profil vocal à partir de ma voix.';

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: () => onChanged(!value),
      semanticLabel: _text,
      toggled: value,
      focusRadius: AlloRadius.sm,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedContainer(
            duration: context.motion(AlloMotion.quick),
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: value ? AlloColors.amber : Colors.transparent,
              borderRadius: BorderRadius.circular(AlloRadius.sm),
              border: Border.all(
                color: value ? AlloColors.amber : AlloColors.lineStrong,
              ),
            ),
            child: value
                ? const Center(
                    child: AlloIcon(
                      AlloGlyph.check,
                      size: 16,
                      color: AlloColors.ink,
                      strokeWidth: 2,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: AlloSpace.md),
          Expanded(child: Text(_text, style: AlloText.bodyLarge)),
        ],
      ),
    );
  }
}
