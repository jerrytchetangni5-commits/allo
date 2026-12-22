import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/providers.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';
import 'package:allo/features/onboarding/providers/onboarding_controller.dart';
import 'package:allo/features/onboarding/widgets/onboarding_step_scaffold.dart';
import 'package:allo/features/onboarding/widgets/reading_guide.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/thread_progress.dart';
import 'package:allo/shared/widgets/voice_thread.dart';

/// Étape 2 : studio vocal minimaliste. Texte guidé, faisceau audio,
/// chronomètre au dixième, états prêt / enregistrement / pause / traitement /
/// validé / erreur.
class RecordingStep extends ConsumerWidget {
  const RecordingStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(onboardingProvider.select((s) => s.phase));
    final fault = ref.watch(onboardingProvider.select((s) => s.fault));
    final voice = ref.watch(voiceProfileServiceProvider);

    final mode = switch (phase) {
      RecordingPhase.recording => VoiceStreamMode.speaking,
      RecordingPhase.processing => VoiceStreamMode.processing,
      _ => VoiceStreamMode.silent,
    };

    return OnboardingStepScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Lisez à voix haute', style: AlloText.display),
          const SizedBox(height: AlloSpace.md),
          Semantics(
            liveRegion: true,
            child: Text(
              _instruction(phase, fault),
              style: AlloText.body.copyWith(
                color: phase == RecordingPhase.error
                    ? AlloColors.madderSoft
                    : AlloColors.stone,
              ),
            ),
          ),
          const SizedBox(height: AlloSpace.xl),
          Consumer(
            builder: (context, ref, _) {
              // Le texte avance avec la voix, pas avec l'horloge : on passe le
              // temps de parole réellement détecté par le micro.
              final voiced = ref
                  .watch(onboardingProvider.select((s) => s.voicedElapsed));
              return ReadingGuide(
                lines: DemoData.readingScript,
                elapsed: voiced,
                active: phase == RecordingPhase.recording ||
                    phase == RecordingPhase.paused,
              );
            },
          ),
          Consumer(
            builder: (context, ref, _) {
              if (phase != RecordingPhase.recording &&
                  phase != RecordingPhase.paused) {
                return const SizedBox.shrink();
              }
              final speaking = ref
                  .watch(onboardingProvider.select((s) => s.voiceActive));
              return Padding(
                padding: const EdgeInsets.only(top: AlloSpace.sm),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: speaking ? AlloColors.amber : AlloColors.mist,
                      ),
                    ),
                    const SizedBox(width: AlloSpace.sm),
                    Flexible(
                      child: Text(
                        speaking
                            ? 'Votre voix fait avancer le texte'
                            : 'Texte en attente de votre voix',
                        style: AlloText.caption.copyWith(
                          color: speaking ? AlloColors.amber : AlloColors.mist,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AlloSpace.xl),
          SizedBox(
            height: 120,
            child: VoiceBundle(
              source: voice.levels,
              mode: mode,
              color: AlloColors.bone,
            ),
          ),
          if (voice.isSimulated)
            Padding(
              padding: const EdgeInsets.only(top: AlloSpace.xs),
              child: Text(
                'Niveaux audio simulés (mode démonstration)',
                style: AlloText.caption.copyWith(color: AlloColors.mist),
              ),
            ),
          const SizedBox(height: AlloSpace.lg),
          const _TimerPanel(),
        ],
      ),
      actions: _RecordingActions(phase: phase),
    );
  }

  static String _instruction(RecordingPhase phase, RecordingFault? fault) {
    switch (phase) {
      case RecordingPhase.ready:
        return 'Installez-vous au calme, puis lisez le texte à votre rythme.';
      case RecordingPhase.recording:
        return 'Continuez naturellement : les mots défilent avec vous.';
      case RecordingPhase.paused:
        return 'Enregistrement en pause. Reprenez quand vous voulez.';
      case RecordingPhase.processing:
        return 'Envoi et analyse de votre voix…';
      case RecordingPhase.validated:
        return 'Votre échantillon est prêt. Vous pouvez écouter l’aperçu.';
      case RecordingPhase.error:
        switch (fault) {
          case RecordingFault.micDenied:
            return 'L’accès au micro est refusé. Autorisez-le dans les réglages du téléphone, puis réessayez.';
          case RecordingFault.micBlocked:
            return 'L’accès au micro est bloqué. Ouvrez les réglages du téléphone pour l’autoriser, puis revenez ici.';
          case RecordingFault.failed:
          case null:
            return 'Quelque chose a échoué et rien n’a été conservé. Vous pouvez réessayer.';
        }
    }
  }
}

