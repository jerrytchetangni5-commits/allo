import 'package:flutter/services.dart';

enum HapticKind { none, selection, light, medium, heavy }

/// Point d'entrée unique du retour haptique (désactivable pour les tests).
abstract final class AlloHaptics {
  static bool enabled = true;

  static void play(HapticKind kind) {
    if (!enabled) return;
    switch (kind) {
      case HapticKind.none:
        return;
      case HapticKind.selection:
        _fire(HapticFeedback.selectionClick);
      case HapticKind.light:
        _fire(HapticFeedback.lightImpact);
      case HapticKind.medium:
        _fire(HapticFeedback.mediumImpact);
      case HapticKind.heavy:
        _fire(HapticFeedback.heavyImpact);
    }
  }

  static void _fire(Future<void> Function() feedback) {
    // Un appareil sans moteur haptique ne doit jamais faire échouer l'interface.
    feedback().catchError((Object _) {});
  }
}
