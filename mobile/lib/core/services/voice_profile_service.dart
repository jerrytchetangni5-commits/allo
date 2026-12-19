import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/utils/elapsed_clock.dart';

/// Gestion du profil vocal de l'utilisateur : enregistrer sa propre voix,
/// l'envoyer avec son consentement, connaître le statut, tout supprimer.
///
/// Règles de sécurité attendues des implémentations :
///  * seul l'utilisateur connecté enregistre et clone sa propre voix ;
///  * l'envoi exige un consentement explicite ([submitSample]) ;
///  * aucun échantillon n'est conservé au-delà de l'envoi, ni écrit dans les logs ;
///  * [deleteProfile] ne dit « supprimé côté serveur » que si le serveur l'a confirmé.
abstract class VoiceProfileService {
  /// Vrai pour les services de démonstration.
  bool get isSimulated;

  /// Niveaux audio du micro pendant l'enregistrement.
  AudioLevelSource get levels;

  /// Durée enregistrée depuis le démarrage (hors pauses).
  Duration get elapsed;

  Future<MicPermission> requestMicrophone();
  Future<void> startRecording();
  Future<void> pauseRecording();
  Future<void> resumeRecording();
  Future<RecordedSample> stopRecording();

  /// Abandonne l'enregistrement en cours et efface l'échantillon local.
  Future<void> discardRecording();

  /// Envoie l'échantillon pour créer le profil vocal.
  Future<void> submitSample(
    RecordedSample sample, {
    required bool consentGranted,
  });

  Future<VoiceProfileStatus> fetchStatus();

  /// Révoque le consentement et demande la suppression du profil.
  Future<DeletionReceipt> deleteProfile();

  void dispose();
}

/// SERVICE SIMULÉ : aucun micro n'est utilisé, rien n'est envoyé nulle part.
class MockVoiceProfileService implements VoiceProfileService {
  MockVoiceProfileService({
    SimulatedLevelSource? levels,
    ElapsedClock? clock,
    MicPermission permission = MicPermission.granted,
    VoiceProfileStatus initialStatus = VoiceProfileStatus.none,
    this.latency = const Duration(milliseconds: 1600),
  })  : _levels = levels ?? SimulatedLevelSource(seed: 11),
        _clock = clock ?? StopwatchClock(),
        _permission = permission,
        _status = initialStatus;

  final SimulatedLevelSource _levels;
  final ElapsedClock _clock;
  final MicPermission _permission;
  final Duration latency;
  VoiceProfileStatus _status;

  @override
  bool get isSimulated => true;

  @override
  AudioLevelSource get levels => _levels;

  @override
  Duration get elapsed => _clock.elapsed;

  @override
  Future<MicPermission> requestMicrophone() async => _permission;

  @override
  Future<void> startRecording() async {
    _clock
      ..reset()
      ..start();
    _levels.active = true;
  }

  @override
  Future<void> pauseRecording() async {
    _clock.stop();
    _levels.active = false;
  }

  @override
  Future<void> resumeRecording() async {
    _clock.start();
    _levels.active = true;
  }

  @override
  Future<RecordedSample> stopRecording() async {
    _clock.stop();
    _levels.active = false;
    return RecordedSample(duration: _clock.elapsed, isSimulated: true);
  }

  @override
  Future<void> discardRecording() async {
    _clock
      ..stop()
      ..reset();
    _levels.active = false;
  }

  @override
  Future<void> submitSample(
    RecordedSample sample, {
    required bool consentGranted,
  }) async {
    if (!consentGranted) {
      throw StateError('Le consentement vocal explicite est requis.');
    }
    _status = VoiceProfileStatus.processing;
    await Future<void>.delayed(latency);
    _status = VoiceProfileStatus.ready;
  }

  @override
  Future<VoiceProfileStatus> fetchStatus() async => _status;

  @override
  Future<DeletionReceipt> deleteProfile() async {
    _status = VoiceProfileStatus.none;
    return const DeletionReceipt(
      serverConfirmed: false,
      message: 'Mode démonstration : le profil vocal simulé a été retiré '
          'localement. Aucune suppression n\'a été demandée à un serveur.',
    );
  }

  @override
  void dispose() => _levels.dispose();
}
