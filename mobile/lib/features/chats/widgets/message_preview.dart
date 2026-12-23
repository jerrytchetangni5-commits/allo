import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/formatters.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/delivery_glyph.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// Description d'un message en une phrase (lecteurs d'écran).
String describeMessage(ChatMessage? message, {required bool mine}) {
  if (message == null) return 'Aucun message';
  final prefix = mine ? 'Vous : ' : '';
  switch (message) {
    case TextMessage():
      final text =
          (!mine && message.hasTranslation) ? message.translatedText! : message.text;
      return '$prefix$text';
    case VoiceMessage():
      final note = message.note;
      if (note.stage == VoiceStage.failed) return '${prefix}Note vocale, échec du traitement';
      if (note.isWorking) return '${prefix}Note vocale, traduction en cours';
      final duration = spokenDuration(note.originalDuration);
      return note.hasTranslation
          ? '${prefix}Note vocale traduite, $duration'
          : '${prefix}Note vocale, $duration';
  }
}

/// Aperçu du dernier message dans une liste de conversations. Un message reçu
/// s'affiche dans la langue du lecteur ; une note vocale montre sa durée, son
/// caractère traduit, ou son traitement en cours.
class MessagePreview extends StatelessWidget {
  const MessagePreview({
    super.key,
    required this.message,
    required this.myUserId,
    this.emphasized = false,
  });

  final ChatMessage? message;
  final String myUserId;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final base = AlloText.body.copyWith(
      color: emphasized ? AlloColors.bone : AlloColors.stone,
      fontWeight: emphasized ? FontWeight.w500 : FontWeight.w400,
    );
    final current = message;
    if (current == null) {
      return Text(
        'Nouvelle conversation',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base.copyWith(color: AlloColors.mist),
      );
    }
    final mine = current.isMine(myUserId);
    final lead = <Widget>[
      if (mine) ...[
        DeliveryGlyph(current.delivery),
        const SizedBox(width: 6),
      ],
    ];

    switch (current) {
      case TextMessage():
        final text = (!mine && current.hasTranslation)
            ? current.translatedText!
            : current.text;
        return Row(
          children: [
            ...lead,
            Expanded(
              child: Text(
                mine ? 'Vous : $text' : text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: base,
              ),
            ),
          ],
        );
      case VoiceMessage():
        final note = current.note;
        if (note.stage == VoiceStage.failed) {
          return Row(
            children: [
              ...lead,
              const AlloIcon(AlloGlyph.alert, size: 16, color: AlloChatColors.failure),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Échec du traitement',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(color: AlloChatColors.failure),
                ),
              ),
            ],
          );
        }
        if (note.isWorking) {
          return Row(
            children: [
              ...lead,
              const SizedBox(width: 36, child: ThreadProgress(height: 1.5)),
              const SizedBox(width: AlloSpace.sm),
              Expanded(
                child: Text(
                  'Traduction en cours…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(color: AlloColors.amber),
                ),
              ),
            ],
          );
        }
        return Row(
          children: [
            ...lead,
            const AlloIcon(AlloGlyph.voice, size: 16, color: AlloColors.stone),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Note vocale · ${formatClock(note.originalDuration)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: base,
              ),
            ),
            if (note.hasTranslation) ...[
              const SizedBox(width: AlloSpace.sm),
              const _TranslatedTag(),
            ],
          ],
        );
    }
  }
}

class _TranslatedTag extends StatelessWidget {
  const _TranslatedTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AlloRadius.pill),
        border: Border.all(color: AlloColors.amber.fade(0.7)),
      ),
      child: Text(
        'Traduite',
        style: AlloText.caption.copyWith(color: AlloColors.amber),
      ),
    );
  }
}
