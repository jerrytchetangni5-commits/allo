import 'dart:async';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';

/// Aperçu de la voix synthétisée, indépendant de l'enregistrement pour
/// pouvoir brancher le vrai moteur de synthèse sans toucher à l'interface.
abstract class VoicePreviewService {
  bool get isSimulated;

  /// Prépare (ou récupère) l'aperçu dans la langue demandée.
  Future<PreviewClip> prepare(Language language);

  /// Lance la lecture ; le flux émet la position et se ferme à la fin.
  /// Annuler l'abonnement met la lecture en pause.
  Stream<Duration> play(PreviewClip clip, {Duration from = Duration.zero});

  Future<void> pause();

  void dispose();
}

/// SERVICE SIMULÉ : aucun son n'est produit, seule la progression est simulée.
class MockVoicePreviewService implements VoicePreviewService {
  MockVoicePreviewService({
    this.latency = const Duration(milliseconds: 700),
    this.clipDuration = const Duration(seconds: 8),
  });

  final Duration latency;
  final Duration clipDuration;
  Timer? _timer;
  StreamController<Duration>? _controller;

  static const Map<Language, String> _texts = {
    Language.fr: 'Bonjour, ravi de vous parler. Voici ce que vous entendrez '
        'lorsque je parlerai français.',
    Language.en: 'Hello, so glad to talk to you. This is what you will hear '
        'when I speak English.',
    Language.es: 'Hola, encantado de hablar contigo. Esto es lo que oirás '
        'cuando hable en español.',
  };

  @override
  bool get isSimulated => true;

  @override
  Future<PreviewClip> prepare(Language language) async {
    await Future<void>.delayed(latency);
    return PreviewClip(
      language: language,
      sampleText: _texts[language] ?? '',
      duration: clipDuration,
      isSimulated: true,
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
