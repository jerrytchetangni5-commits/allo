import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';

/// Trois traits fins : étapes faites en ivoire, étape courante en ambre.
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.step, this.count = 3});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Étape ${step + 1} sur $count',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < count; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: context.motion(AlloMotion.base),
                  curve: AlloMotion.emphasized,
                  height: 2,
                  margin: EdgeInsets.only(right: i < count - 1 ? 6 : 0),
                  color: i < step
                      ? AlloColors.bone
                      : (i == step ? AlloColors.amber : AlloColors.line),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
