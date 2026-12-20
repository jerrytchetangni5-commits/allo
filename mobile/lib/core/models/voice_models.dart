import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

enum MicPermission { granted, denied, permanentlyDenied }

enum VoiceProfileStatus { none, processing, ready }

/// Échantillon enregistré. Ne contient volontairement aucun octet audio :
/// l'implémentation réelle garde le fichier le temps strictement nécessaire
/// à l'envoi, puis le supprime.
@immutable
class RecordedSample {
  const RecordedSample({required this.duration, required this.isSimulated});

  final Duration duration;
  final bool isSimulated;
}

/// Aperçu d'une voix de synthèse dans une langue donnée.
@immutable
class PreviewClip {
  const PreviewClip({
    required this.language,
    required this.sampleText,
    required this.duration,
    required this.isSimulated,
  });

  final Language language;
  final String sampleText;
  final Duration duration;
  final bool isSimulated;
}

/// Résultat honnête d'une demande de suppression du profil vocal.
@immutable
class DeletionReceipt {
  const DeletionReceipt({required this.serverConfirmed, required this.message});

  /// Vrai uniquement si un serveur a confirmé la suppression.
  final bool serverConfirmed;
  final String message;
}
