import 'package:flutter/foundation.dart';

import 'package:allo/core/models/call_models.dart';
import 'package:allo/core/models/language.dart';

/// D'où part l'appel : sert à l'historique et aux statistiques, pas à la logique.
enum CallOrigin { contacts, conversation, history }

/// D'où l'on ouvre le parcours vocal partagé.
enum VoiceOnboardingOrigin { afterSignUp, settings }

/// Tout ce que le module Voix & Appels (Membre 5) doit savoir pour lancer
/// un appel sortant.
@immutable
class CallRequest {
  const CallRequest({
    required this.currentUserId,
    required this.contactId,
    required this.contactName,
    required this.contactLanguage,
    required this.myLanguage,
    required this.origin,
    this.contactSubtitle = '',
    this.conversationId,
  });

  final String currentUserId;
  final String contactId;
  final String contactName;
  final Language contactLanguage;

  /// Langue principale de l'utilisateur : celle dans laquelle il entendra l'appel.
  final Language myLanguage;
  final CallOrigin origin;
  final String contactSubtitle;
  final String? conversationId;
}

/// CONTRAT DE NAVIGATION entre Social & Chat (Membre 4) et Voix & Appels
/// (Membre 5). Le module social ne connaît ni les écrans d'appel ni les
/// services vocaux : il n'appelle que cette interface. Le module vocal reste
/// seul propriétaire de ses écrans et de ses services.
abstract interface class VoiceModuleNavigator {
  /// Lance un appel sortant (depuis les contacts, une conversation ou l'historique).
  Future<void> startCall(CallRequest request);

  /// Ouvre le parcours vocal partagé (déclaration de majorité, consentement,
  /// enregistrement, aperçu).
  void openVoiceOnboarding(VoiceOnboardingOrigin origin);

  /// Ouvre la gestion du profil vocal (refaire l'enregistrement).
  void openVoiceProfileManagement();

  /// Ouvre l'écran d'appel entrant lorsqu'un événement le nécessite.
  Future<void> showIncomingCall(IncomingCall call);
}
