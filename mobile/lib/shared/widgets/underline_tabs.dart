import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

class UnderlineTab<T> {
  const UnderlineTab({
    required this.value,
    required this.label,
    this.glyph,
    this.enabled = true,
    this.semanticLabel,
  });

  final T value;
  final String label;
  final AlloGlyph? glyph;
  final bool enabled;
  final String? semanticLabel;
}

/// Onglets en texte avec un soulignement ambre sous l'onglet choisi : même
/// langage que le sélecteur de langue. Sert à la bascule Connexion /
/// Inscription, aux filtres de l'historique et au choix original / traduit.
class UnderlineTabs<T> extends StatelessWidget {
  const UnderlineTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
    this.expand = false,
  });

  final List<UnderlineTab<T>> tabs;
  final T selected;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  /// Répartit les onglets sur toute la largeur.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final tab in tabs)
            if (expand)
              Expanded(child: _TabItem<T>(tab: tab, selected: tab.value == selected, onChanged: onChanged))
            else
              _TabItem<T>(tab: tab, selected: tab.value == selected, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _TabItem<T> extends StatelessWidget {
  const _TabItem({
    required this.tab,
    required this.selected,
    required this.onChanged,
  });

  final UnderlineTab<T> tab;
  final bool selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = !tab.enabled
        ? AlloColors.mist.fade(0.6)
        : (selected ? AlloColors.bone : AlloColors.mist);
    return Pressable(
      onPressed: tab.enabled ? () => onChanged(tab.value) : null,
      semanticLabel: tab.semanticLabel ?? tab.label,
      selected: selected,
      haptic: HapticKind.selection,
      focusRadius: AlloRadius.sm,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AlloSpace.md,
          vertical: AlloSpace.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tab.glyph != null) ...[
                  AlloIcon(tab.glyph!, size: 16, color: color),
                  const SizedBox(width: AlloSpace.xs),
                ],
                Flexible(
                  child: Text(
                    tab.label,
                    textAlign: TextAlign.center,
                    style: AlloText.label.copyWith(fontSize: 14, color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AlloSpace.xs),
            AnimatedContainer(
              duration: context.motion(AlloMotion.base),
              curve: AlloMotion.emphasized,
              height: 2,
              width: selected ? 24 : 0,
              color: AlloColors.amber,
            ),
          ],
        ),
      ),
    );
  }
}
