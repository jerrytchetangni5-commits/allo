import 'package:flutter/widgets.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';

/// Apparition échelonnée des premiers éléments d'une liste : fondu et léger
/// glissement, une seule fois au montage. Au-delà de [maxAnimated] éléments, ou
/// avec la réduction des animations, l'élément s'affiche immédiatement.
class ListItemAppear extends StatelessWidget {
  const ListItemAppear({
    super.key,
    required this.index,
    required this.child,
    this.maxAnimated = 8,
  });

  final int index;
  final int maxAnimated;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion || index >= maxAnimated) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: AlloMotion.slow + AlloMotion.stagger * index,
      curve: AlloMotion.emphasized,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 14),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
