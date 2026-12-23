import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/providers.dart';
import 'package:allo/core/services/presence_service.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/shared/models/presence.dart';

/// Présence de tous les utilisateurs connus. Démarre quand une session
/// s'ouvre et s'arrête à la déconnexion.
class PresenceNotifier extends Notifier<Map<String, PresenceInfo>> {
  @override
  Map<String, PresenceInfo> build() {
    final service = ref.watch(presenceServiceProvider);
    final auth = ref.watch(authSessionProvider);
    final subscription = service.changes.listen((map) => state = map);
    ref.onDispose(subscription.cancel);
    if (auth is AuthSignedIn) {
      unawaited(service.start(auth.session.userId));
    } else {
      unawaited(service.stop());
    }
    return service.current;
  }
}

final presenceProvider =
    NotifierProvider<PresenceNotifier, Map<String, PresenceInfo>>(
  PresenceNotifier.new,
);

/// Présence d'un utilisateur. Sans signal du serveur : « inconnu ». En mode
/// réel, un utilisateur absent d'un canal déjà synchronisé est « hors ligne ».
final presenceOfProvider = Provider.family<PresenceInfo, String>((ref, userId) {
  final known = ref.watch(presenceProvider)[userId];
  if (known != null) return known;
  final service = ref.watch(presenceServiceProvider);
  if (service is SupabasePresenceService && service.isSynced) {
    return const PresenceInfo(PresenceState.offline);
  }
  return PresenceInfo.unknown;
});
