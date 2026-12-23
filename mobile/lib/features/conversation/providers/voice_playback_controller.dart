import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/providers.dart';
import 'package:allo/core/services/audio_player_service.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';

@immutable
class PlaybackState {
  const PlaybackState({
    this.snapshot = const PlaybackSnapshot(),
    this.fractions = const <String, double>{},
    this.selectedTracks = const <String, VoiceTrack>{},
  });

  /// Lecture courante : un seul message à la fois.
  final PlaybackSnapshot snapshot;

  /// Position retenue (0 à 1) des messages interrompus.
  final Map<String, double> fractions;

  /// Piste choisie par l'utilisateur pour chaque message.
  final Map<String, VoiceTrack> selectedTracks;

  double progressOf(String messageId) => snapshot.messageId == messageId
      ? snapshot.fraction
      : (fractions[messageId] ?? 0);

  bool isActive(String messageId) =>
      snapshot.messageId == messageId &&
      (snapshot.status == PlaybackStatus.playing ||
          snapshot.status == PlaybackStatus.loading);

  bool isLoading(String messageId) =>
      snapshot.messageId == messageId &&
      snapshot.status == PlaybackStatus.loading;

  bool hasError(String messageId) =>
      snapshot.messageId == messageId &&
      snapshot.status == PlaybackStatus.error;
}

/// Piste effectivement utilisée pour un message : le choix de l'utilisateur
/// s'il est possible, sinon la traduction (message reçu, quand elle est prête),
/// sinon l'original.
VoiceTrack resolveTrack(
  VoiceMessage message, {
  required bool mine,
  VoiceTrack? selected,
}) {
  if (selected != null) {
    if (selected == VoiceTrack.translated && !message.note.hasTranslation) {
      return VoiceTrack.original;
    }
    return selected;
  }
  return (!mine && message.note.hasTranslation)
      ? VoiceTrack.translated
      : VoiceTrack.original;
}

/// Lecture des notes vocales. Garantit une seule piste audio à la fois, la
/// reprise là où l'on s'était arrêté et une bascule original / traduit qui
/// conserve la position (proportionnellement à la durée de chaque piste).
class VoicePlaybackController extends Notifier<PlaybackState> {
  late AudioPlayerService _player;

  @override
  PlaybackState build() {
    _player = ref.watch(audioPlayerServiceProvider);
    final subscription = _player.snapshots.listen(_onSnapshot);
    ref.onDispose(subscription.cancel);
    return const PlaybackState();
  }

  void _onSnapshot(PlaybackSnapshot next) {
    final previous = state.snapshot;
    var fractions = state.fractions;
    if (previous.messageId != null && next.messageId != previous.messageId) {
      if (previous.fraction >= 0.97) {
        // Lecture terminée : le message repart du début.
        fractions = {...fractions}..remove(previous.messageId);
      } else {
        // Lecture interrompue : on retient où l'on en était.
        fractions = {...fractions, previous.messageId!: previous.fraction};
      }
    }
    state = PlaybackState(
      snapshot: next,
      fractions: fractions,
      selectedTracks: state.selectedTracks,
    );
  }

  /// Piste actuellement choisie : celle de l'utilisateur, sinon la traduction
  /// pour un message reçu quand elle est prête, sinon l'original.
  VoiceTrack trackFor(VoiceMessage message, {required bool mine}) =>
      resolveTrack(message, mine: mine, selected: state.selectedTracks[message.id]);

  /// Lecture / pause / reprise de la piste choisie.
  Future<void> toggle(VoiceMessage message, {required bool mine}) async {
    final track = trackFor(message, mine: mine);
    final source = message.note.audioOf(track);
    if (source == null) return;
    final current = state.snapshot;
    final sameTrack = current.messageId == message.id && current.track == track;
    if (sameTrack &&
        (current.status == PlaybackStatus.playing ||
            current.status == PlaybackStatus.loading)) {
      await _player.pause();
      return;
    }
    if (sameTrack && current.status == PlaybackStatus.paused) {
      await _player.resume();
      return;
    }
    final duration = message.note.durationOf(track);
    final fraction = state.fractions[message.id] ?? 0;
    // `play` interrompt toute autre lecture : jamais deux pistes en même temps.
    await _player.play(
      messageId: message.id,
      track: track,
      source: source,
      duration: duration,
      from: duration * fraction,
    );
  }

  /// Bascule entre « Voix traduite » et « Audio original ». La piste en cours
  /// est arrêtée avant d'ouvrir l'autre ; la position est conservée en
  /// proportion de la durée, et la lecture reprend si elle était active.
  Future<void> selectTrack(
    VoiceMessage message,
    VoiceTrack track, {
    required bool mine,
  }) async {
    if (trackFor(message, mine: mine) == track) return;
    final current = state.snapshot;
    final isCurrent = current.messageId == message.id;
    final wasPlaying = isCurrent &&
        (current.status == PlaybackStatus.playing ||
            current.status == PlaybackStatus.loading);
    final fraction =
        isCurrent ? current.fraction : (state.fractions[message.id] ?? 0);
    state = PlaybackState(
      snapshot: state.snapshot,
      fractions: {...state.fractions, message.id: fraction},
      selectedTracks: {...state.selectedTracks, message.id: track},
    );
    if (!isCurrent) return;
    await _player.stop();
    if (!wasPlaying) {
      state = PlaybackState(
        snapshot: state.snapshot,
        fractions: {...state.fractions, message.id: fraction},
        selectedTracks: state.selectedTracks,
      );
      return;
    }
    final source = message.note.audioOf(track);
    if (source == null) return;
    final duration = message.note.durationOf(track);
    await _player.play(
      messageId: message.id,
      track: track,
      source: source,
      duration: duration,
      from: duration * fraction,
    );
  }

  /// Déplace la lecture (glissement sur la forme d'onde), de 0 à 1.
  Future<void> seekTo(
    VoiceMessage message,
    double fraction, {
    required bool mine,
  }) async {
    final bounded = fraction.clamp(0.0, 1.0).toDouble();
    final track = trackFor(message, mine: mine);
    if (state.snapshot.messageId == message.id) {
      await _player.seek(message.note.durationOf(track) * bounded);
    } else {
      state = PlaybackState(
        snapshot: state.snapshot,
        fractions: {...state.fractions, message.id: bounded},
        selectedTracks: state.selectedTracks,
      );
    }
  }

  Future<void> stop() => _player.stop();
}

final voicePlaybackProvider =
    NotifierProvider<VoicePlaybackController, PlaybackState>(
  VoicePlaybackController.new,
);
