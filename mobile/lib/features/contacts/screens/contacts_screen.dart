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
import 'package:allo/features/contacts/models/contact_models.dart';
import 'package:allo/features/contacts/models/contact_sorting.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/features/contacts/widgets/contact_tile.dart';
import 'package:allo/features/home/widgets/network_calls_panel.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/animations/list_item_appear.dart';
import 'package:allo/shared/models/call_request_builder.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/presence.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/shared/widgets/allo_dialog.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/allo_search_field.dart';
import 'package:allo/shared/widgets/allo_snack.dart';
import 'package:allo/shared/widgets/async_states.dart';
import 'package:allo/shared/widgets/contact_avatar.dart';
import 'package:allo/shared/widgets/demo_badge.dart';
import 'package:allo/shared/widgets/language_mark.dart';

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

/// Onglet 2 : contacts, demandes en attente, recherche locale et annuaire
/// contrôlé (mode réel), présence et appel.
class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(contactsControllerProvider);
    final controller = ref.read(contactsControllerProvider.notifier);
    final presence = ref.watch(presenceProvider);
    final simulated = ref.watch(contactsRepositoryProvider).isSimulated;
    final query = state.query.trim();
    final search = state.search;
    final searchResults = search?.data ?? const <DirectoryUser>[];
    final searching = search?.isLoading ?? false;
    final localContacts = state.visible;

    final Widget body;
    if (state.list.isLoading) {
      body = const LoadingState(label: 'Chargement des contacts…');
    } else if (state.list.hasError) {
      body = ErrorState(
        title: 'Contacts indisponibles',
        failure: state.list.failure!,
        onRetry: controller.reload,
      );
    } else {
      final children = <Widget>[];
      final avecAppels = AlloConfig.networkCalls;

      if (avecAppels && query.isEmpty) {
        children.add(const Padding(
          padding: EdgeInsets.only(right: AlloSpace.sm),
          child: NetworkCallsPanel(),
        ));
      }

      if (query.isEmpty && state.incoming.isNotEmpty) {
        children.add(const _SectionTitle('Demandes reçues'));
        for (final contact in state.incoming) {
          children.add(
            _RequestTile(
              contact: contact,
              actions: [
                AlloButton(
                  label: 'Accepter',
                  glyph: AlloGlyph.check,
                  expand: false,
                  height: 44,
                  compact: true,
                  semanticLabel: 'Accepter ${contact.displayName}',
                  onPressed: state.busy
                      ? null
                      : () => _runAction(
                            context,
                            () async {
                              await controller.acceptUser(contact.id);
                              return '${contact.displayName} ajouté à vos contacts.';
                            },
                          ),
                ),
                AlloButton(
                  label: 'Refuser',
                  variant: AlloButtonVariant.quiet,
                  expand: false,
                  height: 44,
                  compact: true,
                  semanticLabel: 'Refuser ${contact.displayName}',
                  onPressed: state.busy
                      ? null
                      : () => _runAction(
                            context,
                            () async {
                              await controller.removeContact(contact.id);
                              return 'Demande de ${contact.displayName} refusée.';
                            },
                          ),
                ),
              ],
            ),
          );
        }
      }

      if (query.isEmpty && state.outgoing.isNotEmpty) {
        children.add(const _SectionTitle('Demandes envoyées'));
        for (final contact in state.outgoing) {
          children.add(
            _RequestTile(
              contact: contact,
              actions: [
                AlloButton(
                  label: 'Annuler',
                  variant: AlloButtonVariant.quiet,
                  expand: false,
                  height: 44,
                  compact: true,
                  semanticLabel: 'Annuler la demande à ${contact.displayName}',
                  onPressed: state.busy
                      ? null
                      : () => _runAction(
                            context,
                            () async {
                              await controller.removeContact(contact.id);
                              return 'Demande à ${contact.displayName} annulée.';
                            },
                          ),
                ),
              ],
            ),
          );
        }
      }

      if (search != null) {
        children.add(const _SectionTitle('Annuaire Allo'));
        if (searching) {
          children.add(const Padding(
            padding: EdgeInsets.symmetric(vertical: AlloSpace.lg),
            child: LoadingState(label: 'Recherche dans l’annuaire…'),
          ));
        } else if (search.hasError) {
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: AlloSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NoticeBanner(message: search.failure!.message, isError: true),
                const SizedBox(height: AlloSpace.sm),
                AlloButton(
                  label: 'Réessayer',
                  variant: AlloButtonVariant.outline,
                  expand: false,
                  height: 44,
                  compact: true,
                  onPressed: controller.retrySearch,
                ),
              ],
            ),
          ));
        } else if (searchResults.isNotEmpty) {
          for (final user in searchResults) {
            children.add(
              _DirectoryTile(
                user: user,
                busy: state.busy,
                onAdd: () => _runAction(
                  context,
                  () async {
                    final outcome = await controller.addUser(user.contact.id);
                    return outcome == AddContactOutcome.accepted
                        ? '${user.contact.displayName} est maintenant dans vos contacts.'
                        : 'Demande envoyée à ${user.contact.displayName}.';
                  },
                ),
                onAccept: () => _runAction(
                  context,
                  () async {
                    await controller.acceptUser(user.contact.id);
                    return '${user.contact.displayName} ajouté à vos contacts.';
                  },
                ),
                onRemove: () => _runAction(
                  context,
                  () async {
                    await controller.removeContact(user.contact.id);
                    return 'Demande à ${user.contact.displayName} annulée.';
                  },
                ),
              ),
            );
          }
        }
      }

      if (localContacts.isNotEmpty) {
        if (query.isNotEmpty || search != null) {
          children.add(const _SectionTitle('Vos contacts'));
        }
        final contacts = sortByPresence(
          localContacts,
          (id) => presence[id] ?? PresenceInfo.unknown,
        );
        for (final contact in contacts) {
          children.add(
            ListItemAppear(
              index: children.length,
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
                    onRemove: simulated
                        ? null
                        : () => _confirmRemove(context, controller, contact),
                  ),
                  const Divider(),
                ],
              ),
            ),
          );
        }
      }

      if (query.isEmpty &&
          localContacts.isEmpty &&
          state.incoming.isEmpty &&
          state.outgoing.isEmpty) {
        children.add(const Padding(
          padding: EdgeInsets.only(top: AlloSpace.xl),
          child: EmptyState(
            title: 'Aucun contact',
            body: 'Les personnes que vous ajoutez apparaîtront ici, avec leur '
                'langue et leur présence.',
          ),
        ));
      } else if (query.isNotEmpty &&
          !searching &&
          localContacts.isEmpty &&
          (search == null ||
              (search.hasData && searchResults.isEmpty))) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: AlloSpace.lg),
            child: EmptyState(
              title: 'Aucun résultat',
              body: 'Aucun contact ni utilisateur ne correspond à « $query ».',
            ),
          ),
        );
      }

      body = ListView(
        padding: const EdgeInsets.fromLTRB(
          AlloSpace.gutter,
          AlloSpace.sm,
          AlloSpace.sm,
          AlloSpace.xl,
        ),
        children: children,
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
            simulated
                ? 'La recherche porte sur vos contacts. Statuts de présence '
                    'simulés (démonstration).'
                : 'Recherchez un contact ou un utilisateur Allo par nom, '
                    'identifiant ou numéro.',
            style: AlloText.caption.copyWith(color: AlloColors.mist),
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

Future<void> _runAction(
  BuildContext context,
  Future<String> Function() action,
) async {
  try {
    final message = await action();
    if (context.mounted) showAlloSnack(context, message);
  } catch (error) {
    if (context.mounted) showAlloSnack(context, AppFailure.from(error).message);
  }
}

Future<void> _confirmRemove(
  BuildContext context,
  ContactsController controller,
  Contact contact,
) async {
  final confirmed = await showAlloConfirm(
    context,
    title: 'Retirer ce contact ?',
    body: '${contact.displayName} ne sera plus dans vos contacts. Vous ne '
        'pourrez plus l’appeler ni discuter avec lui tant qu’il ne vous aura '
        'pas ajouté à nouveau.',
    confirmLabel: 'Retirer',
    destructive: true,
  );
  if (!confirmed || !context.mounted) return;
  await _runAction(context, () async {
    await controller.removeContact(contact.id);
    return '${contact.displayName} retiré de vos contacts.';
  });
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: AlloSpace.lg,
        bottom: AlloSpace.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: AlloText.sectionTitle.copyWith(color: AlloColors.mist),
        ),
      ),
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile({
    required this.contact,
    required this.actions,
  });

  final Contact contact;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
          child: Row(
            children: [
              ContactAvatar(
                name: contact.displayName,
                imageUrl: contact.avatarUrl,
              ),
              const SizedBox(width: AlloSpace.md),
              Expanded(child: _Identity(contact: contact)),
              LanguageMark(contact.language),
            ],
          ),
        ),
        Wrap(spacing: AlloSpace.sm, runSpacing: AlloSpace.sm, children: actions),
        const SizedBox(height: AlloSpace.md),
        const Divider(),
      ],
    );
  }
}

