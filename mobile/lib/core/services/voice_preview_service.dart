import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/voice_analysis.dart';

/// Aperçu de la voix synthétisée, indépendant de l'enregistrement pour
/// pouvoir brancher le vrai moteur de synthèse sans toucher à l'interface.
abstract class VoicePreviewService {
  bool get isSimulated;

  /// Prépare (ou récupère) l'aperçu dans la langue demandée.
  ///
  /// [sample] est l'enregistrement à faire écouter : sans lui, l'aperçu reste
  /// muet (aucun moteur de synthèse branché).
  Future<PreviewClip> prepare(Language language, {RecordedSample? sample});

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
  Future<PreviewClip> prepare(Language language, {RecordedSample? sample}) async {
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

/// SERVICE RÉEL : l'aperçu joue votre véritable enregistrement, **tel quel**.
///
/// Aucun effet n'est appliqué : la voix entendue est exactement celle qui vient
/// d'être captée, à sa vitesse et à sa hauteur d'origine. Un effet de type
/// flanger avait été essayé ici ; il rendait la voix méconnaissable et donnait
/// l'impression d'une lecture accélérée, d'où son retrait.
///
/// Aucun moteur de synthèse multilingue n'est encore branché : la langue
/// choisie ne change donc pas la voix, et l'interface le dit.
class JustAudioVoicePreviewService implements VoicePreviewService {
  JustAudioVoicePreviewService();

  final AudioPlayer _player = AudioPlayer();
  String? _lastPreparedLanguage;

  static const Map<Language, String> _texts = {
    Language.fr: 'Votre propre voix, telle que vous venez de l’enregistrer.',
    Language.en: 'Votre enregistrement, avec l’effet vocal qui suit votre ton.',
    Language.es: 'Su grabación, con el efecto vocal que sigue su tono.',
  };

  @override
  bool get isSimulated => false;

  @override
  Future<PreviewClip> prepare(
    Language language, {
    RecordedSample? sample,
  }) async {
    final fallbackText = _texts[language] ?? '';
    final path = sample?.path;
    if (sample == null || path == null) {
      return PreviewClip(
        language: language,
        sampleText: fallbackText,
        duration: const Duration(seconds: 8),
        isSimulated: true,
      );
    }

    final file = File(path);
    if (!await file.exists()) {
      return PreviewClip(
        language: language,
        sampleText: fallbackText,
        duration: sample.duration,
        isSimulated: true,
      );
    }

    // Durée réelle du fichier : c'est elle qui pilote la barre de progression.
    // Le son, lui, est joué tel qu'il a été enregistré (voir [play]).
    var duration = sample.duration;
    try {
      final audio = WavAudio.decode(await file.readAsBytes());
      duration = audio.duration;
    } catch (_) {
      // Fichier jouable mais non décodable ici : on garde la durée mesurée.
    }

    _lastPreparedLanguage = language.code;
    return PreviewClip(
      language: language,
      sampleText: fallbackText,
      duration: duration,
      isSimulated: false,
      audioPath: path,
      effectIntensity: 0,
      toneExpressivity: sample.tone.expressivity,
      toneLabel: sample.tone.label,
    );
  }

  @override
  Stream<Duration> play(PreviewClip clip, {Duration from = Duration.zero}) async* {
    final path = clip.audioPath;
    if (path == null) {
      yield from;
      return;
    }
    await _player.setFilePath(path);
    // Vitesse et hauteur d'origine, explicitement : l'aperçu ne doit jamais
    // être accéléré ni transposé, même si un réglage a traîné.
    await _player.setSpeed(1);
    try {
      await _player.setPitch(1);
    } catch (_) {
      // setPitch n'existe pas sur toutes les plateformes : sans effet ici.
    }
    await _player.seek(from);
    unawaited(_player.play());
    yield from;
    final total = _player.duration ?? clip.duration;
    await for (final position in _player.positionStream) {
      if (_player.processingState == ProcessingState.completed) {
        yield total;
        return;
      }
      yield position > total ? total : position;
    }
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (_) {
      // Le lecteur peut ne rien avoir chargé : rien à mettre en pause.
    }
  }

  /// Langue du dernier aperçu préparé (diagnostic).
  String? get preparedLanguage => _lastPreparedLanguage;

  @override
  void dispose() {
    _player.dispose();
  }
}
