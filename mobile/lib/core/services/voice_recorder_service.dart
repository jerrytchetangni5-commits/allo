import 'dart:async';
import 'dart:math' as math;

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/utils/elapsed_clock.dart';
import 'package:allo/shared/models/voice_note.dart';

/// Nombre de barres de la forme d'onde d'une note.
const int kWaveformPeakCount = 56;

/// Collecte les niveaux audio pendant l'enregistrement et en tire les pics
/// de la forme d'onde (maximum de chaque fenêtre).
class PeakCollector {
  final List<double> _levels = [];

  bool get isEmpty => _levels.isEmpty;

  void add(double level) => _levels.add(level.clamp(0.0, 1.0).toDouble());

  void clear() => _levels.clear();

  List<double> peaks([int count = kWaveformPeakCount]) {
    if (_levels.isEmpty) return List<double>.filled(count, 0);
    final step = _levels.length / count;
    final out = <double>[];
    for (var i = 0; i < count; i++) {
      final start = (i * step).floor();
      final end =
          math.min(math.max(start + 1, ((i + 1) * step).ceil()), _levels.length);
      var peak = 0.0;
      for (var j = math.min(start, _levels.length - 1); j < end; j++) {
        if (_levels[j] > peak) peak = _levels[j];
      }
      out.add(peak);
    }
    return out;
  }
}

/// Enregistrement d'une note vocale.
abstract class VoiceRecorderService {
  /// Vrai pour la démonstration : aucun micro n'est utilisé.
  bool get isSimulated;

  /// Niveaux du micro, pour l'onde affichée pendant l'enregistrement.
  AudioLevelSource get levels;

  /// Durée enregistrée depuis le démarrage.
  Duration get elapsed;

  /// Demande (si besoin) la permission du micro ; faux si elle est refusée.
  Future<bool> ensurePermission();

  /// Démarre l'enregistrement. Lève une [AppFailure] en cas d'erreur.
  Future<void> start();

  /// Termine l'enregistrement et renvoie la note (fichier temporaire compris).
  Future<RecordedVoiceNote> stop();

  /// Abandonne l'enregistrement et supprime le fichier temporaire.
  Future<void> cancel();

  void dispose();
}

/// SERVICE SIMULÉ : aucun micro, niveaux synthétiques, aucun fichier.
class SimulatedVoiceRecorderService implements VoiceRecorderService {
  SimulatedVoiceRecorderService({ElapsedClock? clock})
      : _clock = clock ?? StopwatchClock();

  final ElapsedClock _clock;
  final SimulatedLevelSource _levels = SimulatedLevelSource(seed: 21);
  final PeakCollector _collector = PeakCollector();
  StreamSubscription<double>? _subscription;

  @override
  bool get isSimulated => true;

  @override
  AudioLevelSource get levels => _levels;

  @override
  Duration get elapsed => _clock.elapsed;

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> start() async {
    _collector.clear();
    await _subscription?.cancel();
    _subscription = _levels.levels.listen(_collector.add);
    _clock
      ..reset()
      ..start();
    _levels.active = true;
  }

  Future<void> _halt() async {
    _clock.stop();
    _levels.active = false;
    await _subscription?.cancel();
    _subscription = null;
  }

  @override
  Future<RecordedVoiceNote> stop() async {
    final duration = _clock.elapsed;
    await _halt();
    return RecordedVoiceNote(
      duration: duration,
      peaks: _collector.peaks(),
      simulated: true,
    );
  }

  @override
  Future<void> cancel() async {
    await _halt();
    _collector.clear();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _levels.dispose();
  }
}

class _MicLevelSource implements AudioLevelSource {
  final StreamController<double> _controller =
      StreamController<double>.broadcast();

  void emit(double level) {
    if (!_controller.isClosed) _controller.add(level);
  }

  @override
  bool get isSimulated => false;

  @override
  Stream<double> get levels => _controller.stream;

  @override
  void dispose() => _controller.close();
}

/// Enregistrement réel avec le package `record`.
/// Non vérifié sur appareil dans ce dépôt (aucun SDK Flutter n'était disponible
/// à l'écriture) : à tester sur un téléphone Android.
class RecordVoiceRecorderService implements VoiceRecorderService {
  final AudioRecorder _recorder = AudioRecorder();
  final _MicLevelSource _levels = _MicLevelSource();
  final PeakCollector _collector = PeakCollector();
  final ElapsedClock _clock = StopwatchClock();
  StreamSubscription<Amplitude>? _amplitudeSub;
  String? _path;

  @override
  bool get isSimulated => false;

  @override
  AudioLevelSource get levels => _levels;

  @override
  Duration get elapsed => _clock.elapsed;

  @override
  Future<bool> ensurePermission() => _recorder.hasPermission();

  @override
  Future<void> start() async {
    try {
      final directory = await getTemporaryDirectory();
      final path =
          '${directory.path}/allo_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      _collector.clear();
      // AAC-LC mono 16 kHz : adapté à la parole. À aligner sur le format
      // accepté par le relais (voir VoiceRelayContract.audioMimeType).
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      _path = path;
      _clock
        ..reset()
        ..start();
      await _amplitudeSub?.cancel();
      _amplitudeSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 60))
          .listen((amplitude) {
        // Amplitude en dBFS (0 = maximum) : on projette −50…0 dB sur 0…1.
        final level = ((amplitude.current + 50) / 50).clamp(0.0, 1.0).toDouble();
        _collector.add(level);
        _levels.emit(level);
      });
    } catch (error) {
      throw const AppFailure(
        FailureKind.unknown,
        'L’enregistrement n’a pas pu démarrer. Vérifiez le micro et réessayez.',
      );
    }
  }

  Future<void> _halt() async {
    _clock.stop();
    await _amplitudeSub?.cancel();
    _amplitudeSub = null;
  }

  @override
  Future<RecordedVoiceNote> stop() async {
    final duration = _clock.elapsed;
    await _halt();
    final path = await _recorder.stop();
    if (path == null) {
      throw const AppFailure(
        FailureKind.unknown,
        'L’enregistrement est vide. Réessayez.',
      );
    }
    _path = null;
    return RecordedVoiceNote(
      duration: duration,
      peaks: _collector.peaks(),
      simulated: false,
      path: path,
    );
  }

  @override
  Future<void> cancel() async {
    await _halt();
    await _recorder.cancel();
    _path = null;
    _collector.clear();
  }

  @override
  void dispose() {
    _amplitudeSub?.cancel();
    _recorder.dispose();
    _levels.dispose();
  }
}
