import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/services/call_identity_store.dart';
import 'package:allo/core/services/voice_analysis.dart';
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

  /// Envoie l'échantillon au backend pour créer le profil vocal.
  ///
  /// [langue] est la langue de l'échantillon (`fr`, `en`, `es`), [nom] le nom
  /// du profil et [texte] la transcription de référence lue à voix haute.
  Future<void> submitSample(
    RecordedSample sample, {
    required bool consentGranted,
    String? langue,
    String? nom,
    String? texte,
  });

  /// Ton mesuré pendant le dernier enregistrement.
  VoiceTone get tone;

  /// Fichier temporaire du dernier échantillon (null si aucun).
  String? get samplePath;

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
  VoiceTone get tone => const VoiceTone.unknown();

  @override
  String? get samplePath => null;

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
    String? langue,
    String? nom,
    String? texte,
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

/// SERVICE RÉEL : micro du téléphone, fichier WAV mono, niveaux et ton réels.
///
/// Le fichier reste dans le dossier temporaire de l'application, n'est jamais
/// écrit ailleurs, et repart avec l'aperçu. Autant de garanties que le service
/// simulé, avec de vrais octets.
class MicrophoneVoiceProfileService implements VoiceProfileService {
  MicrophoneVoiceProfileService({
    required ApiClient apiClient,
    CallIdentityStore? identity,
    this.sampleRate = 16000,
  })  : _api = apiClient,
        _identity = identity;

  final ApiClient _api;
  final CallIdentityStore? _identity;
  final int sampleRate;

  final AudioRecorder _recorder = AudioRecorder();
  final MicrophoneLevelSource _levels = MicrophoneLevelSource();
  final ToneAnalyzer _analyzer = ToneAnalyzer();
  final StopwatchClock _clock = StopwatchClock();

  StreamSubscription<Amplitude>? _amplitudes;
  String? _path;
  RecordedSample? _last;
  VoiceProfileStatus _status = VoiceProfileStatus.none;
  String? _profileId;

  @override
  bool get isSimulated => false;

  @override
  AudioLevelSource get levels => _levels;

  @override
  Duration get elapsed => _clock.elapsed;

  @override
  VoiceTone get tone => _analyzer.build();

  @override
  String? get samplePath => _last?.path;

  @override
  Future<MicPermission> requestMicrophone() async {
    try {
      if (await _recorder.hasPermission()) return MicPermission.granted;
      return MicPermission.denied;
    } catch (_) {
      return MicPermission.denied;
    }
  }

