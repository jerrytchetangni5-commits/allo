import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';

/// Fil de progression : trait fin déterminé ([value] de 0 à 1) ou, sans
/// valeur, segment qui traverse le fil (signature d'Allo). Avec la réduction
/// des animations, le segment indéterminé reste immobile.
class ThreadProgress extends StatefulWidget {
  const ThreadProgress({
    super.key,
    this.value,
    this.color = AlloColors.amber,
    this.trackColor = AlloColors.line,
    this.height = 2,
    this.semanticLabel,
  });

  final double? value;
  final Color color;
  final Color trackColor;
  final double height;
  final String? semanticLabel;

  @override
  State<ThreadProgress> createState() => _ThreadProgressState();
}

class _ThreadProgressState extends State<ThreadProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: AlloMotion.crossing);

  void _sync() {
    final shouldRun = widget.value == null && !context.reduceMotion;
    if (shouldRun) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ThreadProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final bar = SizedBox(
      height: widget.height + 2,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ThreadPainter(
            animation: _controller,
            value: value,
            color: widget.color,
            trackColor: widget.trackColor,
            thickness: widget.height,
          ),
        ),
      ),
    );
    if (widget.semanticLabel == null) return ExcludeSemantics(child: bar);
    return Semantics(
      label: widget.semanticLabel,
      value: value == null ? null : '${(value * 100).round()} %',
      child: ExcludeSemantics(child: bar),
    );
  }
}

class _ThreadPainter extends CustomPainter {
  _ThreadPainter({
    required this.animation,
    required this.value,
    required this.color,
    required this.trackColor,
    required this.thickness,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double? value;
  final Color color;
  final Color trackColor;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final track = Paint()
      ..color = trackColor
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), track);

    final active = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round;

    final v = value;
    if (v != null) {
      final end = size.width * v.clamp(0.0, 1.0);
      if (end > 0) canvas.drawLine(Offset(0, y), Offset(end, y), active);
      return;
    }
    final segment = size.width * 0.3;
    final t = animation.isAnimating ? animation.value : 0.35;
    final start = -segment + (size.width + segment) * t;
    final from = start.clamp(0.0, size.width).toDouble();
    final to = (start + segment).clamp(0.0, size.width).toDouble();
    if (to > from) canvas.drawLine(Offset(from, y), Offset(to, y), active);
  }

  @override
  bool shouldRepaint(_ThreadPainter old) =>
      old.value != value ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.thickness != thickness;
}
