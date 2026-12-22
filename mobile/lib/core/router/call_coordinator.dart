import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/router/app_router.dart';
import 'package:allo/core/services/call_service.dart';
import 'package:allo/core/services/notification_service.dart';
import 'package:allo/core/services/ringtone_service.dart';

/// Relie les notifications, le service d'appel et la navigation :
/// notification → appel entrant → écran d'appel → retour à l'accueil.
/// Les widgets ne naviguent jamais eux-mêmes pour les appels.
class CallCoordinator {
  CallCoordinator({
    required this.router,
    required this.calls,
    required this.notifications,
    required this.ringtone,
  });

  final GoRouter router;
  final CallService calls;
  final NotificationService notifications;
  final RingtonePlayer ringtone;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  CallPhase _lastPhase = CallPhase.idle;

  void start() {
    // On s'abonne avant d'initialiser : un appel qui a lancé l'application
    // (getInitialMessage) ne doit pas être perdu.
    _subscriptions
      ..add(notifications.incomingCallEvents.listen(calls.handleIncomingEvent))
      ..add(calls.snapshots.listen(_onSnapshot));
    unawaited(_initializeNotifications());
  }

  Future<void> _initializeNotifications() async {
    try {
      await notifications.initialize();
    } catch (error) {
      debugPrint('Allo : notifications indisponibles ($error).');
    }
  }

  void _onSnapshot(CallSnapshot snapshot) {
    // La sonnerie suit la phase, pas la navigation : elle démarre dès qu'un
    // appel entrant arrive et s'arrête dès qu'on répond, refuse ou raccroche.
    if (snapshot.phase == CallPhase.ringing) {
      unawaited(ringtone.start());
    } else {
      unawaited(ringtone.stop());
    }

    final previous = _lastPhase;
    _lastPhase = snapshot.phase;
    if (snapshot.phase == previous) return;
    switch (snapshot.phase) {
      case CallPhase.ringing:
        router.go(AlloRoutes.incoming);
      case CallPhase.connecting:
        router.go(AlloRoutes.call);
      case CallPhase.connected:
      case CallPhase.reconnecting:
        break;
      case CallPhase.ended:
        router.go(AlloRoutes.home);
      case CallPhase.idle:
        if (previous == CallPhase.ringing) router.go(AlloRoutes.home);
    }
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
  }
}

final callCoordinatorProvider = Provider<CallCoordinator>((ref) {
  final coordinator = CallCoordinator(
    router: ref.read(routerProvider),
    calls: ref.read(callServiceProvider),
    notifications: ref.read(notificationServiceProvider),
    ringtone: ref.read(ringtoneProvider),
  )..start();
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
