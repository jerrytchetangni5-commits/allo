import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/contacts/models/contact_sorting.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/features/contacts/screens/contacts_screen.dart';
import 'package:allo/features/contacts/widgets/contact_tile.dart';
import 'package:allo/shared/animations/list_item_appear.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/presence.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/allo_search_field.dart';
import 'package:allo/shared/widgets/async_states.dart';

/// Choix d'un contact pour démarrer une discussion (bouton d'action rapide).
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key});

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(contactsControllerProvider);
    final presence = ref.watch(presenceProvider);

    final Widget body;
    if (state.list.isLoading) {
      body = const LoadingState(label: 'Chargement des contacts…');
    } else if (state.list.hasError) {
      body = ErrorState(
        title: 'Contacts indisponibles',
        failure: state.list.failure!,
        onRetry: ref.read(contactsControllerProvider.notifier).reload,
      );
    } else {
      final filtered = state.all.where((c) => c.matches(_query)).toList();
      if (filtered.isEmpty) {
        body = EmptyState(
          title: state.all.isEmpty ? 'Aucun contact' : 'Aucun résultat',
          body: state.all.isEmpty
              ? 'Vous n’avez pas encore de contact avec qui discuter.'
              : 'Aucun contact ne correspond à « ${_query.trim()} ».',
        );
      } else {
        final contacts = sortByPresence(
          filtered,
          (id) => presence[id] ?? PresenceInfo.unknown,
        );
        body = ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.gutter,
            AlloSpace.sm,
            AlloSpace.gutter,
            AlloSpace.xl,
          ),
          itemCount: contacts.length,
          itemBuilder: (context, index) => ListItemAppear(
            index: index,
            child: Column(
              children: [
                ContactTile(
                  contact: contacts[index],
                  onTap: () => openChatWith(
                    context,
                    ref,
                    contacts[index],
                    replace: true,
                  ),
                ),
                const Divider(),
              ],
            ),
          ),
        );
      }
    }

    return Scaffold(
      body: AlloBackdrop(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AlloSpace.sm,
                  AlloSpace.sm,
                  AlloSpace.gutter,
                  AlloSpace.sm,
                ),
                child: Row(
                  children: [
                    Pressable(
                      onPressed: () => context.pop(),
                      semanticLabel: 'Fermer',
                      child: const Padding(
                        padding: EdgeInsets.all(AlloSpace.md),
                        child: AlloIcon(AlloGlyph.close, size: 22),
                      ),
                    ),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Nouvelle discussion',
                          style: AlloText.title,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AlloSpace.gutter),
                child: AlloSearchField(
                  hint: 'Nom, identifiant ou numéro',
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}
