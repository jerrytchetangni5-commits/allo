import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/features/onboarding/models/onboarding_models.dart';

final recordingPolicyProvider = Provider<RecordingPolicy>((ref) {
  return RecordingPolicy(
    minimum: const Duration(seconds: AlloConfig.minRecordingSeconds),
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
  bool _alive = true;
  bool _recordingActive = false;

  /// Dernier niveau micro connu (0-1), pour ne compter que le temps parle.
  StreamSubscription<double>? _levelsSub;
  double _lastLevel = 0;
  Duration _spoken = Duration.zero;

  /// Détection de parole par plancher de bruit.
  ///
  /// Historique du défaut : un seuil absolu échouait (le bruit ambiant d'un
  /// téléphone dépasse largement −50 dBFS), et une détection « relative au
  /// min/max » échouait aussi (il y a toujours une petite fluctuation dans le
  /// bruit, donc le texte avançait même en silence).
  ///
  /// Méthode retenue, celle d'un détecteur vocal simple :
  ///  1. on garde 3 s de mesures et on prend le **10ᵉ centile** = plancher de bruit ;
  ///  2. parler = dépasser ce plancher de **8 dB** (0.2 en unité normalisée) ;
  ///  3. revenir au silence en dessous de **4 dB** au-dessus du plancher ;
  ///  4. il faut **2 mesures consécutives** pour basculer : un claquement isolé
  ///     ne déclenche rien.
  static const int _fenetreNiveaux = 60; // 60 × 50 ms = 3 s
  static const int _rangPlancher = 6; // 10ᵉ centile de la fenêtre
  static const double _sautParole = 0.20; // +8 dB au-dessus du plancher
  static const double _sautSilence = 0.10; // +4 dB
  static const int _mesuresPourBasculer = 2;
  final List<double> _niveaux = <double>[];
  bool _parle = false;
  int _hautDepuis = 0;
  int _basDepuis = 0;

  RecordingPolicy get _policy => ref.read(recordingPolicyProvider);

  @override
  OnboardingState build() {
    // Les services sont résolus ici, jamais pendant la destruction.
    _voice = ref.read(voiceProfileServiceProvider);
    _preview = ref.read(voicePreviewServiceProvider);
    _levelsSub = _voice.levels.levels.listen((niveau) => _lastLevel = niveau);
    ref.onDispose(() {
      _alive = false;
      _poll?.cancel();
      _playback?.cancel();
      _levelsSub?.cancel();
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
        _startPolling();
        _spoken = Duration.zero;
        _lastLevel = 0;
        _parle = false;
        _niveaux.clear();
        _hautDepuis = 0;
        _basDepuis = 0;
        state = state.copyWith(
          phase: RecordingPhase.recording,
          elapsed: Duration.zero,
          spokenElapsed: Duration.zero,
          clearFault: true,
        );
    }
  }

  Future<void> pause() async {
    if (state.phase != RecordingPhase.recording) return;
    _stopPolling();
    await _voice.pauseRecording();
    if (!_alive) return;
    state = state.copyWith(
      phase: RecordingPhase.paused,
      elapsed: _voice.elapsed,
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
    try {
      final sample = await _voice.stopRecording();
      _recordingActive = false;
      await _voice.submitSample(sample, consentGranted: consent);
      if (!_alive) return;
      state = state.copyWith(
        phase: RecordingPhase.validated,
        recordedDuration: sample.duration,
        recordedPath: sample.filePath,
      );
    } catch (_) {
      _recordingActive = false;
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
    await _voice.discardRecording();
    _recordingActive = false;
    if (!_alive) return;
    _spoken = Duration.zero;
    _parle = false;
    _hautDepuis = 0;
    _basDepuis = 0;
    state = state.copyWith(
      phase: RecordingPhase.ready,
      elapsed: Duration.zero,
      spokenElapsed: Duration.zero,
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
    if (_recordingActive) {
      await _voice.discardRecording();
      _recordingActive = false;
    }
    if (!_alive) return;
    state = state.copyWith(
      phase: RecordingPhase.ready,
      elapsed: Duration.zero,
      clearFault: true,
    );
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!_alive) return;
      final elapsed = _voice.elapsed;
      // Le guide de lecture suit la voix : on n'avance que si l'utilisateur parle.
      _niveaux.add(_lastLevel);
      if (_niveaux.length > _fenetreNiveaux) _niveaux.removeAt(0);

      final tries = List<double>.from(_niveaux)..sort();
      final plancher = tries[tries.length <= _rangPlancher ? 0 : _rangPlancher];

      final auDessus = _lastLevel - plancher;
      if (auDessus >= _sautParole) {
        _hautDepuis++;
        _basDepuis = 0;
      } else if (auDessus <= _sautSilence) {
        _basDepuis++;
        _hautDepuis = 0;
      }

      if (!_parle && _hautDepuis >= _mesuresPourBasculer) {
        _parle = true;
      } else if (_parle && _basDepuis >= _mesuresPourBasculer) {
        _parle = false;
      }

      if (_parle) {
        _spoken += const Duration(milliseconds: 50);
      }
      state = state.copyWith(
        elapsed: elapsed,
        spokenElapsed: _spoken,
        micLevel: _lastLevel,
        isSpeaking: _parle,
      );
      if (elapsed >= _policy.target &&
          state.phase == RecordingPhase.recording) {
        unawaited(finish());
      }
    });
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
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
      final clip = await _preview.prepare(
        language,
        duration: state.recordedDuration,
        audioPath: state.recordedPath,
      );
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

  /// Active le profil : relit le statut auprès du service.
  Future<void> validateProfile() async {
    if (state.submitting) return;
    await _stopPlayback();
    if (!_alive) return;
    state = state.copyWith(submitting: true, clearNotice: true);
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
