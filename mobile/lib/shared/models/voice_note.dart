import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';

/// Étapes de la vie d'une note vocale. `processing` est l'étape générique,
/// utilisée tant que le serveur n'a pas dit laquelle est en cours.
enum VoiceStage {
  recording,
  uploading,
  processing,
  transcribing,
  translating,
  synthesizing,
  available,
  failed,
}

extension VoiceStageX on VoiceStage {
  /// Le serveur (ou la démonstration) travaille encore sur la note.
  bool get isWorking => switch (this) {
        VoiceStage.uploading ||
        VoiceStage.processing ||
        VoiceStage.transcribing ||
        VoiceStage.translating ||
        VoiceStage.synthesizing =>
          true,
        _ => false,
      };

  /// Progression indicative (0 à 1) pour le fil de traitement.
  double get progress => switch (this) {
        VoiceStage.recording => 0,
        VoiceStage.uploading => 0.1,
        VoiceStage.processing => 0.5,
        VoiceStage.transcribing => 0.3,
        VoiceStage.translating => 0.6,
        VoiceStage.synthesizing => 0.85,
        VoiceStage.available => 1,
        VoiceStage.failed => 0,
      };
}

/// Piste audio d'une note : version synthétisée dans la langue du lecteur,
/// ou enregistrement original.
enum VoiceTrack { translated, original }

/// Référence vers un fichier audio : chemin dans Supabase Storage, fichier
/// local (note que l'on vient d'enregistrer) ou ressource de démonstration.
@immutable
class AudioRef {
  const AudioRef.remote(String this.path)
      : localPath = null,
        isSimulated = false;

  const AudioRef.local(String this.localPath)
      : path = null,
        isSimulated = false;

  const AudioRef.simulated(String this.path)
      : localPath = null,
        isSimulated = true;

  final String? path;
  final String? localPath;
  final bool isSimulated;
}

/// Résultat d'un enregistrement, avant envoi. Aucun octet audio en mémoire :
/// seulement le chemin du fichier temporaire et les pics de la forme d'onde.
@immutable
class RecordedVoiceNote {
  const RecordedVoiceNote({
    required this.duration,
    required this.peaks,
    required this.simulated,
    this.path,
  });

  final Duration duration;

  /// Pics normalisés (0 à 1) servant à dessiner la forme d'onde.
  final List<double> peaks;

  /// Vrai en démonstration (aucun fichier réel).
  final bool simulated;

  /// Fichier temporaire (null en démonstration).
  final String? path;
}

@immutable
class VoiceNote {
  const VoiceNote({
    required this.originalLanguage,
    required this.originalDuration,
    required this.peaks,
    required this.peaksSimulated,
    this.stage = VoiceStage.available,
    this.translatedLanguage,
    this.translatedDuration,
    this.originalAudio,
    this.translatedAudio,
    this.originalTranscript,
    this.translatedTranscript,
    this.failureMessage,
  });

  final Language originalLanguage;
  final Duration originalDuration;

  /// Pics de la forme d'onde ; en mode réel, calculés sur le vrai fichier
  /// ou fournis par ses métadonnées. `peaksSimulated` le dit explicitement.
  final List<double> peaks;
  final bool peaksSimulated;
  final VoiceStage stage;
  final Language? translatedLanguage;
  final Duration? translatedDuration;
  final AudioRef? originalAudio;
  final AudioRef? translatedAudio;
  final String? originalTranscript;
  final String? translatedTranscript;
  final String? failureMessage;

  /// La version synthétisée est prête à l'écoute.
  bool get hasTranslation =>
      stage == VoiceStage.available &&
      translatedAudio != null &&
      translatedDuration != null;

  bool get hasOriginal => originalAudio != null;

  bool get isWorking => stage.isWorking;

  Duration durationOf(VoiceTrack track) => track == VoiceTrack.translated
      ? (translatedDuration ?? originalDuration)
      : originalDuration;

  AudioRef? audioOf(VoiceTrack track) =>
      track == VoiceTrack.translated ? translatedAudio : originalAudio;

  VoiceNote copyWith({
    VoiceStage? stage,
    Language? translatedLanguage,
    Duration? translatedDuration,
    AudioRef? originalAudio,
    AudioRef? translatedAudio,
    String? originalTranscript,
    String? translatedTranscript,
    String? failureMessage,
    bool clearFailure = false,
  }) {
    return VoiceNote(
      originalLanguage: originalLanguage,
      originalDuration: originalDuration,
      peaks: peaks,
      peaksSimulated: peaksSimulated,
      stage: stage ?? this.stage,
      translatedLanguage: translatedLanguage ?? this.translatedLanguage,
      translatedDuration: translatedDuration ?? this.translatedDuration,
      originalAudio: originalAudio ?? this.originalAudio,
      translatedAudio: translatedAudio ?? this.translatedAudio,
      originalTranscript: originalTranscript ?? this.originalTranscript,
      translatedTranscript: translatedTranscript ?? this.translatedTranscript,
      failureMessage:
          clearFailure ? null : (failureMessage ?? this.failureMessage),
    );
  }
}
