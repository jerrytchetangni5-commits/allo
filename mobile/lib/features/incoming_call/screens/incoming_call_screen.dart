import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/services/ringtone_service.dart';
import 'package:allo/core/theme/app_theme.dart';
import 'package:allo/core/utils/haptics.dart';
import 'package:allo/features/active_call/providers/active_call_controller.dart';
import 'package:allo/features/incoming_call/widgets/caller_details.dart';
import 'package:allo/features/incoming_call/widgets/incoming_actions.dart';
import 'package:allo/shared/animations/motion.dart';
import 'package:allo/shared/animations/reveal.dart';
import 'package:allo/shared/widgets/allo_avatar.dart';
import 'package:allo/shared/widgets/allo_backdrop.dart';

/// Appel entrant : immersif, lisible d'un coup d'œil, actions au pouce.
/// Retour système désactivé : on répond ou on refuse.
class IncomingCallScreen extends ConsumerStatefulWidget {
  const IncomingCallScreen({super.key});

  @override
  ConsumerState<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends ConsumerState<IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entrance =
      AnimationController(vsync: this, duration: AlloMotion.entrance);

  final RingtonePlayer _ringtone = RingtonePlayer();

  @override
  void initState() {
    super.initState();
    AlloHaptics.play(HapticKind.medium);
    // Sans cela, l'écran ne produisait qu'une vibration : aucune sonnerie.
    unawaited(_ringtone.start());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _entrance.value = 1;
    } else if (_entrance.status == AnimationStatus.dismissed) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    unawaited(_ringtone.dispose());
    _entrance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(callControllerProvider);
    final call = snapshot.call;
    if (call == null) return const Scaffold(body: SizedBox.shrink());

    final controller = ref.read(callControllerProvider.notifier);
    final caller = call.caller;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: AlloBackdrop(
          child: SafeArea(
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: AlloSpace.gutter),
              child: Column(
                children: [
                  const SizedBox(height: AlloSpace.xl),
                  Reveal(
                    animation: _entrance,
                    begin: 0,
                    end: 0.35,
                    child: Semantics(
                      liveRegion: true,
                      label: 'Appel entrant de ${caller.name}',
                      child: ExcludeSemantics(
                        child: Text(
                          'Appel entrant',
                          style:
                              AlloText.label.copyWith(color: AlloColors.mist),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints:
                              BoxConstraints(minHeight: box.maxHeight),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Reveal(
                                  animation: _entrance,
                                  begin: 0,
                                  end: 0.5,
                                  child: AlloAvatar(party: caller),
                                ),
                                Reveal(
                                  animation: _entrance,
                                  begin: 0.2,
                                  end: 0.6,
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      caller.name,
                                      textAlign: TextAlign.center,
                                      style: AlloText.display,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AlloSpace.xs),
                                Reveal(
                                  animation: _entrance,
                                  begin: 0.25,
                                  end: 0.65,
                                  child: Text(
                                    caller.subtitle,
                                    textAlign: TextAlign.center,
                                    style: AlloText.bodyLarge
                                        .copyWith(color: AlloColors.stone),
                                  ),
                                ),
                                const SizedBox(height: AlloSpace.xl),
                                Reveal(
                                  animation: _entrance,
                                  begin: 0.35,
                                  end: 0.75,
                                  child: LanguagePair(call: call),
                                ),
                                const SizedBox(height: AlloSpace.lg),
                                Reveal(
                                  animation: _entrance,
                                  begin: 0.4,
                                  end: 0.8,
                                  child: TranslationBadge(
                                    ready: call.translationReady,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Reveal(
                    animation: _entrance,
                    begin: 0.5,
                    end: 1,
                    offset: 0.12,
                    child: IncomingActions(
                      translationReady: call.translationReady,
                      onAcceptTranslated: () =>
                          controller.accept(withTranslation: true),
                      onAcceptOriginal: () =>
                          controller.accept(withTranslation: false),
                      onDecline: controller.decline,
                    ),
                  ),
                  const SizedBox(height: AlloSpace.xl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
