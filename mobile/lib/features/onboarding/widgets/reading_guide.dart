import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';
import 'package:allo/shared/animations/motion.dart';

/// Guide de lecture progressif : la phrase en cours est grande, le mot à lire
/// est souligné, les mots lus s'estompent, les phrases voisines restent
/// discrètes. Tant que l'enregistrement n'est pas lancé, rien n'est souligné.
class ReadingGuide extends StatelessWidget {
  const ReadingGuide({
    super.key,
    required this.lines,
    required this.elapsed,
    required this.active,
  });

  final List<ReadingLine> lines;
  final Duration elapsed;
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final t = active ? elapsed.inMilliseconds / 1000.0 : 0.0;

    var index = 0;
    var lineStart = 0.0;
    var cursor = 0.0;
    for (var i = 0; i < lines.length; i++) {
      if (t >= cursor) {
        index = i;
        lineStart = cursor;
      }
      cursor += lines[i].seconds;
    }
    final line = lines[index];
    final progress = ((t - lineStart) / line.seconds).clamp(0.0, 1.0);
    final words = line.text.split(' ');
    final current =
        active ? math.min((progress * words.length).floor(), words.length - 1) : -1;

    final spans = <InlineSpan>[];
    for (var i = 0; i < words.length; i++) {
      final isCurrent = i == current;
      final color = i < current
          ? AlloColors.mist
          : (isCurrent ? AlloColors.bone : AlloColors.stone);
      spans.add(TextSpan(
        text: words[i],
        style: TextStyle(
          color: color,
          decoration: isCurrent ? TextDecoration.underline : TextDecoration.none,
          decorationColor: AlloColors.amber,
          decorationThickness: 1.5,
        ),
      ));
      if (i < words.length - 1) spans.add(const TextSpan(text: ' '));
    }

    final secondary = AlloText.body.copyWith(color: AlloColors.mist);
    return Semantics(
      label: 'Texte à lire : ${line.text}',
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 190),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                index > 0 ? lines[index - 1].text : '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: secondary,
              ),
              const SizedBox(height: AlloSpace.md),
              AnimatedSwitcher(
                duration: context.motion(AlloMotion.base),
                switchInCurve: AlloMotion.emphasized,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: animation.drive(
                      Tween<Offset>(
                        begin: const Offset(0, 0.08),
                        end: Offset.zero,
                      ),
                    ),
                    child: child,
                  ),
                ),
                child: Align(
                  key: ValueKey<int>(index),
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(style: AlloText.quote, children: spans),
                  ),
                ),
              ),
              const SizedBox(height: AlloSpace.md),
              Text(
                index < lines.length - 1 ? lines[index + 1].text : '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: secondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
