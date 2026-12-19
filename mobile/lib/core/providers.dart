import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';

/// Les trois implémentations simulées se remplacent ici (et seulement ici)
/// par les vraies, une à une. Les tests les remplacent par `overrideWithValue`.

final voiceProfileServiceProvider = Provider<VoiceProfileService>((ref) {
  final service = MockVoiceProfileService(
    permission: AlloConfig.demoMicPermission == 'denied'
        ? MicPermission.denied
        : MicPermission.granted,
    initialStatus: AlloConfig.skipOnboarding
        ? VoiceProfileStatus.ready
        : VoiceProfileStatus.none,
  );
  ref.onDispose(service.dispose);
  return service;
});

final voicePreviewServiceProvider = Provider<VoicePreviewService>((ref) {
  final service = MockVoicePreviewService();
  ref.onDispose(service.dispose);
  return service;
});

final callServiceProvider = Provider<CallService>((ref) {
  final service = MockCallService();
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
