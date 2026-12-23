import 'package:flutter/material.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Champ de recherche à filet, avec bouton d'effacement.
class AlloSearchField extends StatefulWidget {
  const AlloSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.controller,
    this.semanticLabel,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final String? semanticLabel;

  @override
  State<AlloSearchField> createState() => _AlloSearchFieldState();
}

class _AlloSearchFieldState extends State<AlloSearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();
  late final bool _ownsController = widget.controller == null;
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (mounted) setState(() => _hasFocus = _focusNode.hasFocus);
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const AlloIcon(AlloGlyph.search, size: 20, color: AlloColors.stone),
            const SizedBox(width: AlloSpace.md),
            Expanded(
              child: Semantics(
                label: widget.semanticLabel ?? widget.hint,
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  onChanged: widget.onChanged,
                  textInputAction: TextInputAction.search,
                  style: AlloText.bodyLarge,
                  cursorColor: AlloColors.amber,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: AlloSpace.md),
                    hintText: widget.hint,
                    hintStyle: AlloText.bodyLarge
                        .copyWith(color: AlloColors.mist),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) {
                if (value.text.isEmpty) {
                  return const SizedBox(width: AlloSpace.touch);
                }
                return Pressable(
                  onPressed: _clear,
                  semanticLabel: 'Effacer la recherche',
                  child: const Padding(
                    padding: EdgeInsets.all(AlloSpace.md),
                    child: AlloIcon(
                      AlloGlyph.close,
                      size: 18,
                      color: AlloColors.stone,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        AnimatedContainer(
          duration: context.motion(AlloMotion.quick),
          height: _hasFocus ? 2 : 1,
          color: _hasFocus ? AlloColors.amber : AlloColors.lineStrong,
        ),
      ],
    );
  }
}
