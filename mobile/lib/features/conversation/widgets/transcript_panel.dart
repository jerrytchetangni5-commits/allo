import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/models/voice_note.dart';

/// Transcription d'une note : le texte original puis sa traduction, chacun
/// avec sa langue. Sobre : deux paragraphes, pas de carte dans la bulle.
class TranscriptPanel extends StatelessWidget {
  const TranscriptPanel({super.key, required this.note});

  final VoiceNote note;

  @override
  Widget build(BuildContext context) {
    final original = note.originalTranscript;
    final translated = note.translatedTranscript;
    final translatedLanguage = note.translatedLanguage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Block(
          label: 'Original · ${note.originalLanguage.nativeName}',
          text: original,
        ),
        if (translatedLanguage != null) ...[
          const SizedBox(height: AlloSpace.md),
          _Block(
            label: 'Traduction · ${translatedLanguage.nativeName}',
            text: translated,
          ),
        ],
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.label, required this.text});

  final String label;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final available = text != null && text!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AlloText.caption.copyWith(color: AlloColors.mist)),
        const SizedBox(height: AlloSpace.xxs),
        Text(
          available ? text! : 'Transcription indisponible.',
          style: AlloText.body.copyWith(
            color: available ? AlloColors.bone : AlloColors.mist,
          ),
        ),
      ],
    );
  }
}
