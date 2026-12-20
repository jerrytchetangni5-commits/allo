import 'package:flutter/widgets.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/shared/animations/motion.dart';

/// Base de toutes les commandes tactiles d'Allo : zone tactile minimale,
/// animation de pression, retour haptique, focus clavier visible et
/// sémantique accessible. Le [semanticLabel] est obligatoire : il remplace
/// la sémantique des enfants.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onPressed,
    required this.child,
    required this.semanticLabel,
    this.semanticValue,
    this.toggled,
    this.selected,
    this.enabled = true,
    this.haptic = HapticKind.light,
    this.pressedScale = 0.95,
    this.minSize = AlloSpace.touch,
    this.focusRadius = AlloRadius.pill,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final String semanticLabel;
  final String? semanticValue;
  final bool? toggled;
  final bool? selected;
  final bool enabled;
  final HapticKind haptic;
  final double pressedScale;
  final double minSize;
  final double focusRadius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.enabled && widget.onPressed != null;

  void _activate() {
    if (!_enabled) return;
    AlloHaptics.play(widget.haptic);
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final scale =
        (_pressed && !context.reduceMotion) ? widget.pressedScale : 1.0;

    final content = FocusableActionDetector(
      enabled: _enabled,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
        onTap: _enabled ? _activate : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: widget.minSize,
            minHeight: widget.minSize,
          ),
          child: AnimatedScale(
            scale: scale,
            duration: context.motion(AlloMotion.instant),
            curve: AlloMotion.standard,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.focusRadius),
                border: _focused
                    ? Border.all(color: AlloColors.bone, width: 1.5)
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticLabel,
      value: widget.semanticValue,
      toggled: widget.toggled,
      selected: widget.selected,
      onTap: _enabled ? _activate : null,
      excludeSemantics: true,
      child: content,
    );
  }
}
