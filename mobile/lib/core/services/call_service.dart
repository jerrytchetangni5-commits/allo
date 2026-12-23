import 'dart:async';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/utils/elapsed_clock.dart';

/// Cycle de vie d'un appel traduit. L'interface ne parle qu'à cette interface ;
/// [MockCallService] la simule, [LiveKitCallService] la réalisera.
abstract class CallService {
  bool get isSimulated;

  /// Appels entrants reçus (par notification push ou signal temps réel).
  Stream<IncomingCall> get incomingCalls;

  /// Flux des états de l'appel (phase, étape du pipeline, commandes).
  Stream<CallSnapshot> get snapshots;

  CallSnapshot get current;

  /// Niveaux de la voix captée de l'interlocuteur.
  AudioLevelSource get originalLevels;

  /// Niveaux de la voix traduite diffusée.
  AudioLevelSource get translatedLevels;

  /// Reçoit un appel entrant (par exemple issu du NotificationService).
  Future<void> handleIncomingEvent(IncomingCall call);

  Future<void> acceptCall(IncomingCall call, {required bool withTranslation});
  Future<void> declineCall(IncomingCall call);

  /// Appel sortant demande par le module social (contacts, conversation).
  Future<void> placeCall(CallRequest request);

  /// Appel sortant vers un correspondant (necessite un service d'appel).
  Future<void> startCall(
    CallParty peer, {
    required bool withTranslation,
    Language? target,
  });
  Future<void> setMicrophoneMuted(bool muted);
  Future<void> setTranslationEnabled(bool enabled);
  Future<void> setSpeakerEnabled(bool enabled);
  Future<void> setTargetLanguage(Language language);
  Future<void> hangUp();

  void dispose();
}

/// Rythme du scénario simulé. Les durées sont injectables pour les tests.
class MockCallScript {
  const MockCallScript({
    this.connectDelay = const Duration(milliseconds: 1600),
    this.listening = const Duration(milliseconds: 3200),
    this.transcribing = const Duration(milliseconds: 1100),
    this.translating = const Duration(milliseconds: 1000),
    this.preparingVoice = const Duration(milliseconds: 900),
    this.speaking = const Duration(milliseconds: 3600),
    this.silence = const Duration(milliseconds: 1500),
    this.dropAfter = const Duration(seconds: 40),
    this.reconnectFor = const Duration(seconds: 4),
  });

  final Duration connectDelay;
  final Duration listening;
  final Duration transcribing;
  final Duration translating;
  final Duration preparingVoice;
  final Duration speaking;
  final Duration silence;

  /// Délai avant une coupure simulée ; null pour la désactiver.
  final Duration? dropAfter;
  final Duration reconnectFor;
}

class _Step {
  const _Step(
    this.stage,
    this.duration, {
    this.original = false,
    this.translated = false,
  });

  final PipelineStage stage;
  final Duration duration;
  final bool original;
  final bool translated;
}

/// SERVICE SIMULÉ : aucune connexion, aucun audio. Rejoue en boucle
/// écoute → transcription → traduction → préparation → diffusion, simule une
/// coupure puis une reconnexion, et pilote deux sources de niveaux synthétiques.
class MockCallService implements CallService {
  MockCallService({
    ElapsedClock? clock,
    this.script = const MockCallScript(),
  }) : _clock = clock ?? StopwatchClock();

  final MockCallScript script;
  final ElapsedClock _clock;

  final StreamController<CallSnapshot> _snapshots =
      StreamController<CallSnapshot>.broadcast();
  final StreamController<IncomingCall> _incoming =
      StreamController<IncomingCall>.broadcast();
  final SimulatedLevelSource _original = SimulatedLevelSource(seed: 3);
  final SimulatedLevelSource _translated = SimulatedLevelSource(seed: 9);

  CallSnapshot _current = const CallSnapshot();
  Timer? _connectTimer;
  Timer? _stageTimer;
  Timer? _dropTimer;
  Timer? _reconnectTimer;
  Timer? _clockTimer;

  /// Index de « Préparation de la voix… » dans le cycle de traduction.
  static const int _preparingIndex = 3;

  @override
  bool get isSimulated => true;

  @override
  Stream<IncomingCall> get incomingCalls => _incoming.stream;

  @override
  Stream<CallSnapshot> get snapshots => _snapshots.stream;

  @override
  CallSnapshot get current => _current;

  @override
  AudioLevelSource get originalLevels => _original;

  @override
  AudioLevelSource get translatedLevels => _translated;

  List<_Step> get _cycle => _current.translationEnabled
      ? [
          _Step(PipelineStage.listening, script.listening, original: true),
          _Step(PipelineStage.transcribing, script.transcribing),
          _Step(PipelineStage.translating, script.translating),
          _Step(PipelineStage.preparingVoice, script.preparingVoice),
          _Step(PipelineStage.speakingClone, script.speaking, translated: true),
        ]
      : [
          _Step(PipelineStage.originalAudio, script.listening, original: true),
          _Step(PipelineStage.originalAudio, script.silence),
        ];

  void _emit(CallSnapshot next) {
    _current = next;
    if (!_snapshots.isClosed) _snapshots.add(next);
  }

