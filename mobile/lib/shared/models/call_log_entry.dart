import 'package:flutter/foundation.dart';

import 'package:allo/shared/models/contact.dart';

enum CallDirection { outgoing, incoming, missed }

/// Entrée du journal d'appels.
@immutable
class CallLogEntry {
  const CallLogEntry({
    required this.id,
    required this.contact,
    required this.direction,
    required this.startedAt,
    this.duration,
    this.translated = false,
  });

  final String id;
  final Contact contact;
  final CallDirection direction;
  final DateTime startedAt;

  /// Durée exacte, quand le serveur la fournit. Absente pour un appel manqué.
  final Duration? duration;

  /// L'appel s'est déroulé avec traduction vocale.
  final bool translated;

  bool get isMissed => direction == CallDirection.missed;
}
