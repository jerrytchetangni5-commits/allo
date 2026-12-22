import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';

enum RecordingPhase { ready, recording, paused, processing, validated, error }

enum RecordingFault { micDenied, micBlocked, failed }

enum PreviewStatus { loading, ready, playing, paused, failed }

/// Une ligne du texte à lire, avec le temps de lecture estimé.
@immutable
class ReadingLine {
  const ReadingLine(this.text, this.seconds);

  final String text;
  final double seconds;
}

/// Durées d'enregistrement : minimum pour terminer, cible = fin du texte guidé.
@immutable
class RecordingPolicy {
  const RecordingPolicy({required this.minimum, required this.target});

  final Duration minimum;
  final Duration target;
}

@immutable
class OnboardingState {
  const OnboardingState({
    this.step = 0,
    this.forward = true,
    this.consent = false,
    this.phase = RecordingPhase.ready,
    this.fault,
    this.elapsed = Duration.zero,
    this.voicedElapsed = Duration.zero,
    this.voiceActive = false,
    this.previewLanguage = Language.fr,
    this.previewStatus = PreviewStatus.loading,
    this.previewClip,
    this.previewPosition = Duration.zero,
    this.submitting = false,
    this.completed = false,
    this.notice,
  });

  /// 0 = consentement, 1 = enregistrement, 2 = aperçu.
  final int step;

  /// Sens de la dernière navigation (pour la direction des transitions).
  final bool forward;
  final bool consent;
  final RecordingPhase phase;
  final RecordingFault? fault;
  final Duration elapsed;

  /// Temps de parole réellement détecté : c'est lui qui fait avancer le texte.
  final Duration voicedElapsed;

  /// Vrai quand la voix est détectée à l'instant présent.
  final bool voiceActive;
  final Language previewLanguage;
  final PreviewStatus previewStatus;
  final PreviewClip? previewClip;
  final Duration previewPosition;
  final bool submitting;
  final bool completed;

  /// Message d'information (résultat d'une suppression, profil en préparation…).
  final String? notice;

  OnboardingState copyWith({
    int? step,
    bool? forward,
    bool? consent,
    RecordingPhase? phase,
    RecordingFault? fault,
    bool clearFault = false,
    Duration? elapsed,
    Duration? voicedElapsed,
    bool? voiceActive,
    Language? previewLanguage,
    PreviewStatus? previewStatus,
    PreviewClip? previewClip,
    bool clearClip = false,
    Duration? previewPosition,
    bool? submitting,
    bool? completed,
    String? notice,
    bool clearNotice = false,
  }) {
    return OnboardingState(
      step: step ?? this.step,
      forward: forward ?? this.forward,
      consent: consent ?? this.consent,
      phase: phase ?? this.phase,
      fault: clearFault ? null : (fault ?? this.fault),
      elapsed: elapsed ?? this.elapsed,
      voicedElapsed: voicedElapsed ?? this.voicedElapsed,
      voiceActive: voiceActive ?? this.voiceActive,
      previewLanguage: previewLanguage ?? this.previewLanguage,
      previewStatus: previewStatus ?? this.previewStatus,
      previewClip: clearClip ? null : (previewClip ?? this.previewClip),
      previewPosition: previewPosition ?? this.previewPosition,
      submitting: submitting ?? this.submitting,
      completed: completed ?? this.completed,
      notice: clearNotice ? null : (notice ?? this.notice),
    );
  }
}
