import 'package:flutter/widgets.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Forme des bulles d'Allo : tous les coins arrondis sauf celui qui regarde
/// l'émetteur, resté carré. Envoyé : coin haut-droit ; reçu : coin haut-gauche.
BorderRadius bubbleRadius({required bool mine}) {
  const round = Radius.circular(AlloSize.bubbleRadius);
  const corner = Radius.circular(AlloSize.bubbleCorner);
  return BorderRadius.only(
    topLeft: mine ? round : corner,
    topRight: mine ? corner : round,
    bottomLeft: round,
    bottomRight: round,
  );
}

/// Largeur maximale d'une bulle, proportionnelle à l'écran.
double bubbleMaxWidth(BuildContext context, {double factor = AlloSize.bubbleMaxWidthFactor}) =>
    MediaQuery.sizeOf(context).width * factor;
