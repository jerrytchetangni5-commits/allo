import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/router/voice_module_navigator.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/chats/providers/chats_providers.dart';
import 'package:allo/features/contacts/models/contact_sorting.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/features/contacts/widgets/contact_tile.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/animations/list_item_appear.dart';
import 'package:allo/shared/models/call_request_builder.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/presence.dart';
import 'package:allo/features/home/widgets/network_calls_panel.dart';
import 'package:allo/shared/widgets/allo_search_field.dart';
import 'package:allo/shared/widgets/allo_snack.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/demo_badge.dart';

/// Ouvre (ou crée) la conversation avec [contact] puis l'affiche.
Future<void> openChatWith(
  BuildContext context,
  WidgetRef ref,
  Contact contact, {
  bool replace = false,
}) async {
  try {
    final conversation =
        await ref.read(chatsControllerProvider.notifier).openWith(contact.id);
    if (!context.mounted) return;
    final path = AlloRoutes.conversationPath(conversation.id);
    if (replace) {
      context.pushReplacement(path);
    } else {
      context.push(path);
    }
  } catch (error) {
    if (context.mounted) showAlloSnack(context, AppFailure.from(error).message);
  }
}

/// Lance un appel vocal en passant par le module Voix & Appels.
Future<void> callContact(
  BuildContext context,
  WidgetRef ref,
  Contact contact, {
  required CallOrigin origin,
  String? conversationId,
}) async {
  final me = ref.read(profileProvider).value;
  if (me == null) return;
  await ref.read(voiceModuleNavigatorProvider).startCall(
        buildCallRequest(
          me: me,
          contact: contact,
          origin: origin,
          conversationId: conversationId,
        ),
      );
}

/// Onglet 2 : contacts, recherche instantanée locale, présence, appel.
class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactsControllerProvider);
    final controller = ref.read(contactsControllerProvider.notifier);
    final presence = ref.watch(presenceProvider);

    final Widget body;
    if (state.list.isLoading) {
      body = const LoadingState(label: 'Chargement des contacts…');
    } else if (state.list.hasError) {
      body = ErrorState(
        title: 'Contacts indisponibles',
        failure: state.list.failure!,
        onRetry: controller.reload,
      );
    } else if (state.all.isEmpty) {
      body = const EmptyState(
        title: 'Aucun contact',
        body: 'Les personnes que vous ajoutez apparaîtront ici, avec leur '
            'langue et leur présence.',
      );
    } else if (state.visible.isEmpty) {
      body = EmptyState(
        title: 'Aucun résultat',
        body: 'Aucun contact ne correspond à « ${state.query.trim()} ».',
      );
    } else {
      final contacts = sortByPresence(
        state.visible,
        (id) => presence[id] ?? PresenceInfo.unknown,
      );
      // Le panneau « Appels réels » est le premier élément de la liste : il
      // défile avec les contacts et ne peut donc plus déborder de l'écran.
      final avecAppels = AlloConfig.networkCalls;
      body = ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AlloSpace.gutter,
          AlloSpace.sm,
          AlloSpace.sm,
          AlloSpace.xl,
        ),
        itemCount: contacts.length + (avecAppels ? 1 : 0),
        itemBuilder: (context, index) {
          if (avecAppels && index == 0) {
            return const Padding(
              padding: EdgeInsets.only(right: AlloSpace.sm),
              child: NetworkCallsPanel(),
            );
          }
          final contact = contacts[index - (avecAppels ? 1 : 0)];
          return ListItemAppear(
            index: index,
            child: Column(
              children: [
                ContactTile(
                  contact: contact,
                  onTap: () => openChatWith(context, ref, contact),
                  onCall: () => callContact(
                    context,
                    ref,
                    contact,
                    origin: CallOrigin.contacts,
                  ),
                ),
                const Divider(),
              ],
            ),
          );
        },
      );
    }

    return Column(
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
                  child: Text('Contacts', style: AlloText.display),
                ),
              ),
              const DemoBadge(),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AlloSpace.gutter),
          child: AlloSearchField(
            hint: 'Nom, identifiant ou numéro',
            semanticLabel: 'Rechercher un contact par nom, identifiant ou numéro',
            onChanged: controller.setQuery,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AlloSpace.gutter,
            AlloSpace.sm,
            AlloSpace.gutter,
            0,
          ),
          child: Text(
            AlloConfig.isDemo
                ? 'La recherche porte sur vos contacts. Statuts de présence '
                    'simulés (démonstration).'
                : 'La recherche porte sur vos contacts enregistrés.',
            style: AlloText.caption.copyWith(color: AlloColors.mist),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}
