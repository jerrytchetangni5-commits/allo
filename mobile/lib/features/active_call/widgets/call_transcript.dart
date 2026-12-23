import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';

/// Transcription en direct : ce qui vient d'être dit dans la langue d'origine,
/// et ce que la traduction en a fait. Les dernières répliques restent visibles.
class CallTranscript extends StatelessWidget {
  const CallTranscript({
    super.key,
    required this.lines,
    this.visible = 3,
  });

  final List<TranscriptLine> lines;

  /// Nombre de répliques affichées (les plus récentes).
  final int visible;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return Text(
        'La transcription apparaîtra ici dès que quelqu’un parle.',
        style: AlloText.caption.copyWith(color: AlloColors.mist),
      );
    }

    final recentes = lines.length > visible
        ? lines.sublist(lines.length - visible)
        : lines;

    return Semantics(
      liveRegion: true,
      label: 'Transcription de l’appel',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < recentes.length; i++) ...[
            if (i > 0) const SizedBox(height: AlloSpace.sm),
            _Line(line: recentes[i], dimmed: i < recentes.length - 1),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line, required this.dimmed});

  final TranscriptLine line;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final couleur = dimmed ? AlloColors.mist : AlloColors.stone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.isMine ? 'Vous, en ${line.language.toUpperCase()}' : 'Lui, en ${line.language.toUpperCase()}',
          style: AlloText.caption.copyWith(color: AlloColors.mist),
        ),
        const SizedBox(height: AlloSpace.xxs),
        Text(
          '« ${line.original} »',
          style: AlloText.body.copyWith(color: couleur),
        ),
        const SizedBox(height: AlloSpace.xxs),
        Text(
          line.translation,
          style: AlloText.body.copyWith(
            color: dimmed ? AlloColors.mist : AlloColors.bone,
          ),
        ),
      ],
    );
  }
}
