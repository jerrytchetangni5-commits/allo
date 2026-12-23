import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'package:allo/shared/models/voice_note.dart';

enum PlaybackStatus { idle, loading, playing, paused, error }

/// État de la lecture. Un seul message est « courant » à la fois : le service
/// ne lit JAMAIS deux pistes simultanément.
@immutable
class PlaybackSnapshot {
  const PlaybackSnapshot({
    this.messageId,
    this.track,
    this.status = PlaybackStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.errorMessage,
  });

  final String? messageId;
  final VoiceTrack? track;
  final PlaybackStatus status;
  final Duration position;
  final Duration duration;
  final String? errorMessage;

  bool isCurrent(String id) => messageId == id;

  /// Fraction lue (0 à 1) de la piste courante.
  double get fraction => duration.inMilliseconds <= 0
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds)
          .clamp(0.0, 1.0)
          .toDouble();

  PlaybackSnapshot copyWith({
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    String? errorMessage,
  }) {
    return PlaybackSnapshot(
      messageId: messageId,
      track: track,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

abstract class AudioPlayerService {
  /// Vrai pour la démonstration : aucun son n'est produit.
  bool get isSimulated;

  PlaybackSnapshot get current;
  Stream<PlaybackSnapshot> get snapshots;

  /// Démarre la lecture de [source]. Toute lecture en cours est interrompue.
  Future<void> play({
    required String messageId,
    required VoiceTrack track,
    required AudioRef source,
    required Duration duration,
    Duration from = Duration.zero,
  });

  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);
  Future<void> stop();
  void dispose();
}

/// SERVICE SIMULÉ : aucune piste n'est lue, seule la progression est simulée.
class SimulatedAudioPlayerService implements AudioPlayerService {
  final StreamController<PlaybackSnapshot> _controller =
      StreamController<PlaybackSnapshot>.broadcast();
  PlaybackSnapshot _current = const PlaybackSnapshot();
  Timer? _timer;

  static const Duration _step = Duration(milliseconds: 100);

  @override
  bool get isSimulated => true;

  @override
  PlaybackSnapshot get current => _current;

  @override
  Stream<PlaybackSnapshot> get snapshots => _controller.stream;

  void _emit(PlaybackSnapshot next) {
    _current = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_step, (timer) {
      final next = _current.position + _step;
      if (next >= _current.duration) {
        timer.cancel();
        _emit(_current.copyWith(position: _current.duration));
        _emit(const PlaybackSnapshot());
        return;
      }
      _emit(_current.copyWith(position: next));
    });
  }

  @override
  Future<void> play({
    required String messageId,
    required VoiceTrack track,
    required AudioRef source,
    required Duration duration,
    Duration from = Duration.zero,
  }) async {
    _emit(PlaybackSnapshot(
      messageId: messageId,
      track: track,
      status: PlaybackStatus.playing,
      position: from,
      duration: duration,
    ));
    _startTimer();
  }

  @override
  Future<void> pause() async {
    if (_current.messageId == null) return;
    _timer?.cancel();
    _emit(_current.copyWith(status: PlaybackStatus.paused));
  }

  @override
  Future<void> resume() async {
    if (_current.messageId == null) return;
    _emit(_current.copyWith(status: PlaybackStatus.playing));
    _startTimer();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_current.messageId == null) return;
    final bounded = position < Duration.zero
        ? Duration.zero
        : (position > _current.duration ? _current.duration : position);
    _emit(_current.copyWith(position: bounded));
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _emit(const PlaybackSnapshot());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.close();
  }
}

/// Lecture réelle avec `just_audio` : fichier local pour une note que l'on
/// vient d'enregistrer, URL signée (bucket privé) pour les autres.
class JustAudioPlayerService implements AudioPlayerService {
  JustAudioPlayerService({required this.resolveUrl}) {
    _positionSub = _player.positionStream.listen(_onPosition);
    _stateSub = _player.playerStateStream.listen(_onState);
    _durationSub = _player.durationStream.listen(_onDuration);
  }

  /// Transforme un chemin de Storage en URL signée à durée limitée.
  final Future<String> Function(String storagePath) resolveUrl;

  final AudioPlayer _player = AudioPlayer();
  final StreamController<PlaybackSnapshot> _controller =
      StreamController<PlaybackSnapshot>.broadcast();
  late final StreamSubscription<Duration> _positionSub;
  late final StreamSubscription<PlayerState> _stateSub;
  late final StreamSubscription<Duration?> _durationSub;

  PlaybackSnapshot _current = const PlaybackSnapshot();
  String? _loadedKey;

  @override
  bool get isSimulated => false;

  @override
  PlaybackSnapshot get current => _current;

  @override
  Stream<PlaybackSnapshot> get snapshots => _controller.stream;

  void _emit(PlaybackSnapshot next) {
    _current = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  void _onPosition(Duration position) {
    if (_current.messageId == null) return;
    if (_current.status == PlaybackStatus.loading) return;
    _emit(_current.copyWith(position: position));
  }

  void _onDuration(Duration? duration) {
    if (_current.messageId == null || duration == null) return;
    _emit(_current.copyWith(duration: duration));
  }

  void _onState(PlayerState state) {
    if (_current.messageId == null) return;
    if (state.processingState == ProcessingState.completed) {
      unawaited(_resetAfterCompletion());
      return;
    }
    final loading = state.processingState == ProcessingState.loading ||
        state.processingState == ProcessingState.buffering;
    if (loading && _current.status != PlaybackStatus.paused) {
      _emit(_current.copyWith(status: PlaybackStatus.loading));
      return;
    }
    _emit(_current.copyWith(
      status: state.playing ? PlaybackStatus.playing : PlaybackStatus.paused,
    ));
  }

  Future<void> _resetAfterCompletion() async {
    await _player.pause();
    await _player.seek(Duration.zero);
    _emit(_current.copyWith(position: _current.duration));
    _emit(const PlaybackSnapshot());
  }

  @override
  Future<void> play({
    required String messageId,
    required VoiceTrack track,
    required AudioRef source,
    required Duration duration,
    Duration from = Duration.zero,
  }) async {
    final key = '$messageId/${track.name}';
    try {
      _emit(PlaybackSnapshot(
        messageId: messageId,
        track: track,
        status: PlaybackStatus.loading,
        position: from,
        duration: duration,
      ));
      if (_loadedKey != key) {
        await _player.stop();
        final local = source.localPath;
        if (local != null) {
          await _player.setFilePath(local);
        } else {
          final storagePath = source.path;
          if (storagePath == null) {
            throw StateError('Aucune source audio pour cette piste.');
          }
          await _player.setUrl(await resolveUrl(storagePath));
        }
        _loadedKey = key;
      }
      if (from > Duration.zero) await _player.seek(from);
      // `play()` se termine à la fin de la lecture : on ne l'attend pas.
      unawaited(_player.play());
    } catch (error) {
      _loadedKey = null;
      _emit(PlaybackSnapshot(
        messageId: messageId,
        track: track,
        status: PlaybackStatus.error,
        errorMessage: 'Cette note vocale ne peut pas être lue pour le moment.',
      ));
    }
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() async {
    unawaited(_player.play());
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() async {
    await _player.stop();
    _loadedKey = null;
    _emit(const PlaybackSnapshot());
  }

  @override
  void dispose() {
    _positionSub.cancel();
    _stateSub.cancel();
    _durationSub.cancel();
    _player.dispose();
    _controller.close();
  }
}
