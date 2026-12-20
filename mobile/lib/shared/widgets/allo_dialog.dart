import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/widgets/allo_button.dart';

/// Dialogue de confirmation aux couleurs d'Allo. Renvoie true si confirmé.
Future<bool> showAlloConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Annuler',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: AlloColors.ink.fade(0.72),
    builder: (dialogContext) => Dialog(
      backgroundColor: AlloColors.charcoal,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AlloSpace.xl),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AlloRadius.md),
        side: const BorderSide(color: AlloColors.line),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AlloRadius.md),
          boxShadow: AlloShadows.lift,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AlloSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AlloText.title),
              const SizedBox(height: AlloSpace.md),
              Text(body, style: AlloText.body.copyWith(color: AlloColors.stone)),
              const SizedBox(height: AlloSpace.xl),
              AlloButton(
                label: confirmLabel,
                variant: destructive
                    ? AlloButtonVariant.danger
                    : AlloButtonVariant.primary,
                onPressed: () => Navigator.of(dialogContext).pop(true),
              ),
              const SizedBox(height: AlloSpace.sm),
              AlloButton(
                label: cancelLabel,
                variant: AlloButtonVariant.quiet,
                onPressed: () => Navigator.of(dialogContext).pop(false),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return result ?? false;
}
