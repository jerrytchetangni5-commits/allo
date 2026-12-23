import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

/// Mesures du ton de la voix déduites des niveaux du micro.
class VoiceTone {
  const VoiceTone({
    required this.expressivity,
    required this.voicedRatio,
    required this.meanLevel,
  });

  const VoiceTone.unknown()
      : expressivity = 0,
        voicedRatio = 0,
        meanLevel = 0;

  /// 0 = monocorde (effet constant), 1 = très animée (déformation marquée).
  final double expressivity;

  /// Part du temps où la voix a été détectée (0–1).
  final double voicedRatio;

  /// Niveau moyen de la voix détectée (0–1).
  final double meanLevel;

  bool get isFlat => expressivity < 0.2;

  /// Intensité d'effet qui découle du ton : nulle tant que la voix reste
  /// constante, puis croissante avec l'expressivité.
  double get effectIntensity =>
      ((expressivity - 0.14) / 0.86).clamp(0.0, 1.0);

  String get label {
    if (expressivity < 0.2) return 'ton constant';
    if (expressivity < 0.45) return 'ton modéré';
    if (expressivity < 0.7) return 'ton animé';
    return 'ton très expressif';
  }
}

enum MicPermission { granted, denied, permanentlyDenied }

enum VoiceProfileStatus { none, processing, ready }

/// Échantillon enregistré. Ne contient volontairement aucun octet audio :
/// l'implémentation réelle ne garde qu'un fichier temporaire local, le temps
/// de l'aperçu, puis le supprime.
@immutable
class RecordedSample {
  const RecordedSample({
    required this.duration,
    required this.isSimulated,
    this.path,
    this.tone = const VoiceTone.unknown(),
  });

  final Duration duration;
  final bool isSimulated;

  /// Fichier temporaire (WAV) quand la capture est réelle.
  final String? path;

  /// Ton mesuré pendant l'enregistrement (pilote l'intensité de l'effet).
  final VoiceTone tone;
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
    this.effectIntensity = 0,
    this.toneExpressivity = 0,
    this.toneLabel = '',
  });

  final Language language;
  final String sampleText;
  final Duration duration;

  /// Vrai si le son est simulé (aucun octet audio joué).
  final bool isSimulated;

  /// Fichier audio réel à jouer (WAV), null en mode simulé.
  final String? audioPath;

  /// Intensité d'effet que le ton mesuré appellerait. Vaut 0 : l'aperçu joue
  /// la voix d'origine, sans aucune transformation.
  final double effectIntensity;

  /// Expressivité mesurée pendant l'enregistrement (0–1), donnée à
  /// l'utilisateur à titre d'information.
  final double toneExpressivity;

  /// Description du ton mesuré, affichée à l'utilisateur.
  final String toneLabel;

  bool get hasSound => audioPath != null;
}

/// Résultat honnête d'une demande de suppression du profil vocal.
@immutable
class DeletionReceipt {
  const DeletionReceipt({required this.serverConfirmed, required this.message});

  /// Vrai uniquement si un serveur a confirmé la suppression.
  final bool serverConfirmed;
  final String message;
}
