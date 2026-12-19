import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Glyphes d'Allo : un seul trait de 1,5 px, extrémités arrondies, sur une
/// grille de 24. Ils remplacent les icônes Material par défaut.
enum AlloGlyph {
  mic,
  micOff,
  translate,
  speaker,
  hangup,
  play,
  pause,
  stop,
  check,
  restart,
  back,
  lines,
  voice,
}

/// Icône décorative : exclue de l'arbre de sémantique. Le contrôle qui la
/// contient porte le libellé accessible.
class AlloIcon extends StatelessWidget {
  const AlloIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color,
    this.strokeWidth = 1.5,
  });

  final AlloGlyph glyph;
  final double size;
  final Color? color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? IconTheme.of(context).color ?? AlloColors.bone;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _GlyphPainter(glyph, resolved, strokeWidth),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.strokeWidth);

  final AlloGlyph glyph;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    switch (glyph) {
      case AlloGlyph.mic:
        _mic(canvas, stroke);
      case AlloGlyph.micOff:
        _mic(canvas, stroke);
        canvas.drawLine(const Offset(4, 4), const Offset(20, 20), stroke);
      case AlloGlyph.translate:
        canvas.drawPath(
          Path()
            ..moveTo(4, 8)
            ..lineTo(20, 8)
            ..moveTo(16, 4)
            ..lineTo(20, 8)
            ..lineTo(16, 12)
            ..moveTo(20, 16)
            ..lineTo(4, 16)
            ..moveTo(8, 12)
            ..lineTo(4, 16)
            ..lineTo(8, 20),
          stroke,
        );
      case AlloGlyph.speaker:
        canvas.drawPath(
          Path()
            ..moveTo(4, 9)
            ..lineTo(8, 9)
            ..lineTo(12, 5)
            ..lineTo(12, 19)
            ..lineTo(8, 15)
            ..lineTo(4, 15)
            ..close(),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(15, 9)
            ..arcToPoint(const Offset(15, 15),
                radius: const Radius.circular(4)),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(17.5, 6.5)
            ..arcToPoint(const Offset(17.5, 17.5),
                radius: const Radius.circular(8)),
          stroke,
        );
      case AlloGlyph.hangup:
        canvas.drawPath(
          Path()
            ..moveTo(3, 15)
            ..quadraticBezierTo(12, 7, 21, 15)
            ..lineTo(18.5, 18)
            ..lineTo(15.5, 16)
            ..quadraticBezierTo(12, 14.5, 8.5, 16)
            ..lineTo(5.5, 18)
            ..close(),
          stroke,
        );
      case AlloGlyph.play:
        canvas.drawPath(
          Path()
            ..moveTo(8, 5)
            ..lineTo(19, 12)
            ..lineTo(8, 19)
            ..close(),
          stroke,
        );
      case AlloGlyph.pause:
        canvas.drawLine(const Offset(9, 5), const Offset(9, 19), stroke);
        canvas.drawLine(const Offset(15, 5), const Offset(15, 19), stroke);
      case AlloGlyph.stop:
        canvas.drawRRect(
          RRect.fromLTRBR(7, 7, 17, 17, const Radius.circular(2)),
          stroke,
        );
      case AlloGlyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(5, 12.5)
            ..lineTo(10, 17.5)
            ..lineTo(19, 7),
          stroke,
        );
      case AlloGlyph.restart:
        canvas.drawPath(
          Path()
            ..addArc(
              Rect.fromCircle(center: const Offset(12, 12), radius: 7),
              -math.pi / 2,
              -math.pi * 1.5,
            ),
          stroke,
        );
        canvas.drawLine(const Offset(19, 12), const Offset(16.6, 14.4), stroke);
        canvas.drawLine(const Offset(19, 12), const Offset(21.4, 14.4), stroke);
      case AlloGlyph.back:
        canvas.drawPath(
          Path()
            ..moveTo(15, 5)
            ..lineTo(8, 12)
            ..lineTo(15, 19),
          stroke,
        );
      case AlloGlyph.lines:
        canvas.drawLine(const Offset(5, 7), const Offset(19, 7), stroke);
        canvas.drawLine(const Offset(5, 12), const Offset(15, 12), stroke);
        canvas.drawLine(const Offset(5, 17), const Offset(11, 17), stroke);
      case AlloGlyph.voice:
        canvas.drawLine(const Offset(5, 10), const Offset(5, 14), stroke);
        canvas.drawLine(const Offset(8.5, 7), const Offset(8.5, 17), stroke);
        canvas.drawLine(const Offset(12, 4), const Offset(12, 20), stroke);
        canvas.drawLine(const Offset(15.5, 8), const Offset(15.5, 16), stroke);
        canvas.drawLine(const Offset(19, 10.5), const Offset(19, 13.5), stroke);
    }
  }

  void _mic(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
      RRect.fromLTRBR(9, 3, 15, 13, const Radius.circular(3)),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6, 11)
        ..arcToPoint(
          const Offset(18, 11),
          radius: const Radius.circular(6),
          clockwise: false,
        ),
      stroke,
    );
    canvas.drawLine(const Offset(12, 17), const Offset(12, 21), stroke);
    canvas.drawLine(const Offset(9, 21), const Offset(15, 21), stroke);
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
