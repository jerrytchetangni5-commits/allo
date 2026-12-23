import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';

/// Forme d'onde d'une note vocale : barres fines arrondies. La partie
/// écoutée est pleine, la partie restante est estompée, les silences sont
/// de simples points, un trait marque la position. Toucher ou glisser déplace
/// la lecture ; un lecteur d'écran dispose d'un curseur ±10 %.
///
/// Sans pics (`peaks` vide), un tracé neutre est dessiné : aucune forme
/// d'onde n'est inventée quand le backend n'en a pas fourni.
class WaveformView extends StatelessWidget {
  const WaveformView({
    super.key,
    required this.peaks,
    required this.progress,
    required this.playedColor,
    required this.remainingColor,
    this.height = AlloSize.waveformHeight,
    this.onSeek,
  });

  final List<double> peaks;

  /// Avancement de la lecture, de 0 à 1.
  final double progress;
  final Color playedColor;
  final Color remainingColor;
  final double height;

  /// Appelé avec une fraction 0–1 quand l'utilisateur touche ou glisse.
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) {
    final seek = onSeek;
    return Semantics(
      slider: true,
      label: 'Position de lecture',
      value: '${(progress * 100).round()} %',
      increasedValue: '${((progress + 0.1).clamp(0.0, 1.0) * 100).round()} %',
      decreasedValue: '${((progress - 0.1).clamp(0.0, 1.0) * 100).round()} %',
      onIncrease: seek == null
          ? null
          : () => seek((progress + 0.1).clamp(0.0, 1.0).toDouble()),
      onDecrease: seek == null
          ? null
          : () => seek((progress - 0.1).clamp(0.0, 1.0).toDouble()),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            double fraction(double dx) =>
                width <= 0 ? 0.0 : (dx / width).clamp(0.0, 1.0).toDouble();
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: seek == null
                  ? null
                  : (details) => seek(fraction(details.localPosition.dx)),
              onHorizontalDragUpdate: seek == null
                  ? null
                  : (details) => seek(fraction(details.localPosition.dx)),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: progress),
                duration: context.motion(const Duration(milliseconds: 180)),
                builder: (context, value, _) => CustomPaint(
                  size: Size(width, height),
                  painter: _WaveformPainter(
                    peaks: peaks,
                    progress: value,
                    playedColor: playedColor,
                    remainingColor: remainingColor,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({
    required this.peaks,
    required this.progress,
    required this.playedColor,
    required this.remainingColor,
  });

  final List<double> peaks;
  final double progress;
  final Color playedColor;
  final Color remainingColor;

  static const double _silence = 0.08;

  double _peakAt(int bar, int bars) {
    final start = (bar * peaks.length / bars).floor();
    var end = ((bar + 1) * peaks.length / bars).ceil();
    if (end <= start) end = start + 1;
    if (end > peaks.length) end = peaks.length;
    var peak = 0.0;
    for (var i = start.clamp(0, peaks.length - 1).toInt(); i < end; i++) {
      if (peaks[i] > peak) peak = peaks[i];
    }
    return peak;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const barWidth = AlloSize.waveformBar;
    const gap = AlloSize.waveformGap;
    final bars =
        ((size.width + gap) / (barWidth + gap)).floor().clamp(1, 400).toInt();
    final centerY = size.height / 2;
    final playedX = size.width * progress;

    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth
      ..isAntiAlias = true;

    for (var i = 0; i < bars; i++) {
      final x = i * (barWidth + gap) + barWidth / 2;
      paint.color = x <= playedX ? playedColor : remainingColor;
      final peak = peaks.isEmpty ? 0.0 : _peakAt(i, bars);
      if (peaks.isEmpty || peak < _silence) {
        // Silence (ou absence de données) : un simple point.
        canvas.drawCircle(Offset(x, centerY), 1.1, paint..style = PaintingStyle.fill);
        continue;
      }
      final barHeight = (peak * size.height).clamp(5.0, size.height).toDouble();
      canvas.drawLine(
        Offset(x, centerY - barHeight / 2),
        Offset(x, centerY + barHeight / 2),
        paint..style = PaintingStyle.stroke,
      );
    }

    if (progress > 0 && progress < 1) {
      canvas.drawLine(
        Offset(playedX, 1),
        Offset(playedX, size.height - 1),
        Paint()
          ..color = playedColor
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      !identical(old.peaks, peaks) ||
      old.playedColor != playedColor ||
      old.remainingColor != remainingColor;
}
