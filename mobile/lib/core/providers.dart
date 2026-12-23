import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/voice_models.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/core/services/audio_player_service.dart';
import 'package:allo/core/services/call_identity_store.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/livekit_call_service.dart';
import 'package:allo/core/services/ringtone_service.dart';
import 'package:allo/core/services/signaling_client.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/presence_service.dart';
import 'package:allo/core/services/supabase_service.dart';
import 'package:allo/core/services/voice_preview_service.dart';
import 'package:allo/core/services/voice_profile_service.dart';
import 'package:allo/core/services/voice_recorder_service.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/data/demo/demo_social_data.dart';

/// Tous les services de l'application se branchent ICI, et seulement ici :
/// les écrans et les contrôleurs ne construisent jamais un service eux-mêmes.
/// Mode démonstration ou mode réel : `AlloConfig.isDemo`.

// ═══ Social & Chat (Membre 4) ═══════════════════════════════════════════════

/// Service Supabase : null en démonstration, fourni par `main()` en mode réel.
final supabaseServiceProvider = Provider<SupabaseService?>((ref) => null);

/// Le service Supabase, ou une erreur claire s'il n'est pas initialisé.
SupabaseService requireSupabase(Ref ref) {
  final service = ref.watch(supabaseServiceProvider);
  if (service == null) {
    throw StateError(
      'Supabase n’est pas initialisé : lancez l’application avec SUPABASE_URL '
      'et SUPABASE_ANON_KEY (voir README), ou en mode démonstration.',
    );
  }
  return service;
}

final apiClientProvider = Provider<ApiClient>((ref) {
  final supabase = ref.watch(supabaseServiceProvider);
  final client = ApiClient(
    baseUrl: AlloConfig.apiBaseUrl,
    accessToken: () async => supabase?.accessToken,
  );
  ref.onDispose(client.dispose);
  return client;
});

/// Faux backend en mémoire (démonstration uniquement).
final demoBackendProvider = Provider<DemoBackend>((ref) {
  final backend = DemoBackend(
    isOnline: (id) =>
        ref.read(presenceServiceProvider).current[id]?.isOnline ?? false,
  );
  ref.onDispose(backend.dispose);
  return backend;
});

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final AudioPlayerService service;
  if (AlloConfig.isDemo) {
    service = SimulatedAudioPlayerService();
  } else {
    final supabase = requireSupabase(ref);
    service = JustAudioPlayerService(
      resolveUrl: (path) => supabase.signedUrl(
        SupabaseSchema.voiceBucket,
        path,
        AlloConfig.signedUrlSeconds,
      ),
    );
  }
  ref.onDispose(service.dispose);
  return service;
});

final voiceRecorderServiceProvider = Provider<VoiceRecorderService>((ref) {
  final VoiceRecorderService service = AlloConfig.isDemo
      ? SimulatedVoiceRecorderService()
      : RecordVoiceRecorderService();
  ref.onDispose(service.dispose);
  return service;
});

final presenceServiceProvider = Provider<PresenceService>((ref) {
  final PresenceService service = AlloConfig.isDemo
      ? DemoPresenceService(
          initial: DemoSocialData.initialPresence(DateTime.now()),
          flips: DemoSocialData.flips,
        )
      : SupabasePresenceService(requireSupabase(ref).client);
  ref.onDispose(service.dispose);
  return service;
});

// ═══ Voix & Appels (Membre 5) ═══════════════════════════════════════════════
// Les trois implémentations simulées se remplacent ici par les vraies, une à
// une. Les tests les remplacent par `overrideWithValue`.

final voiceProfileServiceProvider = Provider<VoiceProfileService>((ref) {
  final VoiceProfileService service = AlloConfig.demoMicPermission == 'denied'
      ? MockVoiceProfileService(
          permission: MicPermission.denied,
          initialStatus: AlloConfig.skipOnboarding
              ? VoiceProfileStatus.ready
              : VoiceProfileStatus.none,
        )
      : MicrophoneVoiceProfileService();
  ref.onDispose(service.dispose);
  return service;
});

final voicePreviewServiceProvider = Provider<VoicePreviewService>((ref) {
  final VoicePreviewService service = AlloConfig.demoMicPermission == 'denied'
      ? MockVoicePreviewService()
      : JustAudioVoicePreviewService();
  ref.onDispose(service.dispose);
  return service;
});

/// Identite d'appel de l'appareil (nom, langue, profil vocal clone).
final callIdentityStoreProvider = Provider<CallIdentityStore>((ref) {
  return CallIdentityStore();
});

/// Signalisation d'appel (backend), active des que `ALLO_API_URL` est fourni.
final signalingProvider = Provider<SignalingClient?>((ref) {
  if (AlloConfig.apiUrl.trim().isEmpty) return null;
  final client = SignalingClient(baseUrl: AlloConfig.apiUrl);
  ref.onDispose(client.dispose);
  return client;
});

/// Sonnerie d'appel entrant.
final ringtoneProvider = Provider<RingtonePlayer>((ref) {
  final player = RingtonePlayer();
  ref.onDispose(player.dispose);
  return player;
});

/// Appel reel des qu'un service d'appel ou un jeton LiveKit est configure ;
/// sinon l'application reste en demonstration.
final callServiceProvider = Provider<CallService>((ref) {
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

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final NotificationService service = AlloConfig.useFirebase
      ? FcmNotificationService()
      : DemoNotificationService();
  ref.onDispose(service.dispose);
  return service;
});

/// Statut du profil vocal connu de l'application. Le module Social le
/// synchronise avec le profil de l'utilisateur ; le parcours vocal du Membre 5
/// le met à jour quand il aboutit.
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
