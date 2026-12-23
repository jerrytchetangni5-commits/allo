import 'package:flutter/foundation.dart';

enum PresenceState { online, offline, unknown }

/// Présence d'un utilisateur. `unknown` tant que la source n'a rien confirmé :
/// en mode réel, on n'affiche jamais « en ligne » sans signal du serveur.
@immutable
class PresenceInfo {
  const PresenceInfo(this.state, {this.lastSeen, this.simulated = false});

  static const PresenceInfo unknown = PresenceInfo(PresenceState.unknown);

  final PresenceState state;
  final DateTime? lastSeen;

  /// Vrai pour la démonstration : l'interface doit alors le dire.
  final bool simulated;

  bool get isOnline => state == PresenceState.online;
}
