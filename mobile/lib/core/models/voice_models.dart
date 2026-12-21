import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

enum MicPermission { granted, denied, permanentlyDenied }

enum VoiceProfileStatus { none, processing, ready }

/// Échantillon enregistré. Ne contient volontairement aucun octet audio :
/// l'implémentation réelle garde le fichier le temps strictement nécessaire
/// à l'envoi, puis le supprime.
@immutable
class RecordedSample {
  const RecordedSample({
    required this.duration,
    required this.isSimulated,
    this.filePath,
  });

  final Duration duration;
  final bool isSimulated;

  /// Chemin local du fichier enregistré, quand l'audio est réel.
  /// Nul en mode simulé : il n'y a alors aucun son à réécouter.
  final String? filePath;

  /// Vrai si l'on peut réellement réécouter cet échantillon.
  bool get hasAudio => filePath != null;
}

/// Aperçu d'une voix de synthèse dans une langue donnée.
@immutable
class PreviewClip {
  const PreviewClip({
    required this.language,
    required this.sampleText,
    required this.duration,
    required this.isSimulated,
    this.audioPath,
  });

  final Language language;
  final String sampleText;

  /// Durée réelle de l'audio. En mode réel, c'est celle du fichier enregistré
  /// (et non une valeur arbitraire), pour que la barre de lecture ne mente pas.
  final Duration duration;
  final bool isSimulated;

  /// Fichier à lire, quand un audio réel existe.
  final String? audioPath;

  /// Vrai si un son sera réellement joué.
  bool get hasAudio => audioPath != null;
}

/// Résultat honnête d'une demande de suppression du profil vocal.
@immutable
class DeletionReceipt {
  const DeletionReceipt({required this.serverConfirmed, required this.message});

  /// Vrai uniquement si un serveur a confirmé la suppression.
  final bool serverConfirmed;
  final String message;
}
