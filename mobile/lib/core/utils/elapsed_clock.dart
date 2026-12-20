/// Horloge de durée injectable. La version réelle repose sur [Stopwatch],
/// les tests utilisent [ManualClock] pour avancer le temps à la main.
abstract class ElapsedClock {
  void start();
  void stop();
  void reset();
  Duration get elapsed;
  bool get isRunning;
}

class StopwatchClock implements ElapsedClock {
  final Stopwatch _watch = Stopwatch();

  @override
  void start() => _watch.start();

  @override
  void stop() => _watch.stop();

  @override
  void reset() => _watch.reset();

  @override
  Duration get elapsed => _watch.elapsed;

  @override
  bool get isRunning => _watch.isRunning;
}

/// Horloge pilotée par le test : le temps ne passe que lorsqu'on l'avance.
class ManualClock implements ElapsedClock {
  Duration _elapsed = Duration.zero;
  bool _running = false;

  void advance(Duration d) {
    if (_running) _elapsed += d;
  }

  @override
  void start() => _running = true;

  @override
  void stop() => _running = false;

  @override
  void reset() => _elapsed = Duration.zero;

  @override
  Duration get elapsed => _elapsed;

  @override
  bool get isRunning => _running;
}
