import 'package:flutter/material.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/language_mark.dart';

/// Choix de la langue principale : exclusivement français, anglais, espagnol.
/// Chaque ligne affiche la marque de la langue et son nom dans cette langue.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.label = 'Langue principale',
  });

  final Language selected;
  final ValueChanged<Language> onChanged;
  final bool enabled;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null) ...[
            Text(label!, style: AlloText.label.copyWith(color: AlloColors.mist)),
            const SizedBox(height: AlloSpace.xs),
          ],
          for (var i = 0; i < Language.values.length; i++) ...[
            if (i == 0) const Divider(),
            _LanguageRow(
              language: Language.values[i],
              selected: Language.values[i] == selected,
              onTap: enabled ? () => onChanged(Language.values[i]) : null,
            ),
            const Divider(),
          ],
        ],
      ),
    );
  }
}

class _LanguageRow extends StatelessWidget {
  const _LanguageRow({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final Language language;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onTap,
      semanticLabel: language.nativeName,
      selected: selected,
      haptic: HapticKind.selection,
      focusRadius: AlloRadius.sm,
      minSize: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AlloSpace.sm),
        child: Row(
          children: [
            LanguageMark(language, selected: selected),
            const SizedBox(width: AlloSpace.lg),
            Expanded(
              child: Text(language.nativeName, style: AlloText.bodyLarge),
            ),
            if (selected)
              const AlloIcon(AlloGlyph.check, size: 20, color: AlloColors.amber),
          ],
        ),
      ),
    );
  }
}
