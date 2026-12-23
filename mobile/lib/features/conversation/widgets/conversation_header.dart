import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/presence_label.dart';

/// En-tête de conversation : retour, avatar à anneau de présence, nom,
/// statut, paire de langues (par exemple « FR ⇄ EN ») et bouton d'appel.
class ConversationHeader extends ConsumerWidget {
  const ConversationHeader({
    super.key,
    required this.contact,
    required this.myLanguage,
    required this.onBack,
    required this.onCall,
  });

  final Contact contact;
  final Language myLanguage;
  final VoidCallback onBack;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presence = ref.watch(presenceOfProvider(contact.id));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AlloSpace.xs,
        AlloSpace.xs,
        AlloSpace.xs,
        AlloSpace.xs,
      ),
      child: Row(
        children: [
          Pressable(
            onPressed: onBack,
            semanticLabel: 'Retour aux conversations',
            child: const Padding(
              padding: EdgeInsets.all(AlloSpace.md),
              child: AlloIcon(AlloGlyph.back, size: 22),
            ),
          ),
          ContactAvatar(
            name: contact.displayName,
            imageUrl: contact.avatarUrl,
            size: 40,
            presence: presence,
          ),
          const SizedBox(width: AlloSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    contact.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AlloText.listTitle,
                  ),
                ),
                Wrap(
                  spacing: AlloSpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PresenceLabel(presence),
                    _PairBadge(mine: myLanguage, theirs: contact.language),
                  ],
                ),
              ],
            ),
          ),
          Pressable(
            onPressed: onCall,
            semanticLabel: 'Appeler ${contact.displayName}',
            haptic: HapticKind.medium,
            child: const Padding(
              padding: EdgeInsets.all(AlloSpace.md),
              child: AlloIcon(AlloGlyph.phone, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paire de langues de la conversation : la vôtre et celle du contact.
class _PairBadge extends StatelessWidget {
  const _PairBadge({required this.mine, required this.theirs});

  final Language mine;
  final Language theirs;

  @override
  Widget build(BuildContext context) {
    final style = AlloText.stamp.copyWith(
      color: AlloColors.stone,
      fontWeight: FontWeight.w600,
    );
    return Semantics(
      label: 'Paire de langues : ${mine.frenchName} et ${theirs.frenchName}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AlloSpace.sm,
            vertical: 1,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AlloRadius.pill),
            border: Border.all(color: AlloColors.lineStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(mine.short, style: style),
              const SizedBox(width: AlloSpace.xs),
              const AlloIcon(
                AlloGlyph.translate,
                size: 12,
                color: AlloColors.amber,
              ),
              const SizedBox(width: AlloSpace.xs),
              Text(theirs.short, style: style),
            ],
          ),
        ),
      ),
    );
  }
}
