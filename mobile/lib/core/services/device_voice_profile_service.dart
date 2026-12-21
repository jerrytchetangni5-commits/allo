import 'dart:async';
import 'dart:io';

import 'package:record/record.dart';

import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/core/utils/elapsed_clock.dart';

/// Niveaux du micro réel, convertis en 0–1.
///
/// `record` fournit une amplitude en dBFS (typiquement −60 à 0). On la ramène dans
/// l'intervalle attendu par l'interface : 0 = silence, 1 = saturation.
class MicrophoneLevelSource implements AudioLevelSource {
  MicrophoneLevelSource(this._recorder);

  final AudioRecorder _recorder;
  final StreamController<double> _controller =
      StreamController<double>.broadcast();
  StreamSubscription<Amplitude>? _subscription;

  @override
  Stream<double> get levels => _controller.stream;

  @override
  bool get isSimulated => false;

  /// Branche le flux d'amplitudes ; à appeler au démarrage de l'enregistrement.
  void listen() {
    _subscription ??= _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 80))
        .listen((amplitude) {
      if (_controller.isClosed) return;
      _controller.add(_normalise(amplitude.current));
    });
  }

  /// Coupe le flux et remet le niveau à zéro (fin d'enregistrement).
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    if (!_controller.isClosed) _controller.add(0);
  }

  static double _normalise(double dbfs) {
    // Échelle calée sur la plage de la parole, pas sur l'échelle théorique du micro.
    //
    // Avant : 0 correspondait à −60 dBFS. Or le bruit de fond d'un téléphone dans
    // une pièce calme est déjà à −45/−50 dBFS : tout était donc « parole » en
    // permanence, et le surlignage ne s'arrêtait jamais. Ici il faut atteindre
    // −50 dBFS pour décoller, et −10 dBFS sature.
    const silence = -50.0;
    const fort = -10.0;
    final valeur = (dbfs - silence) / (fort - silence);
    return valeur.clamp(0.0, 1.0).toDouble();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (!_controller.isClosed) _controller.close();
  }
}

/// Enregistrement **réel** du micro, avec envoi encore simulé.
///
/// Ce service corrige trois défauts constatés dans le parcours d'onboarding :
///  * l'aperçu n'avait aucun son à jouer : l'échantillon était purement fictif ;
///  * sa durée était une constante, donc plus courte que l'enregistrement ;
///  * le texte de lecture avançait au temps de l'horloge, pas au rythme de la voix.
///
/// Il produit désormais un vrai fichier audio local, et expose les niveaux réels
/// du micro pour que le guide de lecture suive l'utilisateur.
///
/// [isSimulated] reste `true` : aucun profil n'est créé côté serveur à ce stade.
/// L'audio, lui, est bien réel et ne quitte pas l'appareil.
class DeviceVoiceProfileService implements VoiceProfileService {
  DeviceVoiceProfileService({
    AudioRecorder? recorder,
    ElapsedClock? clock,
    VoiceProfileStatus initialStatus = VoiceProfileStatus.none,
    this.latency = const Duration(milliseconds: 1200),
  })  : _recorder = recorder ?? AudioRecorder(),
        _clock = clock ?? StopwatchClock(),
        _status = initialStatus {
    // Impératif : la source de niveaux doit écouter **le même** enregistreur que
    // celui qui capte, sinon les niveaux restent à zéro et le guide ne suit rien.
    _levels = MicrophoneLevelSource(_recorder);
  }

  final AudioRecorder _recorder;
  final ElapsedClock _clock;
  late final MicrophoneLevelSource _levels;
  final Duration latency;
  VoiceProfileStatus _status;
  String? _filePath;

  @override
  bool get isSimulated => true;

  @override
  AudioLevelSource get levels => _levels;

  @override
  Duration get elapsed => _clock.elapsed;

  /// Chemin du dernier enregistrement terminé (nul avant le premier).
  String? get lastSamplePath => _filePath;

  @override
  Future<MicPermission> requestMicrophone() async {
    final accorde = await _recorder.hasPermission();
    return accorde ? MicPermission.granted : MicPermission.denied;
  }

  @override
  Future<void> startRecording() async {
    final dossier = Directory.systemTemp.path;
    final chemin =
        '$dossier/allo_sample_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: chemin);
    _filePath = chemin;
    _clock
      ..reset()
      ..start();
    _levels.listen();
  }

  @override
  Future<void> pauseRecording() async {
    _clock.stop();
    await _recorder.pause();
    await _levels.stop();
  }

  @override
  Future<void> resumeRecording() async {
    _clock.start();
    await _recorder.resume();
    _levels.listen();
  }

  @override
  Future<RecordedSample> stopRecording() async {
    _clock.stop();
    await _levels.stop();
    final chemin = await _recorder.stop();
    if (chemin != null) _filePath = chemin;
    return RecordedSample(
      duration: _clock.elapsed,
      isSimulated: true,
      filePath: _filePath,
    );
  }

  @override
  Future<void> discardRecording() async {
    _clock
      ..stop()
      ..reset();
    if (await _recorder.isRecording()) {
      await _recorder.stop();
    }
    await _levels.stop();
    await _supprimerFichier();
  }

  Future<void> _supprimerFichier() async {
    final chemin = _filePath;
    _filePath = null;
    if (chemin == null) return;
    try {
      final fichier = File(chemin);
      if (fichier.existsSync()) await fichier.delete();
    } catch (_) {
      // Un fichier temporaire déjà effacé ne doit pas faire échouer la navigation.
    }
  }

  @override
  Future<void> submitSample(
    RecordedSample sample, {
    required bool consentGranted,
  }) async {
    if (!consentGranted) {
      throw StateError('Consentement explicite requis avant tout envoi.');
    }
    // Aucun envoi : le relais n'est pas encore branché. On garde une latence
    // visible pour que l'écran traduise une préparation réelle.
    await Future<void>.delayed(latency);
    _status = VoiceProfileStatus.ready;
  }

  @override
  Future<VoiceProfileStatus> fetchStatus() async => _status;

  @override
  Future<DeletionReceipt> deleteProfile() async {
    await _supprimerFichier();
    _status = VoiceProfileStatus.none;
    return const DeletionReceipt(
      serverConfirmed: false,
      message: "Échantillon local supprimé. Aucun serveur n'a confirmé "
          'la suppression : le relais n\'est pas encore branché.',
    );
  }

  @override
  void dispose() {
    _levels.dispose();
    unawaited(_recorder.dispose());
  }
}
