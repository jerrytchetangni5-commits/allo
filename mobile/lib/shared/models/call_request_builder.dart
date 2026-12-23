import 'package:allo/core/navigation/voice_module_contract.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/user_profile.dart';

/// Construit la demande d'appel transmise au module Voix & Appels : tout ce
/// dont il a besoin (qui appelle, qui est appelé, langues, contexte).
CallRequest buildCallRequest({
  required UserProfile me,
  required Contact contact,
  required CallOrigin origin,
  String? conversationId,
}) {
  final username = contact.username;
  return CallRequest(
    currentUserId: me.id,
    contactId: contact.id,
    contactName: contact.displayName,
    contactLanguage: contact.language,
    myLanguage: me.language,
    origin: origin,
    contactSubtitle: username == null ? '' : '@$username',
    conversationId: conversationId,
  );
}
