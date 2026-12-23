import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/services/call_service.dart';

/// Implémentation du contrat de navigation avec le module Voix & Appels.
/// Un appel sortant passe par `CallService.placeCall` : c'est ensuite le
/// `CallCoordinator` (module vocal) qui ouvre l'écran d'appel.
class RouterVoiceModuleNavigator implements VoiceModuleNavigator {
  RouterVoiceModuleNavigator({required this.router, required this.calls});

  final GoRouter router;
  final CallService calls;

  @override
  Future<void> startCall(CallRequest request) => calls.placeCall(request);

  @override
  void openVoiceOnboarding(VoiceOnboardingOrigin origin) {
    router.push(AlloRoutes.onboarding);
  }

  /// Le module vocal n'a qu'un seul parcours (onboarding) : il sert aussi à
  /// refaire l'enregistrement du profil vocal.
  @override
  void openVoiceProfileManagement() {
    router.push(AlloRoutes.onboarding);
  }

  @override
  Future<void> showIncomingCall(IncomingCall call) =>
      calls.handleIncomingEvent(call);
}

final voiceModuleNavigatorProvider = Provider<VoiceModuleNavigator>((ref) {
  return RouterVoiceModuleNavigator(
    router: ref.read(routerProvider),
    calls: ref.read(callServiceProvider),
  );
});
