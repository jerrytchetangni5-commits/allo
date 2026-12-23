import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/thread_progress.dart';

enum AlloButtonVariant { primary, outline, quiet, danger }

/// Bouton en pilule. Quatre variantes : plein ambre, filet, texte, garance.
class AlloButton extends StatelessWidget {
  const AlloButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AlloButtonVariant.primary,
    this.glyph,
    this.expand = true,
    this.height = 56,
    this.haptic = HapticKind.light,
    this.loading = false,
    this.compact = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final AlloButtonVariant variant;
  final AlloGlyph? glyph;
  final bool expand;
  final double height;
  final HapticKind haptic;
  final bool loading;

  /// Marges horizontales réduites, pour deux boutons côte à côte.
  final bool compact;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;

    final Color background;
    final Color foreground;
    final Color? border;
    if (!enabled) {
      background = variant == AlloButtonVariant.quiet
          ? Colors.transparent
          : AlloColors.ash;
      foreground = AlloColors.mist;
      border = null;
    } else {
      switch (variant) {
        case AlloButtonVariant.primary:
          background = AlloColors.amber;
          foreground = AlloColors.ink;
          border = null;
        case AlloButtonVariant.outline:
          background = Colors.transparent;
          foreground = AlloColors.bone;
          border = AlloColors.lineStrong;
        case AlloButtonVariant.quiet:
          background = Colors.transparent;
          foreground = AlloColors.stone;
          border = null;
        case AlloButtonVariant.danger:
          background = AlloColors.madder;
          foreground = AlloColors.bone;
          border = null;
      }
    }

    final content = loading
        ? SizedBox(
            width: 56,
            child: ThreadProgress(color: foreground, trackColor: foreground.fade(0.2)),
          )
        : Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (glyph != null) ...[
                AlloIcon(glyph!, size: 20, color: foreground),
                const SizedBox(width: AlloSpace.sm),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: AlloText.button.copyWith(color: foreground),
                ),
              ),
            ],
          );

    return Pressable(
      onPressed: enabled ? onPressed : null,
      semanticLabel: semanticLabel ?? label,
      haptic: haptic,
      minSize: height,
      child: AnimatedContainer(
        duration: context.motion(AlloMotion.quick),
        curve: AlloMotion.standard,
        constraints: BoxConstraints(minHeight: height),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AlloSpace.lg : AlloSpace.xl,
          vertical: AlloSpace.sm,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AlloRadius.pill),
          border: border == null ? null : Border.all(color: border),
        ),
        child: content,
      ),
    );
  }
}
