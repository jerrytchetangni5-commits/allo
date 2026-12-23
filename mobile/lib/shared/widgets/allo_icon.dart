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
  chat,
  people,
  clock,
  settings,
  search,
  plus,
  send,
  phone,
  callIn,
  callOut,
  callMissed,
  eye,
  eyeOff,
  checkDouble,
  alert,
  chevronRight,
  chevronDown,
  close,
  lock,
  trash,
  logout,
  user,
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
      case AlloGlyph.chat:
        canvas.drawPath(
          Path()
            ..addRRect(RRect.fromLTRBR(4, 4, 20, 16, const Radius.circular(3)))
            ..moveTo(9, 16)
            ..lineTo(9, 20)
            ..lineTo(13.5, 16),
          stroke,
        );
      case AlloGlyph.people:
        canvas.drawCircle(const Offset(9, 8), 3, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(3.5, 19)
            ..arcToPoint(const Offset(14.5, 19),
                radius: const Radius.circular(5.5)),
          stroke,
        );
        canvas.drawCircle(const Offset(17, 9), 2.5, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(16.2, 14.1)
            ..quadraticBezierTo(20.5, 14.5, 21, 19),
          stroke,
        );
      case AlloGlyph.clock:
        canvas.drawCircle(const Offset(12, 12), 8, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(12, 7)
            ..lineTo(12, 12)
            ..lineTo(15.5, 14),
          stroke,
        );
      case AlloGlyph.settings:
        canvas.drawLine(const Offset(4, 7), const Offset(7, 7), stroke);
        canvas.drawLine(const Offset(11, 7), const Offset(20, 7), stroke);
        canvas.drawCircle(const Offset(9, 7), 2, stroke);
        canvas.drawLine(const Offset(4, 12), const Offset(13, 12), stroke);
        canvas.drawLine(const Offset(17, 12), const Offset(20, 12), stroke);
        canvas.drawCircle(const Offset(15, 12), 2, stroke);
        canvas.drawLine(const Offset(4, 17), const Offset(6, 17), stroke);
        canvas.drawLine(const Offset(10, 17), const Offset(20, 17), stroke);
        canvas.drawCircle(const Offset(8, 17), 2, stroke);
      case AlloGlyph.search:
        canvas.drawCircle(const Offset(11, 11), 6, stroke);
        canvas.drawLine(const Offset(15.5, 15.5), const Offset(20, 20), stroke);
      case AlloGlyph.plus:
        canvas.drawLine(const Offset(12, 5), const Offset(12, 19), stroke);
        canvas.drawLine(const Offset(5, 12), const Offset(19, 12), stroke);
      case AlloGlyph.send:
        canvas.drawLine(const Offset(12, 19), const Offset(12, 6), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 11.5)
            ..lineTo(12, 6)
            ..lineTo(17.5, 11.5),
          stroke,
        );
      case AlloGlyph.phone:
        canvas.drawPath(
          Path()
            ..moveTo(6.5, 4)
            ..lineTo(9.5, 4)
            ..lineTo(11, 8.5)
            ..lineTo(9, 10)
            ..cubicTo(10, 12.5, 11.5, 14, 14, 15)
            ..lineTo(15.5, 13)
            ..lineTo(20, 14.5)
            ..lineTo(20, 17.5)
            ..cubicTo(20, 19, 19, 20, 17.5, 20)
            ..cubicTo(10, 19.5, 4.5, 14, 4, 6.5)
            ..cubicTo(4, 5.2, 5, 4, 6.5, 4)
            ..close(),
          stroke,
        );
      case AlloGlyph.callOut:
        canvas.drawLine(const Offset(6, 18), const Offset(18, 6), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(10, 6)
            ..lineTo(18, 6)
            ..lineTo(18, 14),
          stroke,
        );
      case AlloGlyph.callIn:
        canvas.drawLine(const Offset(18, 6), const Offset(6, 18), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(6, 10)
            ..lineTo(6, 18)
            ..lineTo(14, 18),
          stroke,
        );
      case AlloGlyph.callMissed:
        canvas.drawLine(const Offset(13, 11), const Offset(5, 19), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(5, 13)
            ..lineTo(5, 19)
            ..lineTo(11, 19),
          stroke,
        );
        canvas.drawLine(const Offset(15, 4), const Offset(20, 9), stroke);
        canvas.drawLine(const Offset(20, 4), const Offset(15, 9), stroke);
      case AlloGlyph.eye:
        _eye(canvas, stroke);
      case AlloGlyph.eyeOff:
        _eye(canvas, stroke);
        canvas.drawLine(const Offset(4, 4), const Offset(20, 20), stroke);
      case AlloGlyph.checkDouble:
        canvas.drawPath(
          Path()
            ..moveTo(2, 12.5)
            ..lineTo(6.5, 17)
            ..lineTo(14.5, 8)
            ..moveTo(9.5, 16.2)
            ..lineTo(10.5, 17)
            ..lineTo(20, 7),
          stroke,
        );
      case AlloGlyph.alert:
        canvas.drawPath(
          Path()
            ..moveTo(12, 4)
            ..lineTo(21, 19)
            ..lineTo(3, 19)
            ..close(),
          stroke,
        );
        canvas.drawLine(const Offset(12, 10), const Offset(12, 14), stroke);
        canvas.drawLine(const Offset(12, 16.6), const Offset(12, 16.7), stroke);
      case AlloGlyph.chevronRight:
        canvas.drawPath(
          Path()
            ..moveTo(9, 5)
            ..lineTo(16, 12)
            ..lineTo(9, 19),
          stroke,
        );
      case AlloGlyph.chevronDown:
        canvas.drawPath(
          Path()
            ..moveTo(5, 9)
            ..lineTo(12, 16)
            ..lineTo(19, 9),
          stroke,
        );
      case AlloGlyph.close:
        canvas.drawLine(const Offset(6, 6), const Offset(18, 18), stroke);
        canvas.drawLine(const Offset(18, 6), const Offset(6, 18), stroke);
      case AlloGlyph.lock:
        canvas.drawRRect(
          RRect.fromLTRBR(5, 11, 19, 20, const Radius.circular(2)),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8, 11)
            ..lineTo(8, 8)
            ..arcToPoint(const Offset(16, 8),
                radius: const Radius.circular(4))
            ..lineTo(16, 11),
          stroke,
        );
      case AlloGlyph.trash:
        canvas.drawLine(const Offset(4, 7), const Offset(20, 7), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(9, 7)
            ..lineTo(9, 4)
            ..lineTo(15, 4)
            ..lineTo(15, 7)
            ..moveTo(6, 7)
            ..lineTo(7, 20)
            ..lineTo(17, 20)
            ..lineTo(18, 7),
          stroke,
        );
      case AlloGlyph.logout:
        canvas.drawPath(
          Path()
            ..moveTo(10, 4)
            ..lineTo(5, 4)
            ..lineTo(5, 20)
            ..lineTo(10, 20),
          stroke,
        );
        canvas.drawLine(const Offset(9, 12), const Offset(20, 12), stroke);
        canvas.drawPath(
          Path()
            ..moveTo(16, 8)
            ..lineTo(20, 12)
            ..lineTo(16, 16),
          stroke,
        );
      case AlloGlyph.user:
        canvas.drawCircle(const Offset(12, 8), 4, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(4, 20)
            ..arcToPoint(const Offset(20, 20),
                radius: const Radius.circular(8)),
          stroke,
        );
    }
  }

  void _eye(Canvas canvas, Paint stroke) {
    canvas.drawPath(
      Path()
        ..moveTo(2.5, 12)
        ..quadraticBezierTo(12, 3.5, 21.5, 12)
        ..quadraticBezierTo(12, 20.5, 2.5, 12)
        ..close(),
      stroke,
    );
    canvas.drawCircle(const Offset(12, 12), 3, stroke);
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
