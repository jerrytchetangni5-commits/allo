import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/features/contacts/screens/contacts_screen.dart';
import 'package:allo/features/conversation/providers/conversation_controller.dart';
import 'package:allo/features/conversation/providers/voice_playback_controller.dart';
import 'package:allo/features/conversation/widgets/composer_bar.dart';
import 'package:allo/features/conversation/widgets/conversation_header.dart';
import 'package:allo/features/conversation/widgets/message_list.dart';
import 'package:allo/features/settings/providers/profile_providers.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/allo_icon.dart';
import 'package:allo/shared/widgets/async_states.dart';

/// Conversation individuelle : en-tête (présence, paire de langues, appel),
/// messages en temps réel, notes vocales traduites et zone de composition.
class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  late final VoicePlaybackController _playback;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(voicePlaybackProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(conversationControllerProvider.notifier)
          .open(widget.conversationId);
    });
  }

  @override
  void dispose() {
    // Quitter la conversation arrête la lecture en cours.
    _playback.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationControllerProvider);
    final controller = ref.read(conversationControllerProvider.notifier);
    final profile = ref.watch(profileProvider).value;
    final conversation = state.conversation;

    final Widget body;
    if (state.messages.isLoading) {
      body = const LoadingState(label: 'Chargement des messages…');
    } else if (state.messages.hasError) {
      body = ErrorState(
        title: 'Conversation indisponible',
        failure: state.messages.failure!,
        onRetry: controller.reload,
      );
    } else if (conversation == null || profile == null) {
      body = const LoadingState(label: 'Chargement…');
    } else if (state.items.isEmpty) {
      body = EmptyState(
        title: 'Dites bonjour',
        body: 'Écrivez ou enregistrez une note vocale : '
            '${conversation.contact.displayName} la lira ou l’entendra dans '
            'sa langue.',
      );
    } else {
      body = MessageList(
        messages: state.items,
        myUserId: profile.id,
        myName: profile.displayName,
        myImageUrl: profile.avatarUrl,
        contact: conversation.contact,
        onRetry: controller.retry,
      );
    }

    return Scaffold(
      body: AlloBackdrop(
        glowAlignment: const Alignment(0, -1.2),
        intensity: 0.05,
        child: SafeArea(
          child: Column(
            children: [
              if (conversation != null && profile != null)
                ConversationHeader(
                  contact: conversation.contact,
                  myLanguage: profile.language,
                  onBack: () => context.pop(),
                  onCall: () => callContact(
                    context,
                    ref,
                    conversation.contact,
                    origin: CallOrigin.conversation,
                    conversationId: conversation.id,
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pressable(
                    onPressed: () => context.pop(),
                    semanticLabel: 'Retour aux conversations',
                    child: const Padding(
                      padding: EdgeInsets.all(AlloSpace.md),
                      child: AlloIcon(AlloGlyph.back, size: 22),
                    ),
                  ),
                ),
              const Divider(),
              if (AlloConfig.isDemo)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AlloSpace.lg,
                    vertical: AlloSpace.xs,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Démonstration : écrivez « #echec » pour simuler un échec d’envoi.',
                      style: AlloText.caption.copyWith(color: AlloColors.mist),
                    ),
                  ),
                ),
              Expanded(child: body),
              ComposerBar(enabled: state.messages.hasData && conversation != null),
            ],
          ),
        ),
      ),
    );
  }
}
