import 'package:flutter/material.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/features/conversation/widgets/bubble_shape.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/widgets/delivery_glyph.dart';

/// Bulle de message texte. Envoyé : « papier » ivoire à droite. Reçu : fusain
/// à filet, à gauche, affiché d'abord dans votre langue avec « voir
/// l'original » une touche plus loin. Quatre états d'envoi, échec compris.
class TextBubble extends StatefulWidget {
  const TextBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.onRetry,
  });

  final TextMessage message;
  final bool mine;
  final VoidCallback onRetry;

  @override
  State<TextBubble> createState() => _TextBubbleState();
}

class _TextBubbleState extends State<TextBubble> {
  bool _showOriginal = false;

  static String _origin(Language language) => switch (language) {
        Language.fr => 'du français',
        Language.en => 'de l’anglais',
        Language.es => 'de l’espagnol',
      };

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final mine = widget.mine;
    final translated = !mine && message.hasTranslation && !_showOriginal;
    final shown = translated ? message.translatedText! : message.text;

    final fill = mine ? AlloChatColors.sentFill : AlloChatColors.receivedFill;
    final textColor =
        mine ? AlloChatColors.sentText : AlloChatColors.receivedText;
    final metaColor = mine ? AlloChatColors.sentMeta : AlloColors.mist;
    final time = formatTime(message.createdAt);

    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: bubbleMaxWidth(context)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: bubbleRadius(mine: mine),
          border: mine ? null : Border.all(color: AlloChatColors.receivedBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.lg,
            AlloSpace.md,
            AlloSpace.lg,
            AlloSpace.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(shown, style: AlloText.chatBody.copyWith(color: textColor)),
              if (!mine && message.hasTranslation) ...[
                const SizedBox(height: AlloSpace.xs),
                Pressable(
                  onPressed: () => setState(() => _showOriginal = !_showOriginal),
                  semanticLabel:
                      _showOriginal ? 'Voir la traduction' : 'Voir le texte original',
                  focusRadius: AlloRadius.sm,
                  minSize: 32,
                  child: Text(
                    _showOriginal
                        ? 'Texte original · voir la traduction'
                        : 'Traduit ${_origin(message.language)} · voir l’original',
                    style: AlloText.caption.copyWith(color: AlloColors.stone),
                  ),
                ),
              ],
              const SizedBox(height: AlloSpace.xs),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(time, style: AlloText.stamp.copyWith(color: metaColor)),
                  if (mine) ...[
                    const SizedBox(width: AlloSpace.xs),
                    DeliveryGlyph(message.delivery, onPaper: true),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          label: '${mine ? 'Vous' : 'Message reçu'} à $time : $shown'
              '${mine ? '. ${deliveryLabel(message.delivery)}' : ''}',
          child: ExcludeSemantics(child: bubble),
        ),
        if (mine && message.delivery == MessageDelivery.failed)
          Pressable(
            onPressed: widget.onRetry,
            semanticLabel: 'Réessayer l’envoi du message',
            focusRadius: AlloRadius.sm,
            minSize: 36,
            child: Padding(
              padding: const EdgeInsets.only(top: AlloSpace.xs),
              child: Text(
                'Échec de l’envoi · Réessayer',
                style: AlloText.caption.copyWith(color: AlloChatColors.failure),
              ),
            ),
          ),
      ],
    );
  }
}
