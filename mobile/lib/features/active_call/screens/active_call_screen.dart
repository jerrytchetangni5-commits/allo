import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/active_call/providers/active_call_controller.dart';
import 'package:allo/features/active_call/widgets/call_controls.dart';
import 'package:allo/features/active_call/widgets/call_header.dart';
import 'package:allo/features/active_call/widgets/call_transcript.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/language_selector.dart';
import 'package:allo/shared/widgets/live_status_pill.dart';
import 'package:allo/shared/widgets/voice_thread.dart';

/// Écran d'appel en cours : le fil (visualiseur double flux), la pastille
/// d'état du pipeline, le choix de langue et les commandes. Retour système
/// désactivé : on raccroche avec le bouton prévu.
class ActiveCallScreen extends ConsumerWidget {
  const ActiveCallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(callControllerProvider);
    final service = ref.watch(callServiceProvider);
    final controller = ref.read(callControllerProvider.notifier);

    if (snapshot.call == null) return const Scaffold(body: SizedBox.shrink());

    final stage = snapshot.stage;
    final offline = snapshot.phase == CallPhase.connecting ||
        snapshot.phase == CallPhase.reconnecting;
    final processing = stage == PipelineStage.transcribing ||
        stage == PipelineStage.translating ||
        stage == PipelineStage.preparingVoice;

    final originalMode =
        (stage == PipelineStage.listening || stage == PipelineStage.originalAudio)
            ? VoiceStreamMode.speaking
            : VoiceStreamMode.silent;
    final translatedMode = processing
        ? VoiceStreamMode.processing
        : (stage == PipelineStage.speakingClone
            ? VoiceStreamMode.playing
            : VoiceStreamMode.silent);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: AlloBackdrop(
          glowAlignment: const Alignment(0, 0.2),
          intensity: 0.06,
          child: SafeArea(
            child: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AlloSpace.gutter,
                    ),
                    child: Column(
                      children: [
                        const SizedBox(height: AlloSpace.lg),
                        CallHeader(snapshot: snapshot),
                        const SizedBox(height: AlloSpace.lg),
                        Expanded(
                          child: DualVoiceThread(
                            original: service.originalLevels,
                            translated: service.translatedLevels,
                            originalMode: originalMode,
                            translatedMode: snapshot.translationEnabled
                                ? translatedMode
                                : VoiceStreamMode.silent,
                            crossing: processing && snapshot.translationEnabled,
                            dimmed: offline,
                            translatedLabel: snapshot.translationEnabled
                                ? 'Voix traduite · ${snapshot.targetLanguage.short}'
                                : 'Traduction désactivée',
                            simulationNote:
                                service.isSimulated ? 'Niveaux simulés' : null,
                          ),
                        ),
                        const SizedBox(height: AlloSpace.md),
                        CallTranscript(lines: snapshot.transcript),
                        const SizedBox(height: AlloSpace.md),
                        LiveStatusPill(stage: stage),
                        const SizedBox(height: AlloSpace.md),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Vous entendez en',
                                style: AlloText.label
                                    .copyWith(color: AlloColors.stone),
                              ),
                            ),
                            LanguageSelector(
                              selected: snapshot.targetLanguage,
                              onChanged: controller.setTargetLanguage,
                              semanticLabel: 'Langue entendue',
                            ),
                          ],
                        ),
                        const SizedBox(height: AlloSpace.lg),
                        CallControls(
                          micMuted: snapshot.micMuted,
                          translationEnabled: snapshot.translationEnabled,
                          speakerOn: snapshot.speakerOn,
                          onToggleMic: controller.toggleMicrophone,
                          onToggleTranslation: controller.toggleTranslation,
                          onToggleSpeaker: controller.toggleSpeaker,
                          onHangUp: controller.hangUp,
                        ),
                        const SizedBox(height: AlloSpace.xl),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
