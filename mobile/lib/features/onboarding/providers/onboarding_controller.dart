import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/voice_analysis.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';

final recordingPolicyProvider = Provider<RecordingPolicy>((ref) {
  return RecordingPolicy(
    minimum: Duration(seconds: AlloConfig.minRecordingSeconds),
    target: DemoData.readingDuration,
  );
});

final onboardingProvider =
    NotifierProvider.autoDispose<OnboardingController, OnboardingState>(
  OnboardingController.new,
);

/// Logique de l'onboarding vocal : consentement → enregistrement → aperçu.
/// Les widgets n'appellent jamais les services directement.
class OnboardingController extends Notifier<OnboardingState> {
  late VoiceProfileService _voice;
  late VoicePreviewService _preview;

  Timer? _poll;
  StreamSubscription<Duration>? _playback;
  StreamSubscription<double>? _levels;
  final VoiceGate _gate = VoiceGate();
  final Stopwatch _gateWatch = Stopwatch();
  Duration _lastGateTick = Duration.zero;
  RecordedSample? _sample;
  bool _alive = true;
  bool _recordingActive = false;

  RecordingPolicy get _policy => ref.read(recordingPolicyProvider);

  @override
  OnboardingState build() {
    // Les services sont résolus ici, jamais pendant la destruction.
    _voice = ref.read(voiceProfileServiceProvider);
    _preview = ref.read(voicePreviewServiceProvider);
    ref.onDispose(() {
      _alive = false;
      _poll?.cancel();
      _playback?.cancel();
      _levels?.cancel();
      if (_recordingActive) unawaited(_voice.discardRecording());
      unawaited(_preview.pause());
    });
    return const OnboardingState();
  }

  // --- Navigation -----------------------------------------------------------

  void setConsent(bool value) {
    state = state.copyWith(consent: value);
  }

  void next() {
    if (state.step == 0 && state.consent) {
      state = state.copyWith(step: 1, forward: true, clearNotice: true);
    }
  }

  void continueToPreview() {
    if (state.phase != RecordingPhase.validated) return;
    state = state.copyWith(step: 2, forward: true);
    unawaited(_loadPreview(state.previewLanguage));
  }

  /// Retour d'une étape. Depuis l'aperçu, on repart d'un nouvel enregistrement.
  void back() {
    switch (state.step) {
      case 0:
        return;
      case 1:
        unawaited(_abortRecording());
        state = state.copyWith(step: 0, forward: false);
      case 2:
        unawaited(rerecord());
    }
  }

  // --- Enregistrement -------------------------------------------------------

  Future<void> startOrResume() async {
    switch (state.phase) {
      case RecordingPhase.recording:
      case RecordingPhase.processing:
      case RecordingPhase.validated:
        return;
      case RecordingPhase.paused:
        await _voice.resumeRecording();
        if (!_alive) return;
        _startPolling();
        _listenLevels();
        state = state.copyWith(phase: RecordingPhase.recording);
      case RecordingPhase.ready:
      case RecordingPhase.error:
        final permission = await _voice.requestMicrophone();
        if (!_alive) return;
        if (permission != MicPermission.granted) {
          state = state.copyWith(
            phase: RecordingPhase.error,
            fault: permission == MicPermission.permanentlyDenied
                ? RecordingFault.micBlocked
                : RecordingFault.micDenied,
          );
          return;
        }
        try {
          await _voice.startRecording();
        } catch (_) {
          if (!_alive) return;
          state = state.copyWith(
            phase: RecordingPhase.error,
            fault: RecordingFault.failed,
          );
          return;
        }
        if (!_alive) return;
        _recordingActive = true;
        _gate.reset();
        _startPolling();
        _listenLevels();
        state = state.copyWith(
          phase: RecordingPhase.recording,
          elapsed: Duration.zero,
          voicedElapsed: Duration.zero,
          voiceActive: false,
          clearFault: true,
        );
    }
  }

  Future<void> pause() async {
    if (state.phase != RecordingPhase.recording) return;
    _stopPolling();
    _stopLevels();
    await _voice.pauseRecording();
    if (!_alive) return;
    state = state.copyWith(
      phase: RecordingPhase.paused,
      elapsed: _voice.elapsed,
      voicedElapsed: _gate.voiced,
      voiceActive: false,
    );
  }

