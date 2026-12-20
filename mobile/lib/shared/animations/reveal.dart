import 'package:flutter/widgets.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Apparition échelonnée : fondu et léger glissement vertical sur une
/// portion [begin]–[end] (0 à 1) d'une animation parente.
class Reveal extends StatelessWidget {
  const Reveal({
    super.key,
    required this.animation,
    required this.begin,
    required this.end,
    required this.child,
    this.offset = 0.05,
  });

  final Animation<double> animation;
  final double begin;
  final double end;
  final double offset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curve = Interval(begin, end, curve: AlloMotion.emphasized);
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: curve)),
      child: SlideTransition(
        position: animation.drive(
          Tween<Offset>(begin: Offset(0, offset), end: Offset.zero)
              .chain(CurveTween(curve: curve)),
        ),
        child: child,
      ),
    );
  }
}
