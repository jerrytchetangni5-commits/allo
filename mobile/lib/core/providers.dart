import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/livekit_call_service.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/ringtone_service.dart';
import 'package:allo/core/services/signaling_client.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';

/// Les trois implémentations simulées se remplacent ici (et seulement ici)
/// par les vraies, une à une. Les tests les remplacent par `overrideWithValue`.

/// Service d'appel du reseau (signalisation + acces LiveKit), actif des que
/// `ALLO_API_URL` est fourni a la compilation.
final signalingProvider = Provider<SignalingClient?>((ref) {
  if (AlloConfig.apiUrl.trim().isEmpty) return null;
  final client = SignalingClient(baseUrl: AlloConfig.apiUrl);
  ref.onDispose(client.dispose);
  return client;
});

final voiceProfileServiceProvider = Provider<VoiceProfileService>((ref) {
  final VoiceProfileService service = AlloConfig.mockAudio
      ? MockVoiceProfileService(
          permission: AlloConfig.demoMicPermission == 'denied'
              ? MicPermission.denied
              : MicPermission.granted,
          initialStatus: AlloConfig.skipOnboarding
              ? VoiceProfileStatus.ready
              : VoiceProfileStatus.none,
        )
      : MicrophoneVoiceProfileService();
  ref.onDispose(service.dispose);
  return service;
});

final voicePreviewServiceProvider = Provider<VoicePreviewService>((ref) {
  final VoicePreviewService service = AlloConfig.mockAudio
      ? MockVoicePreviewService()
      : JustAudioVoicePreviewService();
  ref.onDispose(service.dispose);
  return service;
});

final callServiceProvider = Provider<CallService>((ref) {
  // Appel réel dès qu'un jeton LiveKit est fourni à la compilation ; sinon
  // l'application reste en démonstration (aucun réseau, aucun compte).
  final signaling = ref.watch(signalingProvider);
  final CallService service = (signaling != null || AlloConfig.realCalls)
      ? LiveKitCallService(
          signaling: signaling,
          credentials: AlloConfig.realCalls
              ? CallCredentials(
                  url: AlloConfig.livekitUrl,
                  token: AlloConfig.livekitToken,
                  roomName: AlloConfig.livekitRoom,
                )
              : null,
        )
      : MockCallService();
  ref.onDispose(service.dispose);
  return service;
});

/// Sonnerie d'appel entrant, jouée par le coordinateur d'appels.
final ringtoneProvider = Provider<RingtonePlayer>((ref) {
  final player = RingtonePlayer();
  ref.onDispose(player.dispose);
  return player;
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
