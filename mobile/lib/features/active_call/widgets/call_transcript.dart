import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';

/// Transcription en direct : ce qui vient d'être dit dans la langue d'origine,
/// et ce que la traduction en a fait.
///
/// L'historique défile et reste consultable pendant tout l'appel (rien n'est
/// enregistré sur l'appareil : la liste vit le temps de la communication).
class CallTranscript extends StatelessWidget {
  const CallTranscript({
    super.key,
    required this.lines,
    this.height = 150,
  });

  final List<TranscriptLine> lines;

  /// Hauteur de la zone défilante ; l'appel affiche ainsi plusieurs échanges.
  final double height;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) {
      return Text(
        'La transcription apparaîtra ici dès que quelqu’un parle.',
        style: AlloText.caption.copyWith(color: AlloColors.mist),
      );
    }

    return Semantics(
      liveRegion: true,
      label: 'Transcription de l’appel',
      child: SizedBox(
        height: height,
        child: ListView.separated(
          // Inversé : la réplique la plus récente reste visible en bas, comme
          // dans une messagerie, et le défilement vers le haut relit l'échange.
          reverse: true,
          padding: EdgeInsets.zero,
          itemCount: lines.length,
          separatorBuilder: (_, __) => const SizedBox(height: AlloSpace.md),
          itemBuilder: (context, index) {
            final ligne = lines[lines.length - 1 - index];
            return _Line(line: ligne, dimmed: index > 0);
          },
        ),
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
