import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/date_format.dart';

/// Séparateur de jour entre deux messages : un filet de chaque côté.
class DateSeparator extends StatelessWidget {
  const DateSeparator({super.key, required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final label = formatDayLabel(day, now: DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AlloSpace.lg),
      child: Semantics(
        header: true,
        label: label,
        child: ExcludeSemantics(
          child: Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AlloSpace.md),
                child: Text(
                  label,
                  style: AlloText.caption.copyWith(color: AlloColors.mist),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
        ),
      ),
    );
  }
}
