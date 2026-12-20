import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:allo/core/services/audio_service.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

/// État d'un flux vocal : silence, parole captée, traitement, diffusion.
enum VoiceStreamMode { silent, speaking, processing, playing }

const double _dimmedOpacity = 0.35;

/// Faisceau de traits fins dont l'amplitude suit le niveau d'une
/// [AudioLevelSource]. Widget isolé et réutilisable : il ne connaît ni
/// l'appel ni l'enregistrement, seulement une source de niveaux et un mode.
///
/// Réduction des animations : plus de ticker ; le faisceau est dessiné avec
/// une phase fixe et son amplitude est rafraîchie quatre fois par seconde.
class VoiceBundle extends StatefulWidget {
  const VoiceBundle({
    super.key,
    required this.source,
    required this.mode,
    this.color = AlloColors.bone,
    this.dimmed = false,
    this.lines = 9,
  });

  final AudioLevelSource source;
  final VoiceStreamMode mode;
  final Color color;
  final bool dimmed;
  final int lines;

  @override
  State<VoiceBundle> createState() => _VoiceBundleState();
}

class _VoiceBundleState extends State<VoiceBundle>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _VoiceFrame _frame = _VoiceFrame();
  final _FrameClock _clock = _FrameClock();
  StreamSubscription<double>? _subscription;

  double _raw = 0;
  double _level = 0;
  double _visible = 1;
  double _phase = 0;
  Duration _last = Duration.zero;
  bool _reduced = false;
  DateTime _lastStaticPush = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _visible = widget.dimmed ? _dimmedOpacity : 1;
    _subscribe();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = context.reduceMotion;
    if (_reduced) {
      if (_ticker.isActive) _ticker.stop();
      _pushStatic();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(VoiceBundle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _subscription?.cancel();
      _subscribe();
    }
    if (_reduced) _pushStatic();
  }

  void _subscribe() {
    _subscription = widget.source.levels.listen((value) {
      _raw = value.clamp(0.0, 1.0).toDouble();
      if (_reduced) {
        final now = DateTime.now();
        if (now.difference(_lastStaticPush) >
            const Duration(milliseconds: 250)) {
          _lastStaticPush = now;
          _pushStatic();
        }
      }
    });
  }

  double _targetLevel() {
    switch (widget.mode) {
      case VoiceStreamMode.silent:
        return 0;
      case VoiceStreamMode.speaking:
      case VoiceStreamMode.playing:
        return _raw;
      case VoiceStreamMode.processing:
        return _reduced ? 0.14 : 0.16 + 0.06 * math.sin(_phase * 3);
    }
  }

  void _pushStatic() {
    _level = _targetLevel();
    _visible = widget.dimmed ? _dimmedOpacity : 1;
    _publish();
  }

  void _onTick(Duration elapsed) {
    final now = elapsed.inMicroseconds / 1e6;
    final dt = (now - _last.inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
    _last = elapsed;

    final target = _targetLevel();
    final rate = target > _level ? 18.0 : 6.0;
    _level += (target - _level) * (1 - math.exp(-dt * rate));
    final visibleTarget = widget.dimmed ? _dimmedOpacity : 1.0;
    _visible += (visibleTarget - _visible) * (1 - math.exp(-dt * 8));
    _phase += dt * (0.9 + _level * 2.4);
    _publish();
  }

  void _publish() {
    _frame
      ..level = _level
      ..phase = _reduced ? 0 : _phase
      ..visible = _visible
      ..processing = widget.mode == VoiceStreamMode.processing;
    _clock.notify();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BundlePainter(
            frame: _frame,
            color: widget.color,
            lines: widget.lines,
            repaint: _clock,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _VoiceFrame {
  double level = 0;
  double phase = 0;
  double visible = 1;
  bool processing = false;
}

class _FrameClock extends ChangeNotifier {
  void notify() => notifyListeners();
}

class _BundlePainter extends CustomPainter {
  _BundlePainter({
    required this.frame,
    required this.color,
    required this.lines,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final _VoiceFrame frame;
  final Color color;
  final int lines;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0 || lines < 3) return;

    final centerY = h / 2;
    final idle = 1.0 + 0.6 * math.sin(frame.phase * 0.8);
    final amplitude = math.max(idle, frame.level * h * 0.46);
    final spread = 2.2 + frame.level * 3.0;
    const step = 6.0;
    final half = (lines - 1) / 2;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..isAntiAlias = true;

    for (var i = 0; i < lines; i++) {
      final centered = i - half;
      final depth = 1 - centered.abs() / half;
      final alpha =
          (0.18 + 0.82 * math.pow(depth, 1.3).toDouble()) * frame.visible;
      paint.color = color.fade(alpha);

      final path = Path();
      for (double x = 0; x <= w + 0.1; x += step) {
        final u = x / w;
        final envelope = math.pow(math.sin(math.pi * u), 1.5).toDouble();
        final a = math.sin(u * 2 * math.pi * 1.6 + frame.phase * 2.1 + i * 0.42);
        final b = math.sin(u * 2 * math.pi * 3.1 - frame.phase * 1.3 + i * 0.9);
        final wave = a * 0.62 + b * 0.38;
        final y = centerY +
            centered * spread +
            wave * amplitude * envelope * (0.45 + 0.55 * depth);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }

    if (frame.processing) {
      final t = (frame.phase * 0.35) % 1.0;
      final cx = t * w;
      final reach = w * 0.18;
      final shimmer = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = ui.Gradient.linear(
          Offset(cx - reach, centerY),
          Offset(cx + reach, centerY),
          [
            color.fade(0),
            color.fade(0.9 * frame.visible),
            color.fade(0),
          ],
          const [0, 0.5, 1],
        );
      canvas.drawLine(
        Offset(cx - reach, centerY),
        Offset(cx + reach, centerY),
        shimmer,
      );
    }
  }

  @override
  bool shouldRepaint(_BundlePainter old) =>
      old.color != color || old.lines != lines || old.frame != frame;
}

/// Visualiseur double flux : voix originale au-dessus, voix traduite en
/// dessous, séparées par le fil. Pendant le traitement ([crossing]), un
/// segment lumineux traverse le fil. Les deux flux sont indépendants.
class DualVoiceThread extends StatelessWidget {
  const DualVoiceThread({
    super.key,
    required this.original,
    required this.translated,
    required this.originalMode,
    required this.translatedMode,
    required this.crossing,
    required this.translatedLabel,
    this.originalLabel = 'Voix originale',
    this.dimmed = false,
    this.simulationNote,
  });

  final AudioLevelSource original;
  final AudioLevelSource translated;
  final VoiceStreamMode originalMode;
  final VoiceStreamMode translatedMode;
  final bool crossing;
  final bool dimmed;
  final String originalLabel;
  final String translatedLabel;

  /// Mention affichée quand les niveaux sont simulés (jamais masquée).
  final String? simulationNote;

  @override
  Widget build(BuildContext context) {
    final captionStyle = AlloText.caption.copyWith(color: AlloColors.mist);
    return Column(
      children: [
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Stack(
              children: [
                Positioned.fill(
                  child: VoiceBundle(
                    source: original,
                    mode: originalMode,
                    color: AlloColors.bone,
                    dimmed: dimmed,
                  ),
                ),
                Align(
                  alignment: Alignment.topLeft,
                  child: Text(originalLabel, style: captionStyle),
                ),
                if (simulationNote != null)
                  Align(
                    alignment: Alignment.topRight,
                    child: Text(simulationNote!, style: captionStyle),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AlloSpace.sm),
        ThreadProgress(
          value: crossing ? null : 0,
          trackColor: AlloColors.lineStrong,
          height: 2,
        ),
        const SizedBox(height: AlloSpace.sm),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Stack(
              children: [
                Positioned.fill(
                  child: VoiceBundle(
                    source: translated,
                    mode: translatedMode,
                    color: AlloColors.amber,
                    dimmed: dimmed || translatedMode == VoiceStreamMode.silent,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(translatedLabel, style: captionStyle),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
