import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/models/presence.dart';

/// Avatar d'un contact : photo ou monogramme. Quand [presence] est fourni, un
/// anneau fin l'entoure : plein vert-de-gris (en ligne), absent (hors ligne),
/// pointillé (inconnu). L'état est toujours aussi écrit en texte à côté.
class ContactAvatar extends StatelessWidget {
  const ContactAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.size = AlloSize.avatarMd,
    this.presence,
  });

  final String name;
  final String? imageUrl;
  final double size;
  final PresenceInfo? presence;

  String get _initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts[1].substring(0, 1))
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final outer = presence == null ? size : size + 8;
    return ExcludeSemantics(
      child: SizedBox(
        width: outer,
        height: outer,
        child: CustomPaint(
          painter: presence == null ? null : _RingPainter(presence!.state),
          child: Center(
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AlloColors.ash,
                border: Border.all(color: AlloColors.line),
                image: url == null
                    ? null
                    : DecorationImage(
                        image: NetworkImage(url),
                        fit: BoxFit.cover,
                      ),
              ),
              child: url == null
                  ? Text(
                      _initials,
                      style: AlloText.listTitle.copyWith(fontSize: size * 0.38),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.state);

  final PresenceState state;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final deflated = rect.deflate(1);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    switch (state) {
      case PresenceState.online:
        paint
          ..color = AlloChatColors.online
          ..strokeWidth = 2;
        canvas.drawOval(deflated, paint);
      case PresenceState.offline:
        break;
      case PresenceState.unknown:
        paint
          ..color = AlloColors.stone.fade(0.55)
          ..strokeWidth = 1;
        const dashes = 20;
        const sweep = 2 * math.pi / dashes;
        for (var i = 0; i < dashes; i++) {
          canvas.drawArc(deflated, i * sweep, sweep * 0.55, false, paint);
        }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.state != state;
}
