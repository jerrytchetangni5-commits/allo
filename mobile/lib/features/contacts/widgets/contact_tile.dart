import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/language_mark.dart';
import 'package:allo/shared/widgets/presence_label.dart';

/// Ligne d'un contact : avatar à anneau de présence, nom, identifiant,
/// statut en toutes lettres, langue préférée, et bouton d'appel.
class ContactTile extends ConsumerWidget {
  const ContactTile({
    super.key,
    required this.contact,
    required this.onTap,
    this.onCall,
    this.onRemove,
  });

  final Contact contact;
  final VoidCallback onTap;

  /// Lance un appel via le module Voix & Appels ; absent : pas de bouton.
  final VoidCallback? onCall;

  /// Retire le contact (mode réel) ; absent : pas de bouton.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presence = ref.watch(presenceOfProvider(contact.id));
    final username = contact.username;

    return Row(
      children: [
        Expanded(
          child: Pressable(
            onPressed: onTap,
            semanticLabel:
                'Ouvrir la conversation avec ${contact.displayName}. '
                '${presenceText(presence)}. Langue ${contact.language.frenchName}.',
            haptic: HapticKind.selection,
            minSize: AlloSize.listItemMin,
            focusRadius: AlloRadius.md,
            pressedScale: 0.985,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
              child: Row(
                children: [
                  ContactAvatar(
                    name: contact.displayName,
                    imageUrl: contact.avatarUrl,
                    presence: presence,
                  ),
                  const SizedBox(width: AlloSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contact.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AlloText.listTitle,
                        ),
                        const SizedBox(height: AlloSpace.xxs),
                        Wrap(
                          spacing: AlloSpace.sm,
                          children: [
                            if (username != null)
                              Text(
                                '@$username',
                                style: AlloText.caption
                                    .copyWith(color: AlloColors.stone),
                              ),
                            PresenceLabel(presence),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AlloSpace.sm),
                  LanguageMark(contact.language),
                ],
              ),
            ),
          ),
        ),
        if (onCall != null)
          Pressable(
            onPressed: onCall,
            semanticLabel: 'Appeler ${contact.displayName}',
            haptic: HapticKind.medium,
            minSize: AlloSpace.touch,
            child: const Padding(
              padding: EdgeInsets.all(AlloSpace.md),
              child: AlloIcon(AlloGlyph.phone, size: 22, color: AlloColors.bone),
            ),
          ),
        if (onRemove != null)
          Pressable(
            onPressed: onRemove,
            semanticLabel: 'Retirer ${contact.displayName}',
            haptic: HapticKind.medium,
            minSize: AlloSpace.touch,
            child: const Padding(
              padding: EdgeInsets.all(AlloSpace.md),
              child: AlloIcon(AlloGlyph.trash, size: 20, color: AlloColors.stone),
            ),
          ),
      ],
    );
  }
}
