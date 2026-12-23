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

/// Niveaux réels du micro, convertis en « présence de voix » 0–1.
///
/// Le seuil de voix n'est pas une constante : il suit le pic récent de la voix
/// et reste borné entre deux planchers, sinon deux défauts apparaissent :
///  * le souffle d'une pièce calme (≈ -60 dBFS) passe pour de la parole et le
///    texte défile alors que personne ne lit ;
///  * une voix douce ou un micro peu sensible ne franchit jamais un seuil fixe.
///
/// Le niveau émis vaut donc 0 tant qu'aucune voix n'est détectée, puis suit la
/// dynamique de la voix au-dessus du seuil. C'est ce niveau qui anime le
/// faisceau audio et fait avancer le texte à lire.
class MicrophoneLevelSource implements AudioLevelSource {
  MicrophoneLevelSource({
    this.relativeDbfs = 20,
    this.lowestThresholdDbfs = -52,
    this.highestThresholdDbfs = -36,
    this.ambientMarginDbfs = 8,
    this.releaseDbfs = 6,
    this.peakFallPerFrameDbfs = 0.25,
    this.spanDbfs = 24,
  });

  /// Écart exigé entre le pic récent de la voix et le seuil de détection.
  final double relativeDbfs;

  /// Seuil mini (pièce silencieuse, voix lointaine : on reste sensible).
  final double lowestThresholdDbfs;

  /// Seuil maxi (pièce bruyante : on ne descend pas plus bas).
  final double highestThresholdDbfs;

  /// Écart mini entre le bruit ambiant estimé et le seuil de détection.
  final double ambientMarginDbfs;

  /// Marge d'hystérésis : une fois la voix détectée, il faut descendre de
  /// [releaseDbfs] sous le seuil pour la considérer finie.
  final double releaseDbfs;

  /// Vitesse de retombée du pic de voix, par trame (≈ 80 ms) : le seuil
  /// redescend donc doucement quand on se tait, jamais pendant qu'on parle.
  final double peakFallPerFrameDbfs;

  /// Étendue en dB au-dessus du seuil qui mène au niveau 1.
  final double spanDbfs;

  final StreamController<double> _controller =
      StreamController<double>.broadcast();
  double _level = 0;
  double _peak = -90;
  double? _ambient;
  bool _speaking = false;

  /// Dernier niveau connu (pour un affichage immédiat).
  double get level => _level;

  /// Vrai si la dernière mesure ressemble à de la voix.
  bool get speaking => _speaking;

  /// Bruit ambiant estimé, en dBFS (diagnostic).
  double get ambientDbfs => _ambient ?? _peak;

  /// Seuil courant de détection, en dBFS (utile pour diagnostiquer).
  double get thresholdDbfs {
    final relative = _peak - relativeDbfs;
    final ambient = ambientDbfs + ambientMarginDbfs;
    return math.max(
      lowestThresholdDbfs,
      math.min(highestThresholdDbfs, math.max(relative, ambient)),
    );
  }

  @override
  bool get isSimulated => false;

  @override
  Stream<double> get levels => _controller.stream;

  /// Pousse une mesure du micro en décibels (typiquement -60 à 0 dBFS).
  void pushDbfs(double dbfs) {
    if (!dbfs.isFinite) return;
    final value = dbfs.clamp(-90.0, 0.0).toDouble();

    // Le pic monte instantanément avec la voix et redescend lentement quand
    // on se tait : le seuil suit ainsi le niveau réel de celui qui parle.
    if (value > _peak) {
      _peak = value;
    } else {
      _peak = math.max(lowestThresholdDbfs, _peak - peakFallPerFrameDbfs);
    }

    final threshold = thresholdDbfs;
    if (value >= threshold) {
      _speaking = true;
    } else if (value < threshold - releaseDbfs) {
      _speaking = false;
    }

    // Le bruit ambiant s'estime hors parole : sinon la voix elle-même
    // relèverait le plancher et finirait par passer pour du silence.
    if (!_speaking) {
      final ambient = _ambient;
      final alpha = ambient == null || value < ambient ? 0.08 : 0.05;
      _ambient = ambient == null ? value : ambient + (value - ambient) * alpha;
      _peak = math.max(value, _peak - peakFallPerFrameDbfs);
      // Silence, souffle, bruit de fond : rien ne fait avancer le texte.
      pushLevel(0);
      return;
    }

    final normalized = ((value - threshold) / spanDbfs).clamp(0.0, 1.0);
    final level = math.pow(normalized, 0.7).toDouble();
    // Pendant la voix, on garde un minimum non nul : c'est lui qui alimente la
    // mémoire de fin de phrase du suivi de texte.
    pushLevel(math.max(level, 0.12));
  }

  void pushLevel(double level) {
    final value = level.clamp(0.0, 1.0).toDouble();
    _level = value;
    if (!_controller.isClosed) _controller.add(value);
  }

  @override
  void dispose() => _controller.close();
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
