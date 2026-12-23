import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/unread_badge.dart';

class AlloNavDestination {
  const AlloNavDestination({required this.glyph, required this.label});

  final AlloGlyph glyph;
  final String label;
}

/// Barre de navigation d'Allo : un filet en haut, quatre destinations au
/// trait, et un trait ambre qui glisse sous l'onglet actif. Ce n'est pas la
/// `NavigationBar` de Material 3.
class AlloNavBar extends StatelessWidget {
  const AlloNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
    required this.unreadChats,
  });

  static const List<AlloNavDestination> destinations = [
    AlloNavDestination(glyph: AlloGlyph.chat, label: 'Chats'),
    AlloNavDestination(glyph: AlloGlyph.people, label: 'Contacts'),
    AlloNavDestination(glyph: AlloGlyph.clock, label: 'Historique'),
    AlloNavDestination(glyph: AlloGlyph.settings, label: 'Paramètres'),
  ];

  final int currentIndex;
  final ValueChanged<int> onSelected;
  final int unreadChats;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final count = destinations.length;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AlloColors.ink,
        border: Border(top: BorderSide(color: AlloColors.line)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: SizedBox(
          height: AlloSize.navBarHeight,
          child: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < count; i++)
                    Expanded(
                      child: _NavItem(
                        destination: destinations[i],
                        selected: i == currentIndex,
                        badge: i == 0 ? unreadChats : 0,
                        onTap: () => onSelected(i),
                      ),
                    ),
                ],
              ),
              ExcludeSemantics(
                child: AnimatedAlign(
                  duration: context.motion(AlloMotion.base),
                  curve: AlloMotion.emphasized,
                  alignment: Alignment(-1 + 2 * currentIndex / (count - 1), -1),
                  child: FractionallySizedBox(
                    widthFactor: 1 / count,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: 28,
                        height: 2,
                        color: AlloColors.amber,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.badge,
    required this.onTap,
  });

  final AlloNavDestination destination;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AlloColors.bone : AlloColors.mist;
    final label = badge > 0
        ? '${destination.label}, $badge message${badge > 1 ? 's' : ''} non lu${badge > 1 ? 's' : ''}'
        : destination.label;
    return Pressable(
      onPressed: onTap,
      semanticLabel: label,
      selected: selected,
      haptic: HapticKind.selection,
      focusRadius: AlloRadius.md,
      pressedScale: 0.92,
      minSize: AlloSpace.touch,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AlloIcon(destination.glyph, size: 24, color: color),
                if (badge > 0)
                  Positioned(
                    top: -8,
                    right: -16,
                    child: UnreadBadge(badge),
                  ),
              ],
            ),
            const SizedBox(height: AlloSpace.xs),
            ExcludeSemantics(
              child: Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AlloText.caption.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
