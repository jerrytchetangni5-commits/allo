import 'package:flutter/material.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';

/// Sélecteur FR / EN / ES : trois mots, un soulignement ambre sous la langue
/// choisie. Pas de pastilles ni de segments Material.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.semanticLabel = 'Langue',
    this.languages = Language.values,
  });

  final Language selected;
  final ValueChanged<Language> onChanged;
  final String semanticLabel;
  final List<Language> languages;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final language in languages)
            _LanguageOption(
              language: language,
              selected: language == selected,
              onTap: () => onChanged(language),
            ),
        ],
      ),
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final Language language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onTap,
      semanticLabel: language.nativeName,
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
            Text(
              language.short,
              style: AlloText.button.copyWith(
                color: selected ? AlloColors.bone : AlloColors.mist,
              ),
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