class _DirectoryTile extends StatelessWidget {
  const _DirectoryTile({
    required this.user,
    required this.busy,
    required this.onAdd,
    required this.onAccept,
    required this.onRemove,
  });

  final DirectoryUser user;
  final bool busy;
  final VoidCallback onAdd;
  final VoidCallback onAccept;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final contact = user.contact;
    final Widget action;
    switch (user.relation) {
      case ContactRelation.none:
        action = AlloButton(
          label: 'Ajouter',
          glyph: AlloGlyph.plus,
          expand: false,
          height: 44,
          compact: true,
          semanticLabel: 'Ajouter ${contact.displayName}',
          onPressed: busy ? null : onAdd,
        );
      case ContactRelation.pendingIn:
        action = AlloButton(
          label: 'Accepter',
          glyph: AlloGlyph.check,
          expand: false,
          height: 44,
          compact: true,
          semanticLabel: 'Accepter ${contact.displayName}',
          onPressed: busy ? null : onAccept,
        );
      case ContactRelation.pendingOut:
        action = AlloButton(
          label: 'Annuler',
          variant: AlloButtonVariant.quiet,
          expand: false,
          height: 44,
          compact: true,
          semanticLabel: 'Annuler la demande à ${contact.displayName}',
          onPressed: busy ? null : onRemove,
        );
      case ContactRelation.contact:
        action = Text(
          'Déjà contact',
          style: AlloText.caption.copyWith(color: AlloColors.verdigris),
        );
      case ContactRelation.blocked:
        action = Text(
          'Bloqué',
          style: AlloText.caption.copyWith(color: AlloColors.madderSoft),
        );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
          child: Row(
            children: [
              ContactAvatar(
                name: contact.displayName,
                imageUrl: contact.avatarUrl,
              ),
              const SizedBox(width: AlloSpace.md),
              Expanded(child: _Identity(contact: contact)),
              LanguageMark(contact.language),
            ],
          ),
        ),
        Align(alignment: Alignment.centerLeft, child: action),
        const SizedBox(height: AlloSpace.md),
        const Divider(),
      ],
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity({required this.contact});

  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final username = contact.username;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          contact.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AlloText.listTitle,
        ),
        if (username != null && username.isNotEmpty) ...[
          const SizedBox(height: AlloSpace.xxs),
          Text(
            '@$username',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AlloText.caption.copyWith(color: AlloColors.stone),
          ),
        ],
      ],
    );
  }
}
