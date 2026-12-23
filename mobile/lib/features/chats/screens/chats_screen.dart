import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/chats/providers/chats_providers.dart';
import 'package:allo/features/chats/widgets/conversation_tile.dart';
import 'package:allo/shared/animations/list_item_appear.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/conversation.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/allo_search_field.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/demo_badge.dart';

sealed class _ChatRow {
  const _ChatRow();
}

final class _HeaderRow extends _ChatRow {
  const _HeaderRow(this.title);

  final String title;
}

final class _TileRow extends _ChatRow {
  const _TileRow(this.conversation);

  final Conversation conversation;
}

/// Onglet 1 : liste des conversations, recherche, bouton « nouvelle discussion ».
class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatsControllerProvider);
    final controller = ref.read(chatsControllerProvider.notifier);
    final myId = ref.watch(currentUserIdProvider) ?? '';

    final Widget body;
    if (state.list.isLoading) {
      body = const LoadingState(label: 'Chargement des conversations…');
    } else if (state.list.hasError) {
      body = ErrorState(
        title: 'Conversations indisponibles',
        failure: state.list.failure!,
        onRetry: controller.reload,
      );
    } else if (state.all.isEmpty) {
      body = EmptyState(
        title: 'Aucune conversation',
        body: 'Choisissez un contact pour écrire ou parler, chacun dans sa langue.',
        actionLabel: 'Nouvelle discussion',
        onAction: () => context.push(AlloRoutes.newChat),
      );
    } else if (state.visible.isEmpty) {
      body = EmptyState(
        title: 'Aucun résultat',
        body: 'Aucune conversation ne correspond à « ${state.query.trim()} ».',
      );
    } else {
      final unread = state.visible.where((c) => c.hasUnread).toList();
      final others = state.visible.where((c) => !c.hasUnread).toList();
      final rows = <_ChatRow>[
        if (unread.isNotEmpty) const _HeaderRow('Non lues'),
        ...unread.map(_TileRow.new),
        if (others.isNotEmpty && unread.isNotEmpty) const _HeaderRow('Récentes'),
        ...others.map(_TileRow.new),
      ];
      body = RefreshIndicator(
        color: AlloColors.amber,
        backgroundColor: AlloColors.charcoal,
        onRefresh: () => controller.reload(silent: true),
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.gutter,
            AlloSpace.sm,
            AlloSpace.md,
            104,
          ),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            switch (row) {
              case _HeaderRow():
                return Padding(
                  padding: const EdgeInsets.fromLTRB(0, AlloSpace.lg, 0, AlloSpace.xs),
                  child: Semantics(
                    header: true,
                    child: Text(
                      row.title,
                      style: AlloText.sectionTitle.copyWith(color: AlloColors.mist),
                    ),
                  ),
                );
              case _TileRow():
                return ListItemAppear(
                  index: index,
                  child: Column(
                    children: [
                      ConversationTile(
                        conversation: row.conversation,
                        myUserId: myId,
                        onTap: () => context.push(
                          AlloRoutes.conversationPath(row.conversation.id),
                        ),
                      ),
                      const Divider(),
                    ],
                  ),
                );
            }
          },
        ),
      );
    }

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AlloSpace.gutter,
                AlloSpace.lg,
                AlloSpace.gutter,
                AlloSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Conversations', style: AlloText.display),
                    ),
                  ),
                  const DemoBadge(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AlloSpace.gutter),
              child: AlloSearchField(
                hint: 'Rechercher une conversation',
                onChanged: controller.setQuery,
              ),
            ),
            Expanded(child: body),
          ],
        ),
        Positioned(
          right: AlloSpace.gutter,
          bottom: AlloSpace.lg,
          child: Pressable(
            onPressed: () => context.push(AlloRoutes.newChat),
            semanticLabel: 'Nouvelle discussion',
            minSize: 56,
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AlloColors.amber,
                boxShadow: AlloShadows.lift,
              ),
              child: const AlloIcon(
                AlloGlyph.plus,
                size: 26,
                color: AlloColors.ink,
                strokeWidth: 1.8,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
