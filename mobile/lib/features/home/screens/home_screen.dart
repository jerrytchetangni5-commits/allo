import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/data/demo/demo_data.dart';
import 'package:allo/shared/animations/pressable.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';
import 'package:allo/shared/widgets/allo_button.dart';
import 'package:allo/features/home/widgets/network_calls_panel.dart';
import 'package:allo/shared/widgets/allo_icon.dart';

/// Accueil de démonstration : état du profil vocal et déclenchement d'appels
/// entrants simulés, qui suivent le même chemin qu'une notification push.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(voiceProfileStatusProvider);
    final notifications = ref.watch(notificationServiceProvider);
    final ready = status == VoiceProfileStatus.ready;

    return Scaffold(
      body: AlloBackdrop(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AlloSpace.gutter,
              AlloSpace.xl,
              AlloSpace.gutter,
              AlloSpace.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text('Allo', style: AlloText.hero),
                ),
                const SizedBox(height: AlloSpace.sm),
                Text(
                  'Vos appels, dans votre langue et dans votre voix.',
                  style: AlloText.bodyLarge.copyWith(color: AlloColors.stone),
                ),
                const SizedBox(height: AlloSpace.huge),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Profil vocal',
                            style: AlloText.label.copyWith(color: AlloColors.mist),
                          ),
                          const SizedBox(height: AlloSpace.xs),
                          Row(
                            children: [
                              if (ready) ...[
                                const AlloIcon(
                                  AlloGlyph.check,
                                  size: 20,
                                  color: AlloColors.verdigris,
                                ),
                                const SizedBox(width: AlloSpace.sm),
                              ],
                              Flexible(
                                child: Text(
                                  ready ? 'Prêt' : 'À créer',
                                  style: AlloText.title.copyWith(
                                    color: ready
                                        ? AlloColors.verdigris
                                        : AlloColors.bone,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    AlloButton(
                      label: ready ? 'Refaire' : 'Créer',
                      variant: AlloButtonVariant.outline,
                      expand: false,
                      semanticLabel: ready
                          ? 'Refaire mon profil vocal'
                          : 'Créer mon profil vocal',
                      onPressed: () => context.go(AlloRoutes.onboarding),
                    ),
                  ],
                ),
                if (AlloConfig.networkCalls) ...[
                  const SizedBox(height: AlloSpace.xl),
                  const Divider(),
                  const SizedBox(height: AlloSpace.xl),
                  const NetworkCallsPanel(),
                ],
                if (AlloConfig.realCalls) ...[
                  const SizedBox(height: AlloSpace.xl),
                  const Divider(),
                  const SizedBox(height: AlloSpace.xl),
                  Text('Appel réel (LiveKit)', style: AlloText.heading),
                  const SizedBox(height: AlloSpace.xs),
                  Text(
                    'Salle ${AlloConfig.livekitRoom.isEmpty ? '(sans nom)' : AlloConfig.livekitRoom} '
                    'sur ${AlloConfig.livekitUrl}. L’appel arrive comme une '
                    'notification : répondez pour entrer dans la salle.',
                    style: AlloText.body.copyWith(color: AlloColors.stone),
                  ),
                  const SizedBox(height: AlloSpace.md),
                  AlloButton(
                    label: 'Recevoir l’appel de test',
                    variant: AlloButtonVariant.outline,
                    glyph: AlloGlyph.speaker,
                    onPressed: () => _startTestCall(ref),
                  ),
                ],
                const SizedBox(height: AlloSpace.xl),
                Text(
                  AlloConfig.realCalls
                      ? 'Autres appelants de démonstration'
                      : 'Simuler un appel entrant',
                  style: AlloText.heading,
                ),
                const SizedBox(height: AlloSpace.xs),
                Text(
                  'L’appel suit le même chemin qu’une notification push.',
                  style: AlloText.body.copyWith(color: AlloColors.stone),
                ),
                const SizedBox(height: AlloSpace.md),
                if (notifications.supportsSimulation)
                  ...[
                    for (final call in DemoData.callers)
                      _CallerRow(
                        call: call,
                        onPressed: () => notifications.simulatePush(call),
                      ),
                  ]
                else
                  Text(
                    'Les appels arrivent par notification (Firebase actif).',
                    style: AlloText.body.copyWith(color: AlloColors.stone),
                  ),
                const SizedBox(height: AlloSpace.xl),
                Text(
                  'Mode démonstration : ${DemoData.userName}, l’appelant, '
                  'la voix et les niveaux audio sont fictifs.',
                  style: AlloText.caption.copyWith(color: AlloColors.mist),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Raccourci de développement : fait entrer un appel réel dans l'app, avec le
/// jeton LiveKit fourni à la compilation. Actif seulement si
/// `ALLO_LIVEKIT_URL` et `ALLO_LIVEKIT_TOKEN` sont définis.
void _startTestCall(WidgetRef ref) {
  final service = ref.read(callServiceProvider);
  final call = IncomingCall(
    id: AlloConfig.livekitRoom.isEmpty ? 'dev-room' : AlloConfig.livekitRoom,
    caller: CallParty(
      id: 'dev-peer',
      name: AlloConfig.testPeerName,
      subtitle: 'Interlocuteur de test',
      language: Language.es,
    ),
    targetLanguage: Language.fr,
  );
  unawaited(service.handleIncomingEvent(call));
}

class _CallerRow extends StatelessWidget {
  const _CallerRow({required this.call, required this.onPressed});

  final IncomingCall call;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final caller = call.caller;
    return Column(
      children: [
        Pressable(
          onPressed: onPressed,
          semanticLabel:
              'Simuler un appel de ${caller.name}, ${caller.language.frenchName}',
          haptic: HapticKind.selection,
          minSize: 64,
          focusRadius: AlloRadius.sm,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AlloSpace.md),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(caller.name, style: AlloText.title),
                      const SizedBox(height: AlloSpace.xxs),
                      Text(
                        '${caller.subtitle}, parle ${caller.language.frenchName}',
                        style: AlloText.body.copyWith(color: AlloColors.stone),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AlloSpace.md),
                Text(
                  call.translationReady ? 'Traduit' : 'Audio seul',
                  style: AlloText.label.copyWith(
                    color: call.translationReady
                        ? AlloColors.amber
                        : AlloColors.mist,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(),
      ],
    );
  }
}
