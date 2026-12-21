import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/livekit_call_service.dart';
import 'package:allo/core/services/device_voice_profile_service.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';

/// Les trois implémentations simulées se remplacent ici (et seulement ici)
/// par les vraies, une à une. Les tests les remplacent par `overrideWithValue`.

/// Enregistrement réel du micro.
///
/// On enregistre pour de vrai afin que l'aperçu puisse être écouté : auparavant
/// l'échantillon était fictif et l'aperçu se jouait sans aucun son.
/// Le micro peut être simulé en démo avec `--dart-define=ALLO_MIC=denied`.
final voiceProfileServiceProvider = Provider<VoiceProfileService>((ref) {
  final simule = AlloConfig.demoMicPermission == 'denied';
  final VoiceProfileService service = simule
      ? MockVoiceProfileService(
          permission: MicPermission.denied,
          initialStatus: AlloConfig.skipOnboarding
              ? VoiceProfileStatus.ready
              : VoiceProfileStatus.none,
        )
      : DeviceVoiceProfileService(
          initialStatus: AlloConfig.skipOnboarding
              ? VoiceProfileStatus.ready
              : VoiceProfileStatus.none,
        );
  ref.onDispose(service.dispose);
  return service;
});

/// Aperçu : joue le fichier réellement enregistré, avec son et à sa vraie durée.
final voicePreviewServiceProvider = Provider<VoicePreviewService>((ref) {
  final service = DeviceVoicePreviewService();
  ref.onDispose(service.dispose);
  return service;
});

final callServiceProvider = Provider<CallService>((ref) {
  // Appel réel seulement si le relais et un jeton sont fournis à la compilation.
  final CallService service;
  if (AlloConfig.canMakeRealCalls) {
    service = LiveKitCallService(
      tokenProvider: BackendCallTokenProvider(
        baseUrl: AlloConfig.apiBaseUrl,
        authToken: () async => AlloConfig.debugAuthToken,
      ).call,
    );
  } else {
    service = MockCallService();
  }
  ref.onDispose(service.dispose);
  return service;
});

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final NotificationService service = AlloConfig.useFirebase
      ? FcmNotificationService()
      : DemoNotificationService();
  ref.onDispose(service.dispose);
  return service;
});

/// Statut du profil vocal connu de l'application.
class VoiceProfileStatusNotifier extends Notifier<VoiceProfileStatus> {
  @override
  VoiceProfileStatus build() => AlloConfig.skipOnboarding
      ? VoiceProfileStatus.ready
      : VoiceProfileStatus.none;

  void set(VoiceProfileStatus status) => state = status;
}

final voiceProfileStatusProvider =
    NotifierProvider<VoiceProfileStatusNotifier, VoiceProfileStatus>(
  VoiceProfileStatusNotifier.new,
);
