import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';

/// Pastille de messages non lus : le nombre, en encre sur ambre.
class UnreadBadge extends StatelessWidget {
  const UnreadBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: Container(
        constraints: const BoxConstraints(minWidth: AlloSize.badge),
        height: AlloSize.badge,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AlloChatColors.unread,
          borderRadius: BorderRadius.circular(AlloRadius.pill),
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          style: AlloText.caption.copyWith(
            fontWeight: FontWeight.w700,
            color: AlloColors.ink,
          ),
        ),
      ),
    );
  }
}