  /// Termine l'enregistrement, envoie l'échantillon (avec le consentement) et
  /// attend la préparation du profil. Ignoré avant la durée minimale.
  Future<void> finish() async {
    final recording = state.phase == RecordingPhase.recording ||
        state.phase == RecordingPhase.paused;
    if (!recording || _voice.elapsed < _policy.minimum) return;
    _stopPolling();
    state = state.copyWith(
      phase: RecordingPhase.processing,
      elapsed: _voice.elapsed,
    );
    final consent = state.consent;
    _stopLevels();
    try {
      final sample = await _voice.stopRecording();
      _sample = sample;
      _recordingActive = false;
      final texte =
          DemoData.readingScript.map((ligne) => ligne.text).join(' ');
      await _voice.submitSample(
        sample,
        consentGranted: consent,
        langue: 'fr',
        texte: texte,
      );
      if (!_alive) return;
      state = state.copyWith(
        phase: RecordingPhase.validated,
        voicedElapsed: _gate.voiced,
        voiceActive: false,
      );
    } catch (error) {
      _recordingActive = false;
      debugPrint('Allo : enregistrement non envoyé ($error).');
      if (!_alive) return;
      state = state.copyWith(
        phase: RecordingPhase.error,
        fault: RecordingFault.failed,
      );
    }
  }

  /// Efface l'enregistrement en cours et revient à l'état « prêt ».
  Future<void> restart() async {
    _stopPolling();
    _stopLevels();
    await _voice.discardRecording();
    _recordingActive = false;
    _sample = null;
    _gate.reset();
    if (!_alive) return;
    state = state.copyWith(
      phase: RecordingPhase.ready,
      elapsed: Duration.zero,
      voicedElapsed: Duration.zero,
      voiceActive: false,
      clearFault: true,
    );
  }

  /// Depuis l'aperçu : retour à l'enregistrement, à zéro.
  Future<void> rerecord() async {
    await _stopPlayback();
    await restart();
    if (!_alive) return;
    state = state.copyWith(
      step: 1,
      forward: false,
      previewStatus: PreviewStatus.loading,
      previewPosition: Duration.zero,
      clearClip: true,
    );
  }

