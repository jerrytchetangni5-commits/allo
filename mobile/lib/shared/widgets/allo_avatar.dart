import 'package:flutter/material.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';

/// Avatar de l'appelant : photo ou monogramme, entouré de filets qui
/// s'étendent doucement. Réduction des animations : un seul filet fixe.
class AlloAvatar extends StatefulWidget {
  const AlloAvatar({
    super.key,
    required this.party,
    this.size = 148,
    this.pulse = true,
  });

  final CallParty party;
  final double size;
  final bool pulse;

  @override
  State<AlloAvatar> createState() => _AlloAvatarState();
}

class _AlloAvatarState extends State<AlloAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: AlloMotion.pulse);

  bool get _animate => widget.pulse && !context.reduceMotion;

  void _sync() {
    if (_animate) {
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
  void didUpdateWidget(AlloAvatar oldWidget) {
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
    final outer = widget.size * 1.7;
    final photo = widget.party.photo;
    return ExcludeSemantics(
      child: SizedBox(
        width: outer,
        height: outer,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _RingsPainter(
                    animation: _controller,
                    innerRadius: widget.size / 2,
                    animate: _animate,
                  ),
                ),
              ),
            ),
            Container(
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AlloColors.charcoal,
                border: Border.all(color: AlloColors.lineStrong),
                image: photo == null
                    ? null
                    : DecorationImage(image: photo, fit: BoxFit.cover),
              ),
              child: photo == null
                  ? Text(
                      widget.party.initials,
                      style: AlloText.display
                          .copyWith(fontSize: widget.size * 0.36),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({
    required this.animation,
    required this.innerRadius,
    required this.animate,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double innerRadius;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxRadius = size.width / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..isAntiAlias = true;

    if (!animate) {
      paint.color = AlloColors.bone.fade(0.18);
      canvas.drawCircle(
        center,
        innerRadius + (maxRadius - innerRadius) * 0.45,
        paint,
      );
      return;
    }
    for (var i = 0; i < 3; i++) {
      final t = (animation.value + i / 3) % 1.0;
      final radius = innerRadius +
          (maxRadius - innerRadius) * Curves.easeOutCubic.transform(t);
      paint.color = AlloColors.amber.fade((1 - t) * 0.35);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.animate != animate || old.innerRadius != innerRadius;
}
