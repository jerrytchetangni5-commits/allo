import 'dart:async';
import 'dart:math' as math;

/// Source de niveaux audio normalisés entre 0 et 1, émis plusieurs dizaines
/// de fois par seconde. Le visualiseur ne connaît que cette abstraction.
///
/// Implémentation réelle (voir README) : un `MicrophoneLevelSource` qui
/// convertit les amplitudes du micro (dBFS) en valeur 0–1.
abstract class AudioLevelSource {
  Stream<double> get levels;

  /// Vrai si les niveaux sont synthétiques : l'interface doit alors le dire.
  bool get isSimulated;

  void dispose();
}

/// Niveaux synthétiques d'allure « parole » : rythme syllabique, phrases,
/// pauses, attaque rapide et relâchement lent. N'émet que lorsqu'un écouteur
/// est abonné ; le minuteur s'arrête quand le signal est retombé à zéro.
class SimulatedLevelSource implements AudioLevelSource {
  SimulatedLevelSource({
    int seed = 7,
    this.tick = const Duration(milliseconds: 33),
  }) : _random = math.Random(seed) {
    _controller = StreamController<double>.broadcast(
      onListen: _ensureTimer,
      onCancel: _stopIfUnused,
    );
  }

  final Duration tick;
  final math.Random _random;
  late final StreamController<double> _controller;
  Timer? _timer;
  bool _active = false;
  double _level = 0;
  double _time = 0;
  double _syllable = 0;

  @override
  bool get isSimulated => true;

  @override
  Stream<double> get levels => _controller.stream;

  bool get active => _active;

  /// « Quelqu'un parle » : le signal monte ; sinon il retombe doucement.
  set active(bool value) {
    _active = value;
    _ensureTimer();
  }

  void _ensureTimer() {
    if (_timer != null || !_controller.hasListener) return;
    _timer = Timer.periodic(tick, (_) => _step());
  }

  void _stopIfUnused() {
    if (_controller.hasListener) return;
    _timer?.cancel();
    _timer = null;
  }

  void _step() {
    final dt = tick.inMilliseconds / 1000.0;
    _time += dt;
    var target = 0.0;
    if (_active) {
      _syllable += dt * (4.2 + 1.2 * math.sin(_time * 0.7));
      final syllable = math.sin(_syllable * 2 * math.pi) * 0.5 + 0.5;
      final phrase = 0.55 + 0.45 * math.sin(_time * 0.9 + 1.3);
      final pause = math.sin(_time * 0.37) > 0.82 ? 0.15 : 1.0;
      final jitter = 0.85 + _random.nextDouble() * 0.3;
      target = (0.12 + 0.88 * math.pow(syllable, 1.4).toDouble()) *
          phrase *
          pause *
          jitter;
    }
    final smoothing = target > _level ? 0.45 : 0.16;
    _level += (target - _level) * smoothing;
    _level = _level.clamp(0.0, 1.0).toDouble();

    if (!_active && _level < 0.004) {
      _level = 0;
      if (!_controller.isClosed) _controller.add(0);
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (!_controller.isClosed) _controller.add(_level);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _controller.close();
  }
}

/// Source pilotée à la main (tests, démonstrations ciblées).
class ManualLevelSource implements AudioLevelSource {
  ManualLevelSource({this.simulated = true});

  final bool simulated;
  final StreamController<double> _controller =
      StreamController<double>.broadcast();

  void emit(double level) {
    if (!_controller.isClosed) {
      _controller.add(level.clamp(0.0, 1.0).toDouble());
    }
  }

  @override
  bool get isSimulated => simulated;

  @override
  Stream<double> get levels => _controller.stream;

  @override
  void dispose() => _controller.close();
}