class _TimerPanel extends ConsumerWidget {
  const _TimerPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsed = ref.watch(onboardingProvider.select((s) => s.elapsed));
    final voiced = ref.watch(onboardingProvider.select((s) => s.voicedElapsed));
    final phase = ref.watch(onboardingProvider.select((s) => s.phase));
    final policy = ref.watch(recordingPolicyProvider);
    final progress =
        (voiced.inMilliseconds / policy.target.inMilliseconds).clamp(0.0, 1.0);
    final remaining = policy.minimum.inSeconds - voiced.inSeconds;
    final recordingNow =
        phase == RecordingPhase.recording || phase == RecordingPhase.paused;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Semantics(
                label: 'Durée enregistrée',
                value: spokenDuration(elapsed),
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatClockPrecise(elapsed),
                      style: AlloText.timerDisplay,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AlloSpace.sm),
            Padding(
              padding: const EdgeInsets.only(bottom: AlloSpace.sm),
              child: Text(
                'sur ${formatClock(policy.target)}',
                style: AlloText.caption.copyWith(color: AlloColors.mist),
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: AlloSpace.sm),
              child: _PhaseLabel(phase: phase),
            ),
          ],
        ),
        const SizedBox(height: AlloSpace.md),
        ThreadProgress(
          value: phase == RecordingPhase.processing ? null : progress,
          semanticLabel: 'Progression de la lecture à voix haute',
        ),
        if (recordingNow && remaining > 0)
          Padding(
            padding: const EdgeInsets.only(top: AlloSpace.sm),
            child: Text(
              'Encore $remaining s de voix pour une empreinte fiable',
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            ),
          ),
      ],
    );
  }
}

class _PhaseLabel extends StatelessWidget {
  const _PhaseLabel({required this.phase});

  final RecordingPhase phase;

  @override
  Widget build(BuildContext context) {
    final (String text, Color color) = switch (phase) {
      RecordingPhase.ready => ('Prêt', AlloColors.stone),
      RecordingPhase.recording => ('Enregistrement', AlloColors.amber),
      RecordingPhase.paused => ('En pause', AlloColors.stone),
      RecordingPhase.processing => ('Traitement', AlloColors.amber),
      RecordingPhase.validated => ('Validé', AlloColors.verdigris),
      RecordingPhase.error => ('Erreur', AlloColors.madderSoft),
    };
    return ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: context.motion(AlloMotion.base),
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: Text(
          text,
          key: ValueKey<RecordingPhase>(phase),
          style: AlloText.label.copyWith(color: color),
        ),
      ),
    );
  }
}

class _RecordingActions extends ConsumerWidget {
  const _RecordingActions({required this.phase});

  final RecordingPhase phase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(onboardingProvider.notifier);

    switch (phase) {
      case RecordingPhase.ready:
        return Center(
          child: _RecordButton(
            phase: phase,
            onStart: controller.startOrResume,
            onPause: controller.pause,
          ),
        );
      case RecordingPhase.recording:
      case RecordingPhase.paused:
        final policy = ref.watch(recordingPolicyProvider);
        final canFinish = ref.watch(
          onboardingProvider.select((s) => s.elapsed >= policy.minimum),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _RecordButton(
              phase: phase,
              onStart: controller.startOrResume,
              onPause: controller.pause,
            ),
            const SizedBox(height: AlloSpace.lg),
            Row(
              children: [
                Expanded(
                  child: AlloButton(
                    label: 'Recommencer',
                    variant: AlloButtonVariant.quiet,
                    compact: true,
                    onPressed: controller.restart,
                  ),
                ),
                const SizedBox(width: AlloSpace.md),
                Expanded(
                  child: AlloButton(
                    label: 'Terminer',
                    variant: AlloButtonVariant.outline,
                    compact: true,
                    onPressed: canFinish ? controller.finish : null,
                  ),
                ),
              ],
            ),
          ],
        );
      case RecordingPhase.processing:
        return const SizedBox(
          height: 56,
          child: Center(child: SizedBox(width: 120, child: ThreadProgress())),
        );
      case RecordingPhase.validated:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AlloButton(
              label: 'Écouter l’aperçu',
              glyph: AlloGlyph.play,
              haptic: HapticKind.medium,
              onPressed: controller.continueToPreview,
            ),
            const SizedBox(height: AlloSpace.sm),
            AlloButton(
              label: 'Recommencer',
              variant: AlloButtonVariant.quiet,
              onPressed: controller.restart,
            ),
          ],
        );
      case RecordingPhase.error:
        return AlloButton(
          label: 'Réessayer',
          onPressed: controller.startOrResume,
        );
    }
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.phase,
    required this.onStart,
    required this.onPause,
  });

  final RecordingPhase phase;
  final VoidCallback onStart;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) {
    final recording = phase == RecordingPhase.recording;
    final (String semantic, String visible) = switch (phase) {
      RecordingPhase.recording => ('Mettre en pause l’enregistrement', 'Pause'),
      RecordingPhase.paused => ('Reprendre l’enregistrement', 'Reprendre'),
      _ => ('Démarrer l’enregistrement', 'Démarrer'),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Pressable(
          onPressed: recording ? onPause : onStart,
          semanticLabel: semantic,
          haptic: HapticKind.medium,
          minSize: 80,
          child: Container(
            width: 80,
            height: 80,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AlloColors.amber,
            ),
            child: AlloIcon(
              recording ? AlloGlyph.pause : AlloGlyph.mic,
              size: 30,
              color: AlloColors.ink,
              strokeWidth: 1.8,
            ),
          ),
        ),
        const SizedBox(height: AlloSpace.sm),
        ExcludeSemantics(
          child: Text(
            visible,
            style: AlloText.label.copyWith(color: AlloColors.stone),
          ),
        ),
      ],
    );
  }
}
