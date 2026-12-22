import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';
import 'package:allo/features/onboarding/providers/onboarding_controller.dart';
import 'package:allo/features/onboarding/widgets/onboarding_step_scaffold.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_dialog.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/language_selector.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// Étape 3 : aperçu de la voix synthétisée en FR / EN / ES, lecteur,
/// validation du profil, ré-enregistrement et révocation du consentement.
class PreviewStep extends ConsumerWidget {
  const PreviewStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language =
        ref.watch(onboardingProvider.select((s) => s.previewLanguage));
    final status = ref.watch(onboardingProvider.select((s) => s.previewStatus));
    final clip = ref.watch(onboardingProvider.select((s) => s.previewClip));
    final submitting = ref.watch(onboardingProvider.select((s) => s.submitting));
    final notice = ref.watch(onboardingProvider.select((s) => s.notice));
    final controller = ref.read(onboardingProvider.notifier);

    return OnboardingStepScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Votre voix, dans leur langue', style: AlloText.display),
          const SizedBox(height: AlloSpace.md),
          Text(
            'Choisissez une langue pour entendre l’aperçu.',
            style: AlloText.body.copyWith(color: AlloColors.stone),
          ),
          const SizedBox(height: AlloSpace.xl),
          LanguageSelector(
            selected: language,
            onChanged: controller.selectPreviewLanguage,
            semanticLabel: 'Langue de l’aperçu',
          ),
          const SizedBox(height: AlloSpace.xl),
          _SampleText(status: status, clip: clip, language: language),
          const SizedBox(height: AlloSpace.xl),
          const _PlayerBar(),
          const SizedBox(height: AlloSpace.md),
          if (clip != null && !clip.hasSound)
            Text(
              'Aperçu muet : aucun échantillon audio n’est disponible. '
                  'Réenregistrez pour entendre votre voix.',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            )
          else if (clip != null)
            _EffectNote(clip: clip),
          if (clip != null && clip.hasSound)
            Padding(
              padding: const EdgeInsets.only(top: AlloSpace.sm),
              child: Text(
                'Vous entendez votre enregistrement, à sa vitesse et à sa '
                'hauteur d’origine. La synthèse multilingue n’est pas encore '
                'branchée : la langue change le texte, pas la voix.',
                style: AlloText.caption.copyWith(color: AlloColors.mist),
              ),
            ),
          if (notice != null) ...[
            const SizedBox(height: AlloSpace.lg),
            Semantics(
              liveRegion: true,
              child: Text(
                notice,
                style: AlloText.body.copyWith(color: AlloColors.madderSoft),
              ),
            ),
          ],
          const SizedBox(height: AlloSpace.xl),
          const Divider(),
          const SizedBox(height: AlloSpace.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: AlloButton(
              label: 'Révoquer mon consentement',
              variant: AlloButtonVariant.quiet,
              expand: false,
              onPressed: () async {
                final confirmed = await showAlloConfirm(
                  context,
                  title: 'Supprimer votre profil vocal ?',
                  body: 'Votre consentement sera retiré et la suppression de '
                      'votre profil vocal sera demandée. Vous pourrez '
                      'recommencer quand vous voulez.',
                  confirmLabel: 'Supprimer mon profil',
                  destructive: true,
                );
                if (confirmed) await controller.revokeAndDelete();
              },
            ),
          ),
        ],
      ),
      actions: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AlloButton(
            label: 'Valider mon profil vocal',
            loading: submitting,
            haptic: HapticKind.medium,
            onPressed: controller.validateProfile,
          ),
          const SizedBox(height: AlloSpace.sm),
          AlloButton(
            label: 'Réenregistrer',
            variant: AlloButtonVariant.outline,
            glyph: AlloGlyph.restart,
            onPressed: submitting ? null : controller.rerecord,
          ),
        ],
      ),
    );
  }
}

/// Dit ce que le ton de la voix a donné, sans laisser croire que l'aperçu est
/// déformé : il ne l'est plus.
class _EffectNote extends StatelessWidget {
  const _EffectNote({required this.clip});

  final PreviewClip clip;

