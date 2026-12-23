import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Champ de saisie à filet : libellé au-dessus, soulignement qui passe à
/// l'ambre au focus et à la garance en cas d'erreur, message d'erreur annoncé
/// aux lecteurs d'écran. Pas de champ Material rempli ni encadré.
class AlloTextField extends StatefulWidget {
  const AlloTextField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.errorText,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.autofillHints,
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.maxLines = 1,
    this.maxLength,
    this.inputFormatters,
    this.focusNode,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? errorText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final int maxLines;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<AlloTextField> createState() => _AlloTextFieldState();
}

class _AlloTextFieldState extends State<AlloTextField> {
  late final FocusNode _focusNode = widget.focusNode ?? FocusNode();
  late final bool _ownsNode = widget.focusNode == null;
  bool _hasFocus = false;
  late bool _obscured = widget.obscureText;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() => _hasFocus = _focusNode.hasFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocus);
    if (_ownsNode) _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.errorText;
    final hasError = error != null;
    final lineColor = hasError
        ? AlloColors.madderSoft
        : (_hasFocus ? AlloColors.amber : AlloColors.lineStrong);
    final labelColor = hasError
        ? AlloColors.madderSoft
        : (_hasFocus ? AlloColors.amber : AlloColors.mist);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label, style: AlloText.label.copyWith(color: labelColor)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Semantics(
                label: widget.label,
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focusNode,
                  enabled: widget.enabled,
                  autofocus: widget.autofocus,
                  obscureText: _obscured,
                  enableSuggestions: !widget.obscureText,
                  autocorrect: !widget.obscureText,
                  keyboardType: widget.keyboardType,
                  textInputAction: widget.textInputAction,
                  autofillHints: widget.autofillHints,
                  onSubmitted: widget.onSubmitted,
                  onChanged: widget.onChanged,
                  maxLines: widget.obscureText ? 1 : widget.maxLines,
                  maxLength: widget.maxLength,
                  inputFormatters: widget.inputFormatters,
                  style: AlloText.bodyLarge,
                  cursorColor: AlloColors.amber,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: AlloSpace.md,
                    ),
                    hintText: widget.hint,
                    hintStyle: AlloText.bodyLarge.copyWith(
                      color: AlloColors.mist,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.obscureText)
              Pressable(
                onPressed: () => setState(() => _obscured = !_obscured),
                semanticLabel: _obscured
                    ? 'Afficher le mot de passe'
                    : 'Masquer le mot de passe',
                child: Padding(
                  padding: const EdgeInsets.all(AlloSpace.md),
                  child: AlloIcon(
                    _obscured ? AlloGlyph.eye : AlloGlyph.eyeOff,
                    size: 20,
                    color: AlloColors.stone,
                  ),
                ),
              ),
          ],
        ),
        AnimatedContainer(
          duration: context.motion(AlloMotion.quick),
          height: _hasFocus ? 2 : 1,
          color: lineColor,
        ),
        AnimatedSize(
          duration: context.motion(AlloMotion.base),
          curve: AlloMotion.emphasized,
          alignment: Alignment.topLeft,
          child: error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: AlloSpace.sm),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: AlloText.caption
                          .copyWith(color: AlloColors.madderSoft),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
