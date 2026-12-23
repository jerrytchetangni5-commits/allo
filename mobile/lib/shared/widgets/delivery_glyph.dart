import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Libellé accessible d'un état d'acheminement.
String deliveryLabel(MessageDelivery delivery) => switch (delivery) {
      MessageDelivery.sending => 'Envoi en cours',
      MessageDelivery.sent => 'Envoyé',
      MessageDelivery.delivered => 'Reçu',
      MessageDelivery.read => 'Lu',
      MessageDelivery.failed => 'Échec de transmission',
    };

/// Accusé d'un message envoyé, dessiné au trait : horloge, coche, double
/// coche, double coche verte (lu), alerte (échec). [onPaper] adapte les
/// couleurs au fond ivoire des bulles envoyées.
class DeliveryGlyph extends StatelessWidget {
  const DeliveryGlyph(
    this.delivery, {
    super.key,
    this.size = 14,
    this.onPaper = false,
  });

  final MessageDelivery delivery;
  final double size;
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    final neutral = onPaper ? AlloChatColors.sentMeta : AlloColors.mist;
    final glyph = switch (delivery) {
      MessageDelivery.sending => AlloGlyph.clock,
      MessageDelivery.sent => AlloGlyph.check,
      MessageDelivery.delivered => AlloGlyph.checkDouble,
      MessageDelivery.read => AlloGlyph.checkDouble,
      MessageDelivery.failed => AlloGlyph.alert,
    };
    final color = switch (delivery) {
      MessageDelivery.read => onPaper
          ? AlloChatColors.receiptReadOnPaper
          : AlloChatColors.receiptRead,
      MessageDelivery.failed =>
        onPaper ? AlloChatColors.failureOnPaper : AlloChatColors.failure,
      _ => neutral,
    };
    return Semantics(
      label: deliveryLabel(delivery),
      child: ExcludeSemantics(child: AlloIcon(glyph, size: size, color: color)),
    );
  }
}
