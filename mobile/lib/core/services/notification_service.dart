import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';

/// Transforme la charge utile `data` d'une notification FCM en [IncomingCall].
/// Format attendu (toutes les valeurs sont des chaînes) :
/// `type=incoming_call`, `call_id`, `caller_name`, `caller_language`,
/// et optionnellement `caller_id`, `caller_subtitle`, `target_language`,
/// `translation_ready` (« false » pour l'indiquer indisponible).
IncomingCall? parseIncomingCallPayload(Map<String, dynamic> data) {
  if (data['type'] != 'incoming_call') return null;
  final id = data['call_id']?.toString();
  final name = data['caller_name']?.toString();
  final spoken = Language.fromCode(data['caller_language']?.toString());
  if (id == null || name == null || spoken == null) return null;
  return IncomingCall(
    id: id,
    caller: CallParty(
      id: data['caller_id']?.toString() ?? id,
      name: name,
      subtitle: data['caller_subtitle']?.toString() ?? '',
      language: spoken,
    ),
    targetLanguage:
        Language.fromCode(data['target_language']?.toString()) ?? Language.fr,
    translationReady: data['translation_ready']?.toString() != 'false',
  );
}

/// Réception des notifications et transmission des appels entrants.
///
/// ATTENTION : une notification FCM seule n'affiche pas un écran d'appel plein
/// écran natif. Sur Android, il faut un message de priorité haute et une
/// notification « full-screen intent » ou un `ConnectionService` ; sur iOS,
/// PushKit + CallKit. Ces points d'intégration natifs sont décrits dans le
/// README ; ce service ne fait que normaliser les événements.
abstract class NotificationService {
  bool get isSimulated;

  /// Vrai si [simulatePush] est utilisable (démonstration uniquement).
  bool get supportsSimulation;

  /// Appels entrants extraits des notifications.
  Stream<IncomingCall> get incomingCallEvents;

  Future<void> initialize();
  Future<String?> getToken();

  /// Injecte une fausse notification d'appel (démonstration).
  void simulatePush(IncomingCall call);

  void dispose();
}

/// SERVICE SIMULÉ : aucune notification réelle, aucun Firebase requis.
class DemoNotificationService implements NotificationService {
  final StreamController<IncomingCall> _events =
      StreamController<IncomingCall>.broadcast();

  @override
  bool get isSimulated => true;

  @override
  bool get supportsSimulation => true;

  @override
  Stream<IncomingCall> get incomingCallEvents => _events.stream;

  @override
  Future<void> initialize() async {}

  @override
  Future<String?> getToken() async => null;

  @override
  void simulatePush(IncomingCall call) {
    if (!_events.isClosed) _events.add(call);
  }

  @override
  void dispose() => _events.close();
}

/// Gestionnaire des messages reçus application fermée ou en arrière-plan.
/// Doit être une fonction de premier niveau. C'est ici que se branche
/// l'affichage natif de l'appel (CallKit / ConnectionService).
@pragma('vm:entry-point')
Future<void> alloFirebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  // Point d'intégration natif : déclencher l'écran d'appel du système ici.
}

/// Implémentation FCM réelle (activée par `--dart-define=ALLO_FIREBASE=true`).
/// Non vérifiée sur appareil dans ce dépôt de démonstration.
class FcmNotificationService implements NotificationService {
  final StreamController<IncomingCall> _events =
      StreamController<IncomingCall>.broadcast();
  final List<StreamSubscription<RemoteMessage>> _subscriptions = [];

  @override
  bool get isSimulated => false;

  @override
  bool get supportsSimulation => false;

  @override
  Stream<IncomingCall> get incomingCallEvents => _events.stream;

  @override
  Future<void> initialize() async {
    await Firebase.initializeApp();
    final messaging = FirebaseMessaging.instance;
    FirebaseMessaging.onBackgroundMessage(alloFirebaseBackgroundHandler);
    await messaging.requestPermission();
    _subscriptions
      ..add(FirebaseMessaging.onMessage.listen(_handle))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(_handle));
    final initial = await messaging.getInitialMessage();
    if (initial != null) _handle(initial);
  }

  void _handle(RemoteMessage message) {
    final call = parseIncomingCallPayload(message.data);
    if (call == null) {
      debugPrint('Allo : notification ignorée (charge utile non reconnue).');
      return;
    }
    if (!_events.isClosed) _events.add(call);
  }

  @override
  Future<String?> getToken() => FirebaseMessaging.instance.getToken();

  @override
  void simulatePush(IncomingCall call) {
    throw UnsupportedError('La simulation n\'existe qu\'en mode démonstration.');
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _events.close();
  }
}
