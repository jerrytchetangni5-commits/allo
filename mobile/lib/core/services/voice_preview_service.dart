import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';

/// Aperçu de la voix synthétisée, indépendant de l'enregistrement pour
/// pouvoir brancher le vrai moteur de synthèse sans toucher à l'interface.
abstract class VoicePreviewService {
  bool get isSimulated;

  /// Prépare (ou récupère) l'aperçu dans la langue demandée.
  ///
  /// [duration] et [audioPath] viennent de l'enregistrement réel : quand ils sont
  /// fournis, la durée annoncée est celle de l'audio et la lecture produit du son.
  Future<PreviewClip> prepare(
    Language language, {
    Duration? duration,
    String? audioPath,
  });

  /// Lance la lecture ; le flux émet la position et se ferme à la fin.
  /// Annuler l'abonnement met la lecture en pause.
  Stream<Duration> play(PreviewClip clip, {Duration from = Duration.zero});

  Future<void> pause();

  void dispose();
}

const Map<Language, String> _sampleTexts = {
  Language.fr: 'Bonjour, ravi de vous parler. Voici ce que vous entendrez '
      'lorsque je parlerai français.',
  Language.en: 'Hello, so glad to talk to you. This is what you will hear '
      'when I speak English.',
  Language.es: 'Hola, encantado de hablar contigo. Esto es lo que oirás '
      'cuando hable en español.',
};

/// SERVICE SIMULÉ : aucun son n'est produit, seule la progression est simulée.
///
/// `clipDuration` n'est qu'une valeur de repli : dès qu'une durée réelle est
/// fournie par l'enregistrement, c'est elle qui est utilisée. Auparavant la durée
/// était figée à 8 s, d'où un aperçu plus court que l'enregistrement.
class MockVoicePreviewService implements VoicePreviewService {
  MockVoicePreviewService({
    this.latency = const Duration(milliseconds: 700),
    this.clipDuration = const Duration(seconds: 8),
  });

  final Duration latency;
  final Duration clipDuration;
  Timer? _timer;
  StreamController<Duration>? _controller;

  @override
  bool get isSimulated => true;

  @override
  Future<PreviewClip> prepare(
    Language language, {
    Duration? duration,
    String? audioPath,
  }) async {
    await Future<void>.delayed(latency);
    return PreviewClip(
      language: language,
      sampleText: _sampleTexts[language] ?? '',
      duration: duration ?? clipDuration,
      isSimulated: true,
      audioPath: audioPath,
    );
  }

  @override
  Stream<Duration> play(PreviewClip clip, {Duration from = Duration.zero}) {
    _stop();
    const step = Duration(milliseconds: 100);
    var position = from;
    final controller = StreamController<Duration>(onCancel: _stopTimer);
    _controller = controller;
    _timer = Timer.periodic(step, (timer) {
      position += step;
      if (position >= clip.duration) {
        controller.add(clip.duration);
        timer.cancel();
        controller.close();
        return;
      }
      controller.add(position);
    });
    return controller.stream;
  }

  @override
  Future<void> pause() async => _stop();

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _stop() {
    _stopTimer();
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) controller.close();
  }

  @override
  void dispose() => _stop();
}

/// SERVICE RÉEL : joue le fichier audio enregistré.
///
/// C'est le correctif du « son absent » : auparavant l'aperçu avançait une barre
/// de progression sans jamais lire quoi que ce soit. Si l'aperçu n'a pas de fichier
/// (mode démonstration sans micro), on retombe sur une progression silencieuse mais
/// **de la bonne durée**, pour ne pas mentir à l'utilisateur.
class DeviceVoicePreviewService implements VoicePreviewService {
  DeviceVoicePreviewService({
    this.latency = const Duration(milliseconds: 300),
  });

  final Duration latency;
  final AudioPlayer _player = AudioPlayer();
  StreamController<Duration>? _controller;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<void>? _completeSubscription;

  @override
  bool get isSimulated => false;

  @override
  Future<PreviewClip> prepare(
    Language language, {
    Duration? duration,
    String? audioPath,
  }) async {
    var effective = duration;
    if (audioPath != null) {
      await _player.setSource(DeviceFileSource(audioPath));
      effective ??= await _player.getDuration();
    }
    return PreviewClip(
      language: language,
      sampleText: _sampleTexts[language] ?? '',
      duration: effective ?? const Duration(seconds: 8),
      isSimulated: audioPath == null,
      audioPath: audioPath,
    );
  }

  @override
  Stream<Duration> play(PreviewClip clip, {Duration from = Duration.zero}) {
    _stop();
    final controller = StreamController<Duration>(
      onCancel: () {
        unawaited(pause());
      },
    );
    _controller = controller;

    if (clip.audioPath == null) {
      return _playSilently(clip, from);
    }

    _positionSubscription = _player.onPositionChanged.listen(controller.add);
    _completeSubscription = _player.onPlayerComplete.listen((_) {
      controller.add(clip.duration);
      if (!controller.isClosed) controller.close();
    });

    unawaited(_start(clip, from));
    return controller.stream;
  }

  Future<void> _start(PreviewClip clip, Duration from) async {
    try {
      await _player.setSource(DeviceFileSource(clip.audioPath!));
      if (from > Duration.zero) await _player.seek(from);
      await _player.resume();
    } catch (_) {
      // Fichier illisible : on ne bloque pas l'écran, la barre reste utilisable.
      final controller = _controller;
      if (controller != null && !controller.isClosed) controller.close();
    }
  }

  /// Progression sans son, à la bonne durée (mode démonstration).
  Stream<Duration> _playSilently(PreviewClip clip, Duration from) {
    const step = Duration(milliseconds: 100);
    var position = from;
    final controller = _controller!;
    Timer.periodic(step, (timer) {
      if (controller.isClosed) {
        timer.cancel();
        return;
      }
      position += step;
      if (position >= clip.duration) {
        controller.add(clip.duration);
        timer.cancel();
        controller.close();
        return;
      }
      controller.add(position);
    });
    return controller.stream;
  }

  @override
  Future<void> pause() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    await _completeSubscription?.cancel();
    _completeSubscription = null;
    try {
      await _player.pause();
    } catch (_) {
      // Un lecteur déjà libéré ne doit pas faire échouer la navigation.
    }
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) controller.close();
  }

  void _stop() {
    final controller = _controller;
    _controller = null;
    if (controller != null && !controller.isClosed) controller.close();
  }

  @override
  void dispose() {
    _stop();
    unawaited(_positionSubscription?.cancel());
    unawaited(_completeSubscription?.cancel());
    unawaited(_player.dispose());
  }
}