  Future<void> _abortRecording() async {
    _stopPolling();
    _stopLevels();
    _gate.reset();
    _sample = null;
    if (_recordingActive) {
      await _voice.discardRecording();
      _recordingActive = false;
    }
    if (!_alive) return;
    state = state.copyWith(
      phase: RecordingPhase.ready,
      elapsed: Duration.zero,
      voicedElapsed: Duration.zero,
      voiceActive: false,
      clearFault: true,
    );
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!_alive) return;
      state = state.copyWith(elapsed: _voice.elapsed);
      // Le texte fait foi : on termine quand il a été lu jusqu'au bout, pas
      // au bout d'un chronomètre.
      if (_gate.voiced >= _policy.target &&
          state.phase == RecordingPhase.recording) {
        unawaited(finish());
      }
    });
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  /// Suit les niveaux du micro : le texte n'avance que quand la voix est là.
  void _listenLevels() {
    _levels?.cancel();
    _gateWatch
      ..reset()
      ..start();
    _lastGateTick = Duration.zero;
    _levels = _voice.levels.levels.listen((level) {
      if (!_alive) return;
      final now = _gateWatch.elapsed;
      final dt = now - _lastGateTick;
      _lastGateTick = now;
      if (dt <= Duration.zero || dt > const Duration(milliseconds: 400)) return;
      _gate.feed(level, dt);
      state = state.copyWith(
        voicedElapsed: _gate.voiced,
        voiceActive: _gate.speaking,
      );
    });
  }

  void _stopLevels() {
    _levels?.cancel();
    _levels = null;
    _gateWatch.stop();
  }

  // --- Aperçu vocal ---------------------------------------------------------

  Future<void> selectPreviewLanguage(Language language) async {
    if (language == state.previewLanguage &&
        state.previewStatus != PreviewStatus.failed) {
      return;
    }
    await _loadPreview(language);
  }

  Future<void> _loadPreview(Language language) async {
    await _stopPlayback();
    if (!_alive) return;
    state = state.copyWith(
      previewLanguage: language,
      previewStatus: PreviewStatus.loading,
      previewPosition: Duration.zero,
      clearClip: true,
    );
    try {
      final clip = await _preview.prepare(language, sample: _sample);
      if (!_alive || state.previewLanguage != language) return;
      state = state.copyWith(
        previewClip: clip,
        previewStatus: PreviewStatus.ready,
      );
    } catch (_) {
      if (!_alive) return;
      state = state.copyWith(previewStatus: PreviewStatus.failed);
    }
  }

  Future<void> togglePreview() async {
    switch (state.previewStatus) {
      case PreviewStatus.loading:
        return;
      case PreviewStatus.failed:
        await _loadPreview(state.previewLanguage);
      case PreviewStatus.playing:
        await _stopPlayback();
        if (!_alive) return;
        state = state.copyWith(previewStatus: PreviewStatus.paused);
      case PreviewStatus.ready:
      case PreviewStatus.paused:
        final clip = state.previewClip;
        if (clip == null) return;
        final from = state.previewPosition >= clip.duration
            ? Duration.zero
            : state.previewPosition;
        state = state.copyWith(
          previewStatus: PreviewStatus.playing,
          previewPosition: from,
        );
        _playback = _preview.play(clip, from: from).listen(
          (position) {
            if (!_alive) return;
            state = state.copyWith(previewPosition: position);
          },
          onDone: () {
            if (!_alive) return;
            state = state.copyWith(
              previewStatus: PreviewStatus.ready,
              previewPosition: Duration.zero,
            );
          },
        );
    }
  }

  Future<void> _stopPlayback() async {
    await _playback?.cancel();
    _playback = null;
    await _preview.pause();
  }

  // --- Validation et suppression -------------------------------------------

  /// Active le profil : crée la voix clonée puis relit le statut du service.
  Future<void> validateProfile() async {
    if (state.submitting) return;
    await _stopPlayback();
    if (!_alive) return;
    state = state.copyWith(submitting: true, clearNotice: true);

    // La voix clonée est la raison d'être de cet enregistrement : on la crée
    // maintenant, pour que les appels la retrouvent sans redemander la voix.
    final profil = await _creerVoixClonee();
    if (!_alive) return;
    if (profil.isNotEmpty) {
      state = state.copyWith(
        submitting: false,
        notice: 'Votre voix est prête : vos appels seront traduits avec elle.',
        completed: true,
      );
      ref.read(voiceProfileStatusProvider.notifier).set(VoiceProfileStatus.ready);
      return;
    }

    try {
      final status = await _voice.fetchStatus();
      if (!_alive) return;
      if (status == VoiceProfileStatus.ready) {
        ref.read(voiceProfileStatusProvider.notifier).set(status);
        state = state.copyWith(submitting: false, completed: true);
      } else {
        state = state.copyWith(
          submitting: false,
          notice: 'Votre profil vocal est encore en préparation. '
              'Réessayez dans un instant.',
        );
      }
    } catch (_) {
      if (!_alive) return;
      state = state.copyWith(
        submitting: false,
        notice: 'Impossible de valider le profil pour le moment.',
      );
    }
  }

  /// Récupère l'identifiant du profil vocal créé par [finish] et le mémorise
  /// dans l'identité d'appel de l'appareil.
  ///
  /// Rend l'identifiant du profil (chaîne vide si ce n'est pas possible : mode
  /// démonstration, pas de service d'appel configuré, réponse indisponible).
  Future<String> _creerVoixClonee() async {
    if (AlloConfig.isDemo || !AlloConfig.hasRelayApi) return '';
    final magasin = ref.read(callIdentityStoreProvider);
    try {
      final response = await ref
          .read(apiClientProvider)
          .get(VoiceRelayContract.myProfilePath);
      final profil =
          VoiceRelayContract.parseVoiceProfileId(response.jsonMap) ?? '';
      if (profil.isNotEmpty) await magasin.merge(profil: profil);
      return profil;
    } catch (error) {
      debugPrint('Allo : voix clonée impossible ($error).');
      return '';
    }
  }

  /// Révoque le consentement et supprime le profil, puis revient au début.
  /// Le message affiché vient du service : il dit si un serveur a confirmé.
  Future<void> revokeAndDelete() async {
    await _stopPlayback();
    final receipt = await _voice.deleteProfile();
    if (!_alive) return;
    ref.read(voiceProfileStatusProvider.notifier).set(VoiceProfileStatus.none);
    state = OnboardingState(forward: false, notice: receipt.message);
  }
}
