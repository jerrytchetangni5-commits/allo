import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Barre de commandes : trois bascules (micro, traduction, haut-parleur) et
/// un bouton « Raccrocher » séparé, large et rouge.
class CallControls extends StatelessWidget {
  const CallControls({
    super.key,
    required this.micMuted,
    required this.translationEnabled,
    required this.speakerOn,
    required this.onToggleMic,
    required this.onToggleTranslation,
    required this.onToggleSpeaker,
    required this.onHangUp,
  });

  final bool micMuted;
  final bool translationEnabled;
  final bool speakerOn;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleTranslation;
  final VoidCallback onToggleSpeaker;
  final VoidCallback onHangUp;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: CallControlButton(
                glyph: micMuted ? AlloGlyph.micOff : AlloGlyph.mic,
                label: 'Micro',
                stateLabel: micMuted ? 'coupé' : 'actif',
                active: !micMuted,
                onPressed: onToggleMic,
              ),
            ),
            Expanded(
              child: CallControlButton(
                glyph: AlloGlyph.translate,
                label: 'Traduction',
                stateLabel: translationEnabled ? 'activée' : 'désactivée',
                active: translationEnabled,
                activeColor: AlloColors.amber,
                onPressed: onToggleTranslation,
              ),
            ),
            Expanded(
              child: CallControlButton(
                glyph: AlloGlyph.speaker,
                label: 'Haut-parleur',
                stateLabel: speakerOn ? 'activé' : 'désactivé',
                active: speakerOn,
                onPressed: onToggleSpeaker,
              ),
            ),
          ],
        ),
        const SizedBox(height: AlloSpace.lg),
        AlloButton(
          label: 'Raccrocher',
          variant: AlloButtonVariant.danger,
          glyph: AlloGlyph.hangup,
          height: 64,
          haptic: HapticKind.heavy,
          onPressed: onHangUp,
        ),
      ],
    );
  }
}

/// Commande à bascule : cercle plein quand elle est active, filet quand elle
/// est inactive. L'état est aussi écrit en toutes lettres (jamais la couleur
/// seule) et annoncé aux lecteurs d'écran.
class CallControlButton extends StatelessWidget {
  const CallControlButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.stateLabel,
    required this.active,
    required this.onPressed,
    this.activeColor = AlloColors.bone,
  });

  final AlloGlyph glyph;
  final String label;
  final String stateLabel;
  final bool active;
  final VoidCallback onPressed;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      semanticLabel: label,
      semanticValue: stateLabel,
      toggled: active,
      haptic: HapticKind.selection,
      minSize: AlloSpace.control,
      focusRadius: AlloRadius.md,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: context.motion(AlloMotion.quick),
            curve: AlloMotion.standard,
            width: AlloSpace.control,
            height: AlloSpace.control,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? activeColor : Colors.transparent,
              border: Border.all(
                color: active ? activeColor : AlloColors.lineStrong,
              ),
            ),
            child: AlloIcon(
              glyph,
              size: 26,
              color: active ? AlloColors.ink : AlloColors.bone,
            ),
          ),
          const SizedBox(height: AlloSpace.sm),
          ExcludeSemantics(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AlloText.label,
            ),
          ),
          ExcludeSemantics(
            child: Text(
              stateLabel,
              textAlign: TextAlign.center,
              style: AlloText.caption.copyWith(color: AlloColors.mist),
            ),
          ),
        ],
      ),
    );
  }
}
