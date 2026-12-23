import 'package:flutter/material.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';

/// Marque discrète d'une langue : le code dans un cercle au trait. Remplace
/// les drapeaux (ambigus pour l'anglais, inégaux d'un système à l'autre).
class LanguageMark extends StatelessWidget {
  const LanguageMark(this.language, {super.key, this.selected = false});

  final Language language;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? AlloColors.amber : AlloColors.lineStrong,
          ),
        ),
        child: Text(
          language.short,
          style: AlloText.caption.copyWith(
            fontWeight: FontWeight.w600,
            color: selected ? AlloColors.bone : AlloColors.stone,
          ),
        ),
      ),
    );
  }
}