  @override
  Future<void> handleIncomingEvent(IncomingCall call) async {
    final busy = _current.phase != CallPhase.idle &&
        _current.phase != CallPhase.ended;
    if (busy) return;
    _emit(CallSnapshot(
      call: call,
      phase: CallPhase.ringing,
      targetLanguage: call.targetLanguage,
      translationEnabled: call.translationReady,
    ));
    if (!_incoming.isClosed) _incoming.add(call);
  }

  @override
  Future<void> acceptCall(
    IncomingCall call, {
    required bool withTranslation,
  }) async {
    if (_current.phase != CallPhase.ringing || _current.call?.id != call.id) {
      return;
    }
    _emit(CallSnapshot(
      call: call,
      phase: CallPhase.connecting,
      stage: PipelineStage.connecting,
      translationEnabled: withTranslation && call.translationReady,
      targetLanguage: call.targetLanguage,
    ));
    _connectTimer = Timer(script.connectDelay, _onConnected);
  }

  void _onConnected() {
    if (_current.phase != CallPhase.connecting) return;
    _clock
      ..reset()
      ..start();
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final seconds = _clock.elapsed.inSeconds;
      if (_current.isLive && seconds != _current.elapsed.inSeconds) {
        _emit(_current.copyWith(elapsed: Duration(seconds: seconds)));
      }
    });
    _emit(_current.copyWith(phase: CallPhase.connected));
    _runStep(0);
    _scheduleDrop();
  }

  void _runStep(int index) {
    _stageTimer?.cancel();
    if (_current.phase != CallPhase.connected) return;
    final cycle = _cycle;
    final step = cycle[index % cycle.length];
    _original.active = step.original;
    _translated.active = step.translated;
    _emit(_current.copyWith(stage: step.stage));
    _stageTimer = Timer(step.duration, () => _runStep(index + 1));
  }

  void _scheduleDrop() {
    _dropTimer?.cancel();
    final after = script.dropAfter;
    if (after == null) return;
    _dropTimer = Timer(after, _drop);
  }

  void _drop() {
    if (_current.phase != CallPhase.connected) return;
    _stageTimer?.cancel();
    _original.active = false;
    _translated.active = false;
    _emit(_current.copyWith(
      phase: CallPhase.reconnecting,
      stage: PipelineStage.reconnecting,
    ));
    _reconnectTimer = Timer(script.reconnectFor, () {
      if (_current.phase != CallPhase.reconnecting) return;
      _emit(_current.copyWith(phase: CallPhase.connected));
      _runStep(0);
      _scheduleDrop();
    });
  }

  @override
  /// Appel sortant simule : on fabrique l'appel entrant puis on le deroule,
  /// pour que l'interface suive exactement le meme chemin.
  @override
  Future<void> placeCall(CallRequest request) => startCall(
        CallParty(
          id: request.contactId,
          name: request.contactName,
          subtitle: request.contactSubtitle,
          language: request.contactLanguage,
        ),
        withTranslation: true,
        target: request.myLanguage,
      );

  @override
  Future<void> startCall(
    CallParty peer, {
    required bool withTranslation,
    Language? target,
  }) async {
    final appel = IncomingCall(
      id: 'mock-out-${DateTime.now().millisecondsSinceEpoch}',
      caller: peer,
      targetLanguage: target ?? Language.fr,
      translationReady: withTranslation,
    );
    await handleIncomingEvent(appel);
    await acceptCall(appel, withTranslation: withTranslation);
  }

  @override
  Future<void> declineCall(IncomingCall call) async {
    if (_current.phase != CallPhase.ringing) return;
    _emit(const CallSnapshot());
  }

  @override
  Future<void> setMicrophoneMuted(bool muted) async =>
      _emit(_current.copyWith(micMuted: muted));

  @override
  Future<void> setSpeakerEnabled(bool enabled) async =>
      _emit(_current.copyWith(speakerOn: enabled));

  @override
  Future<void> setTranslationEnabled(bool enabled) async {
    _emit(_current.copyWith(translationEnabled: enabled));
    if (_current.phase == CallPhase.connected) _runStep(0);
  }

  @override
  Future<void> setTargetLanguage(Language language) async {
    if (language == _current.targetLanguage) return;
    _emit(_current.copyWith(targetLanguage: language));
    if (_current.phase == CallPhase.connected && _current.translationEnabled) {
      _runStep(_preparingIndex);
    }
  }

  @override
  Future<void> hangUp() async {
    _cancelTimers();
    _clock.stop();
    _original.active = false;
    _translated.active = false;
    if (_current.phase == CallPhase.idle) return;
    _emit(_current.copyWith(phase: CallPhase.ended));
  }

  void _cancelTimers() {
    _connectTimer?.cancel();
    _stageTimer?.cancel();
    _dropTimer?.cancel();
    _reconnectTimer?.cancel();
    _clockTimer?.cancel();
  }

  @override
  void dispose() {
    _cancelTimers();
    _original.dispose();
    _translated.dispose();
    _snapshots.close();
    _incoming.close();
  }
}