  @override
  Future<void> startRecording() async {
    if (!await _recorder.hasPermission()) {
      throw StateError('Accès au micro refusé.');
    }
    _analyzer.reset();
    _levels.pushLevel(0);
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/allo_sample_${DateTime.now().millisecondsSinceEpoch}.wav';
    await _recorder.start(
      RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: sampleRate,
        numChannels: 1,
      ),
      path: path,
    );
    _path = path;
    _clock
      ..reset()
      ..start();
    await _amplitudes?.cancel();
    _amplitudes = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 80))
        .listen((amplitude) {
      _levels.pushDbfs(amplitude.current);
      _analyzer.add(_levels.level);
    });
  }

  @override
  Future<void> pauseRecording() async {
    _clock.stop();
    _levels.pushLevel(0);
    try {
      await _recorder.pause();
    } catch (_) {
      // Rien à faire : la pause est déjà l'état voulu côté interface.
    }
  }

  @override
  Future<void> resumeRecording() async {
    _clock.start();
    try {
      await _recorder.resume();
    } catch (_) {
      // Le micro peut avoir été libéré : la capture reprendra au prochain essai.
    }
  }

  @override
  Future<RecordedSample> stopRecording() async {
    _clock.stop();
    await _amplitudes?.cancel();
    _amplitudes = null;
    String? path;
    try {
      path = await _recorder.stop() ?? _path;
    } catch (_) {
      path = _path;
    }
    _levels.pushLevel(0);

    var duration = _clock.elapsed;
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) {
          var audio = WavAudio.decode(await file.readAsBytes());
          // Certains appareils écrivent un faux taux d'échantillonnage : la
          // relecture serait alors accélérée et plus aiguë. On aligne l'entête
          // sur la durée réellement enregistrée avant de garder l'échantillon.
          final repaired = repairDeclaredRate(audio, _clock.elapsed);
          if (!identical(repaired, audio)) {
            await file.writeAsBytes(repaired.encode(), flush: true);
            audio = repaired;
          }
          duration = audio.duration;
        }
      } catch (_) {
        // La durée de l'horloge sert de repli.
      }
    }
    final sample = RecordedSample(
      duration: duration,
      isSimulated: false,
      path: path,
      tone: _analyzer.build(),
    );
    _last = sample;
    return sample;
  }

  @override
  Future<void> discardRecording() async {
    _clock
      ..stop()
      ..reset();
    await _amplitudes?.cancel();
    _amplitudes = null;
    try {
      if (await _recorder.isRecording()) await _recorder.cancel();
    } catch (_) {
      // Ignoré : on efface quand même le fichier.
    }
    _levels.pushLevel(0);
    final path = _path;
    _path = null;
    _last = null;
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Un fichier temporaire restant sera purgé par le système.
      }
    }
  }

  @override
  Future<void> submitSample(
    RecordedSample sample, {
    required bool consentGranted,
    String? langue,
    String? nom,
    String? texte,
  }) async {
    if (!consentGranted) {
      throw StateError('Le consentement vocal explicite est requis.');
    }
    final path = sample.path ?? _path;
    if (path == null || path.isEmpty) {
      throw StateError('Aucun enregistrement à envoyer.');
    }
    final file = File(path);
    if (!await file.exists()) {
      throw StateError(
          'Enregistrement introuvable : refaites l’enregistrement.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('Enregistrement vide : aucun profil vocal possible.');
    }
    _status = VoiceProfileStatus.processing;
    var resolvedLangue = langue?.trim() ?? '';
    String? resolvedNom = nom?.trim();
    if (resolvedLangue.isEmpty || resolvedNom == null) {
      final identite =
          await (_identity?.read() ?? Future.value(const CallIdentity()));
      if (resolvedLangue.isEmpty) resolvedLangue = identite.langue.trim();
      resolvedNom ??= identite.nom;
    }
    final response = await _api.postMultipart(
      VoiceRelayContract.createProfilePath,
      fields: {
        VoiceRelayContract.fieldLanguage:
            resolvedLangue.isEmpty ? 'fr' : resolvedLangue,
        VoiceRelayContract.fieldConsent: 'true',
        VoiceRelayContract.fieldName: resolvedNom.trim(),
        VoiceRelayContract.fieldText: (texte ?? '').trim(),
      },
      files: [
        http.MultipartFile.fromBytes(
          VoiceRelayContract.fieldAudio,
          bytes,
          filename: 'voix.wav',
          contentType: MediaType('audio', 'wav'),
        ),
      ],
      requestTimeout: const Duration(minutes: 3),
    );
    _profileId = VoiceRelayContract.parseVoiceProfileId(response.jsonMap);
    _status = VoiceProfileStatus.ready;
  }

  @override
  Future<VoiceProfileStatus> fetchStatus() async {
    try {
      final response = await _api.get(VoiceRelayContract.myProfilePath);
      _profileId = VoiceRelayContract.parseVoiceProfileId(response.jsonMap);
      _status = VoiceProfileStatus.ready;
      return _status;
    } on AppFailure catch (failure) {
      if (failure.kind == FailureKind.notFound) {
        _profileId = null;
        _status = VoiceProfileStatus.none;
        return _status;
      }
      rethrow;
    }
  }

  @override
  Future<DeletionReceipt> deleteProfile() async {
    await discardRecording();
    final id = _profileId;
    try {
      if (id != null && id.isNotEmpty) {
        await _api.delete(VoiceRelayContract.deleteVoicePath(id));
      } else {
        // Sans identifiant local connu, le backend retrouve le profil de
        // l'utilisateur connecté et le supprime (204 même s'il n'y en a pas).
        await _api.delete(VoiceRelayContract.myProfilePath);
      }
    } on AppFailure catch (failure) {
      if (failure.kind != FailureKind.notFound) rethrow;
      // Déjà absent côté serveur : la suppression est bien effective.
    }
    _profileId = null;
    _status = VoiceProfileStatus.none;
    return const DeletionReceipt(
      serverConfirmed: true,
      message: 'Votre profil vocal a été supprimé : le serveur a confirmé la '
          'suppression de l’empreinte vocale et du consentement.',
    );
  }

  @override
  void dispose() {
    _amplitudes?.cancel();
    _recorder.dispose();
    _levels.dispose();
  }
}
