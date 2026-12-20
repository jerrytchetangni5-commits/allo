import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// Pastille d'état du pipeline de traduction. Chaque étape a un libellé, un
/// glyphe et une couleur propres ; le passage de l'une à l'autre glisse et se
/// fond. Annoncée aux lecteurs d'écran comme région dynamique.
class LiveStatusPill extends StatelessWidget {
  const LiveStatusPill({super.key, required this.stage});

  final PipelineStage stage;

  static String labelFor(PipelineStage stage) => switch (stage) {
        PipelineStage.connecting => 'Connexion…',
        PipelineStage.reconnecting => 'Reconnexion…',
        PipelineStage.listening => 'Écoute…',
        PipelineStage.transcribing => 'Transcription…',
        PipelineStage.translating => 'Traduction en cours…',
        PipelineStage.preparingVoice => 'Préparation de la voix…',
        PipelineStage.speakingClone => 'Diffusion voix clonée',
        PipelineStage.originalAudio => 'Audio original',
      };

  static _PillStyle _styleFor(PipelineStage stage) => switch (stage) {
        PipelineStage.connecting =>
          const _PillStyle(null, AlloColors.stone, working: true),
        PipelineStage.reconnecting =>
          const _PillStyle(null, AlloColors.amber, working: true),
        PipelineStage.listening =>
          const _PillStyle(AlloGlyph.mic, AlloColors.bone),
        PipelineStage.transcribing =>
          const _PillStyle(AlloGlyph.lines, AlloColors.stone, working: true),
        PipelineStage.translating =>
          const _PillStyle(AlloGlyph.translate, AlloColors.amber, working: true),
        PipelineStage.preparingVoice =>
          const _PillStyle(AlloGlyph.voice, AlloColors.amber, working: true),
        PipelineStage.speakingClone => const _PillStyle(
            AlloGlyph.speaker,
            AlloColors.ink,
            fill: AlloColors.amber,
          ),
        PipelineStage.originalAudio =>
          const _PillStyle(AlloGlyph.speaker, AlloColors.bone),
      };

  @override
  Widget build(BuildContext context) {
    final label = labelFor(stage);
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: AnimatedSize(
          duration: context.motion(AlloMotion.base),
          curve: AlloMotion.emphasized,
          child: AnimatedSwitcher(
            duration: context.motion(AlloMotion.base),
            switchInCurve: AlloMotion.emphasized,
            switchOutCurve: AlloMotion.exit,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: animation.drive(
                  Tween<Offset>(
                    begin: const Offset(0, 0.3),
                    end: Offset.zero,
                  ),
                ),
                child: child,
              ),
            ),
            child: _PillBody(
              key: ValueKey<PipelineStage>(stage),
              label: label,
              style: _styleFor(stage),
            ),
          ),
        ),
      ),
    );
  }
}

class _PillStyle {
  const _PillStyle(this.glyph, this.color, {this.working = false, this.fill});

  final AlloGlyph? glyph;
  final Color color;
  final bool working;
  final Color? fill;
}

class _PillBody extends StatelessWidget {
  const _PillBody({super.key, required this.label, required this.style});

  final String label;
  final _PillStyle style;

  @override
  Widget build(BuildContext context) {
    final fill = style.fill;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill ?? AlloColors.charcoal,
        borderRadius: BorderRadius.circular(AlloRadius.pill),
        border: Border.all(
          color: fill ?? style.color.fade(0.55),
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AlloSpace.lg,
          vertical: AlloSpace.md,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (style.glyph != null) ...[
              AlloIcon(style.glyph!, size: 18, color: style.color),
              const SizedBox(width: AlloSpace.sm),
            ],
            Flexible(
              child: Text(
                label,
                style: AlloText.label.copyWith(color: style.color),
              ),
            ),
            if (style.working) ...[
              const SizedBox(width: AlloSpace.md),
              SizedBox(
                width: 28,
                child: ThreadProgress(
                  color: style.color,
                  trackColor: style.color.fade(0.25),
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
