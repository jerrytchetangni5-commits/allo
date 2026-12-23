import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/voice_recorder_service.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/conversation/providers/conversation_controller.dart';

enum RecorderPhase { idle, starting, recording, error }

@immutable
class RecorderState {
  const RecorderState({
    this.phase = RecorderPhase.idle,
    this.locked = false,
    this.elapsed = Duration.zero,
    this.cancelArmed = false,
    this.message,
  });

  final RecorderPhase phase;

  /// Enregistrement verrouillé : boutons Annuler / Envoyer, sans maintenir.
  final bool locked;
  final Duration elapsed;

  /// Le doigt est dans la zone « relâcher pour annuler ».
  final bool cancelArmed;

  /// Erreur (permission, micro…) ou indication (note trop courte).
  final String? message;

  bool get isRecording => phase == RecorderPhase.recording;
  bool get isBusy =>
      phase == RecorderPhase.starting || phase == RecorderPhase.recording;
}

/// Machine à états de l'enregistrement d'une note vocale. Deux façons de
/// l'utiliser : maintenir le micro (glisser pour annuler ou verrouiller) ou
/// toucher une fois (enregistrement verrouillé, boutons explicites : c'est
/// l'alternative accessible aux gestes).
class RecorderController extends Notifier<RecorderState> {
  late VoiceRecorderService _recorder;
  Timer? _ticker;
  Timer? _messageTimer;
  bool _disposed = false;
  bool _releaseRequested = false;

  @override
  RecorderState build() {
    _disposed = false;
    _recorder = ref.watch(voiceRecorderServiceProvider);
    ref.onDispose(() {
      _disposed = true;
      _ticker?.cancel();
      _messageTimer?.cancel();
      unawaited(_recorder.cancel().catchError((Object _) {}));
    });
    return const RecorderState();
  }

  /// Démarre l'enregistrement. [locked] : vrai pour un simple toucher.
  Future<void> begin({required bool locked}) async {
    if (state.isBusy) return;
    _releaseRequested = false;
    _messageTimer?.cancel();
    state = RecorderState(phase: RecorderPhase.starting, locked: locked);
    bool granted;
    try {
      granted = await _recorder.ensurePermission();
    } catch (_) {
      granted = false;
    }
    if (_disposed) return;
    if (!granted) {
      _fail(
        'Le micro est désactivé pour Allo. Autorisez-le dans les réglages du '
        'téléphone, puis réessayez.',
      );
      return;
    }
    try {
      await _recorder.start();
    } catch (error) {
      if (!_disposed) _fail(AppFailure.from(error).message);
      return;
    }
    if (_disposed) {
      unawaited(_recorder.cancel().catchError((Object _) {}));
      return;
    }
    AlloHaptics.play(HapticKind.medium);
    state = RecorderState(phase: RecorderPhase.recording, locked: locked);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed || !state.isRecording) return;
      final elapsed = _recorder.elapsed;
      if (elapsed.inSeconds >= AlloConfig.maxVoiceNoteSeconds) {
        unawaited(finish(send: true));
        return;
      }
      state = RecorderState(
        phase: RecorderPhase.recording,
        locked: state.locked,
        elapsed: elapsed,
        cancelArmed: state.cancelArmed,
      );
    });
    // Le doigt a été relevé pendant le démarrage : on termine tout de suite.
    if (_releaseRequested && !state.locked) {
      unawaited(finish(send: true));
    }
  }

  /// Le doigt a quitté le micro (mode « maintenir »).
  void release() {
    if (state.phase == RecorderPhase.starting) {
      _releaseRequested = true;
      return;
    }
    if (state.isRecording && !state.locked) {
      unawaited(finish(send: !state.cancelArmed));
    }
  }

  void lock() {
    if (!state.isRecording || state.locked) return;
    AlloHaptics.play(HapticKind.selection);
    state = RecorderState(
      phase: RecorderPhase.recording,
      locked: true,
      elapsed: state.elapsed,
    );
  }

  void armCancel(bool armed) {
    if (!state.isRecording || state.cancelArmed == armed) return;
    if (armed) AlloHaptics.play(HapticKind.selection);
    state = RecorderState(
      phase: RecorderPhase.recording,
      locked: state.locked,
      elapsed: state.elapsed,
      cancelArmed: armed,
    );
  }

  /// Termine l'enregistrement. [send] : envoyer la note, sinon l'abandonner.
  Future<void> finish({required bool send}) async {
    if (!state.isRecording) return;
    _ticker?.cancel();
    final elapsed = _recorder.elapsed;
    state = const RecorderState();
    if (!send) {
      AlloHaptics.play(HapticKind.heavy);
      await _recorder.cancel();
      return;
    }
    if (elapsed.inMilliseconds < AlloConfig.minVoiceNoteMilliseconds) {
      await _recorder.cancel();
      if (!_disposed) {
        _flash('Note trop courte : maintenez le micro et parlez.');
      }
      return;
    }
    try {
      final note = await _recorder.stop();
      if (_disposed) return;
      AlloHaptics.play(HapticKind.light);
      await ref.read(conversationControllerProvider.notifier).sendVoice(note);
    } catch (error) {
      if (!_disposed) _fail(AppFailure.from(error).message);
    }
  }

  Future<void> cancel() => finish(send: false);

  void clearMessage() {
    _messageTimer?.cancel();
    if (state.message != null) state = const RecorderState();
  }

  void _fail(String message) {
    _ticker?.cancel();
    state = RecorderState(phase: RecorderPhase.error, message: message);
    _scheduleClear();
  }

  void _flash(String message) {
    state = RecorderState(message: message);
    _scheduleClear();
  }

  void _scheduleClear() {
    _messageTimer?.cancel();
    _messageTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed && !state.isBusy) state = const RecorderState();
    });
  }
}

final recorderControllerProvider =
    NotifierProvider.autoDispose<RecorderController, RecorderState>(
  RecorderController.new,
);
