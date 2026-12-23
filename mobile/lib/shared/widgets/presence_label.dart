import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';
import 'package:allo/shared/models/presence.dart';

/// Statut de présence en toutes lettres : jamais la couleur seule.
String presenceText(PresenceInfo info, {DateTime? now}) {
  switch (info.state) {
    case PresenceState.online:
      return 'En ligne';
    case PresenceState.offline:
      final seen = info.lastSeen;
      return seen == null
          ? 'Hors ligne'
          : formatLastSeen(seen, now: now ?? DateTime.now());
    case PresenceState.unknown:
      return 'Statut inconnu';
  }
}

class PresenceLabel extends StatelessWidget {
  const PresenceLabel(this.info, {super.key, this.style});

  final PresenceInfo info;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? AlloText.caption;
    final color =
        info.isOnline ? AlloChatColors.online : AlloChatColors.offline;
    return Text(presenceText(info), style: base.copyWith(color: color));
  }
}