  @override
  Widget build(BuildContext context) {
    final intensity = clip.toneExpressivity.clamp(0.0, 1.0);
    final constant = intensity < 0.2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AlloIcon(
              constant ? AlloGlyph.lines : AlloGlyph.voice,
              size: 16,
              color: constant ? AlloColors.mist : AlloColors.amber,
            ),
            const SizedBox(width: AlloSpace.sm),
            Expanded(
              child: Text(
                constant
                    ? 'Ton constant mesuré : rien n’est ajouté à votre voix.'
                    : 'Ton ${clip.toneLabel} mesuré : votre voix est restituée '
                        'telle quelle.',
                style: AlloText.caption.copyWith(
                  color: constant ? AlloColors.mist : AlloColors.amber,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AlloSpace.xs),
        Row(
          children: [
            Expanded(
              child: ThreadProgress(
                value: intensity,
                semanticLabel: 'Expressivité mesurée de la voix',
              ),
            ),
            const SizedBox(width: AlloSpace.sm),
            Text(
              '${(intensity * 100).round()} %',
              style: AlloText.caption.copyWith(color: AlloColors.stone),
            ),
          ],
        ),
      ],
    );
  }
}

class _SampleText extends StatelessWidget {
  const _SampleText({
    required this.status,
    required this.clip,
    required this.language,
  });

  final PreviewStatus status;
  final PreviewClip? clip;
  final Language language;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    switch (status) {
      case PreviewStatus.loading:
        child = Column(
          key: const ValueKey<String>('loading'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Préparation de l’aperçu…',
              style: AlloText.quote.copyWith(color: AlloColors.mist),
            ),
            const SizedBox(height: AlloSpace.md),
            const SizedBox(width: 120, child: ThreadProgress()),
          ],
        );
      case PreviewStatus.failed:
        child = Text(
          'L’aperçu n’a pas pu être préparé. Touchez lire pour réessayer.',
          key: const ValueKey<String>('failed'),
          style: AlloText.body.copyWith(color: AlloColors.madderSoft),
        );
      case PreviewStatus.ready:
      case PreviewStatus.playing:
      case PreviewStatus.paused:
        child = Text(
          clip?.sampleText ?? '',
          key: ValueKey<String>('text-${language.code}'),
          style: AlloText.quote,
        );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 150),
      child: AnimatedSwitcher(
        duration: context.motion(AlloMotion.base),
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: Align(alignment: Alignment.topLeft, child: child),
      ),
    );
  }
}

class _PlayerBar extends ConsumerWidget {
  const _PlayerBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(onboardingProvider.select((s) => s.previewStatus));
    final clip = ref.watch(onboardingProvider.select((s) => s.previewClip));
    final position =
        ref.watch(onboardingProvider.select((s) => s.previewPosition));
    final controller = ref.read(onboardingProvider.notifier);

    final playing = status == PreviewStatus.playing;
    final total = clip?.duration ?? Duration.zero;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final enabled = status != PreviewStatus.loading;

    return Row(
      children: [
        Pressable(
          onPressed: enabled ? controller.togglePreview : null,
          semanticLabel:
              playing ? 'Mettre en pause l’aperçu' : 'Lire l’aperçu',
          haptic: HapticKind.light,
          minSize: 56,
          child: AnimatedContainer(
            duration: context.motion(AlloMotion.quick),
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: enabled ? AlloColors.amber : AlloColors.ash,
            ),
            child: AlloIcon(
              playing ? AlloGlyph.pause : AlloGlyph.play,
              size: 24,
              color: enabled ? AlloColors.ink : AlloColors.mist,
              strokeWidth: 1.8,
            ),
          ),
        ),
        const SizedBox(width: AlloSpace.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ThreadProgress(
                value: progress,
                semanticLabel: 'Progression de l’aperçu',
              ),
              const SizedBox(height: AlloSpace.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    label: 'Durée écoulée',
                    value: spokenDuration(position),
                    child: ExcludeSemantics(
                      child: Text(formatClock(position), style: AlloText.timer),
                    ),
                  ),
                  Semantics(
                    label: 'Durée totale',
                    value: spokenDuration(total),
                    child: ExcludeSemantics(
                      child: Text(
                        formatClock(total),
                        style: AlloText.timer.copyWith(color: AlloColors.mist),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
