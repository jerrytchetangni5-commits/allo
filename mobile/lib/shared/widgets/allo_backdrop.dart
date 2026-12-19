import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Fond atmosphérique : l'encre, et une lueur d'une seule teinte, très basse,
/// qui suggère une pièce éclairée au loin. Rien d'animé, rien de coloré
/// au-delà de l'ambre.
class AlloBackdrop extends StatelessWidget {
  const AlloBackdrop({
    super.key,
    required this.child,
    this.glow = AlloColors.amber,
    this.glowAlignment = const Alignment(0, 1.15),
    this.intensity = 0.09,
  });

  final Widget child;
  final Color glow;
  final Alignment glowAlignment;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AlloColors.ink,
              gradient: RadialGradient(
                center: glowAlignment,
                radius: 1.15,
                colors: [glow.fade(intensity), glow.fade(0)],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}
