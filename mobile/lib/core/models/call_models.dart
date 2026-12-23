import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show ImageProvider;

import 'package:allo/core/models/language.dart';

/// Interlocuteur d'un appel.
@immutable
class CallParty {
  const CallParty({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.language,
    this.photo,
  });

  final String id;
  final String name;

  /// Information pertinente affichée sous le nom (ville, pays…).
  final String subtitle;

  /// Langue parlée par l'interlocuteur.
  final Language language;

  /// Photo optionnelle ; à défaut, un monogramme est dessiné.
  final ImageProvider? photo;

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts[1].substring(0, 1))
        .toUpperCase();
  }
}

/// Appel entrant, tel que reçu d'une notification ou d'un signal temps réel.
@immutable
class IncomingCall {
  const IncomingCall({
    required this.id,
    required this.caller,
    required this.targetLanguage,
    this.translationReady = true,
  });

  final String id;
  final CallParty caller;

  /// Langue dans laquelle l'utilisateur entendra son interlocuteur.
  final Language targetLanguage;

  /// La traduction vocale est-elle disponible pour cet appel ?
  final bool translationReady;
}

/// Étapes de la chaîne de traduction exposées à l'interface.
enum PipelineStage {
  connecting,
  reconnecting,
  listening,
  transcribing,
  translating,
  preparingVoice,
  speakingClone,
  originalAudio,
}

enum CallPhase { idle, ringing, connecting, connected, reconnecting, ended }

/// Une réplique de l'échange : ce qui a été dit, et ce que la traduction en a fait.
@immutable
class TranscriptLine {
  const TranscriptLine({
    required this.speaker,
    required this.language,
    required this.original,
    required this.translation,
    this.isMine = false,
  });

  /// Identité du locuteur dans l'appel.
  final String speaker;

  /// Langue dans laquelle il a parlé (code : fr, en, es).
  final String language;

  /// Ce qui a été dit, dans sa langue.
  final String original;

  /// Ce que l'autre côté a entendu (et lit ici).
  final String translation;

  /// Vrai si c'est l'utilisateur lui-même qui a parlé.
  final bool isMine;
}

/// Photographie immuable de l'état d'un appel.
@immutable
class CallSnapshot {
  const CallSnapshot({
    this.call,
    this.phase = CallPhase.idle,
    this.stage = PipelineStage.connecting,
    this.micMuted = false,
    this.translationEnabled = true,
    this.speakerOn = false,
    this.targetLanguage = Language.fr,
    this.elapsed = Duration.zero,
    this.transcript = const <TranscriptLine>[],
  });

  final IncomingCall? call;
  final CallPhase phase;
  final PipelineStage stage;
  final bool micMuted;
  final bool translationEnabled;
  final bool speakerOn;
  final Language targetLanguage;
  final Duration elapsed;

  /// Les dernières répliques de l'échange, dans l'ordre, texte d'origine et
  /// traduction. Rien n'est persisté : la liste vit le temps de l'appel.
  final List<TranscriptLine> transcript;

  bool get isLive =>
      phase == CallPhase.connecting ||
      phase == CallPhase.connected ||
      phase == CallPhase.reconnecting;

  CallSnapshot copyWith({
    IncomingCall? call,
    CallPhase? phase,
    PipelineStage? stage,
    bool? micMuted,
    bool? translationEnabled,
    bool? speakerOn,
    Language? targetLanguage,
    Duration? elapsed,
    List<TranscriptLine>? transcript,
  }) {
    return CallSnapshot(
      call: call ?? this.call,
      phase: phase ?? this.phase,
      stage: stage ?? this.stage,
      micMuted: micMuted ?? this.micMuted,
      translationEnabled: translationEnabled ?? this.translationEnabled,
      speakerOn: speakerOn ?? this.speakerOn,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      elapsed: elapsed ?? this.elapsed,
      transcript: transcript ?? this.transcript,
    );
  }

  /// Ajoute une réplique (les plus anciennes sortent au-delà de [keep]).
  CallSnapshot plus(TranscriptLine line, {int keep = 30}) {
    final lignes = [...transcript, line];
    return copyWith(
      transcript: lignes.length > keep
          ? lignes.sublist(lignes.length - keep)
          : lignes,
    );
  }
}
