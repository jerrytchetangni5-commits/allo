import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/services/network_calls_session.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/features/contacts/providers/presence_provider.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Appels réels : état de l'écoute temps réel et contacts en ligne à appeler.
///
/// L'écoute des appels entrants vit dans [networkCallsSessionProvider] : elle
/// reste active même quand cet écran n'est plus affiché.
class NetworkCallsPanel extends ConsumerWidget {
  const NetworkCallsPanel({super.key});

  Future<void> _appeler(
    BuildContext context,
    WidgetRef ref,
    Contact contact,
  ) async {
    final me = ref.read(profileProvider).value;
    try {
      await ref.read(callServiceProvider).startCall(
            CallParty(
              id: contact.id,
              name: contact.displayName,
              subtitle: contact.username == null ? '' : '@${contact.username}',
              language: contact.language,
            ),
            withTranslation: true,
            target: me?.language ?? Language.fr,
          );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content:
                Text('Appel impossible : ${AppFailure.from(error).message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(networkCallsSessionProvider);
    final contacts = ref.watch(contactsControllerProvider).all;
    final presence = ref.watch(presenceProvider);
    final online = contacts
        .where((contact) => presence[contact.id]?.isOnline ?? false)
        .toList();

    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final listening = session.isListening;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Appels réels', style: AlloText.heading)),
                if (listening)
                  const AlloIcon(
                    AlloGlyph.check,
                    size: 18,
                    color: AlloColors.verdigris,
                  ),
              ],
            ),
            const SizedBox(height: AlloSpace.xs),
            Text(
              listening
                  ? 'Vos appels entrants arrivent en temps réel.'
                  : 'Connexion au service d’appels…',
              style: AlloText.caption.copyWith(
                color: listening ? AlloColors.verdigris : AlloColors.mist,
              ),
            ),
            if (listening && online.isEmpty) ...[
              const SizedBox(height: AlloSpace.xs),
              Text(
                'Aucun contact en ligne pour le moment.',
                style: AlloText.caption.copyWith(color: AlloColors.mist),
              ),
            ],
            if (listening)
              for (final contact in online.take(4))
                _PeerRow(
                  contact: contact,
                  onPressed: () => unawaited(_appeler(context, ref, contact)),
                ),
            const SizedBox(height: AlloSpace.md),
            const Divider(),
          ],
        );
      },
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow({required this.contact, required this.onPressed});

  final Contact contact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      semanticLabel: 'Appeler ${contact.displayName}',
      haptic: HapticKind.selection,
      minSize: 48,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AlloSpace.sm),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AlloColors.verdigris,
              ),
            ),
            const SizedBox(width: AlloSpace.sm),
            Expanded(child: Text(contact.displayName, style: AlloText.title)),
            Text(
              'Appeler',
              style: AlloText.label.copyWith(color: AlloColors.amber),
            ),
          ],
        ),
      ),
    );
  }
}
