/// Schéma réel Supabase (`backend/supabase/01_schema.sql` et
/// `02_securite_realtime_storage.sql`). Toute requête du mobile passe par ces
/// constantes : aucune colonne inventée.
///
/// Mode démonstration : ces constantes ne sont jamais utilisées.
abstract final class SupabaseSchema {
  // --- profiles (une ligne par utilisateur, id = auth.users.id) -------------
  static const String profilesTable = 'profiles';
  static const String profileId = 'id';
  static const String profileUsername = 'username';
  static const String profileNom = 'nom';
  static const String profilePrenom = 'prenom';
  static const String profilePhone = 'telephone';
  static const String profileLanguage = 'langue'; // 'fr' | 'en' | 'es'
  static const String profileAvatarUrl = 'avatar_url';
  static const String profileStatut = 'statut';
  static const String profileCreatedAt = 'created_at';

  // --- contacts --------------------------------------------------------------
  // Une ligne par lien : user_id possède contact_user_id.
  static const String contactsTable = 'contacts';
  static const String contactId = 'id';
  static const String contactOwnerId = 'user_id';
  static const String contactUserId = 'contact_user_id';
  static const String contactStatut = 'statut'; // en_attente | accepte | bloque
  static const String contactStatusAccepted = 'accepte';
  static const String contactCreatedAt = 'created_at';

  // --- conversations (individuelles : deux membres via conversation_members) -
  static const String conversationsTable = 'conversations';
  static const String conversationId = 'id';
  static const String conversationCreatedBy = 'created_by';
  static const String conversationCreatedAt = 'created_at';

  // --- conversation_members --------------------------------------------------
  static const String conversationMembersTable = 'conversation_members';
  static const String memberId = 'id';
  static const String memberConversationId = 'conversation_id';
  static const String memberUserId = 'user_id';
  static const String memberJoinedAt = 'joined_at';

  // --- messages (texte et vocal) --------------------------------------------
  static const String messagesTable = 'messages';
  static const String messageId = 'id';
  static const String messageConversationId = 'conversation_id';
  static const String messageSenderId = 'sender_id';
  static const String messageContenu = 'contenu';
  static const String messageLanguage = 'langue_originale';
  static const String messageCreatedAt = 'created_at';

  // --- voice_messages (jointure 1–1 avec messages) ---------------------------
  static const String voiceMessagesTable = 'voice_messages';
  static const String voiceMessageId = 'id';
  static const String voiceMessageMessageId = 'message_id';
  static const String voiceOriginalUrl = 'audio_original_url';
  static const String voiceTranslatedUrl = 'audio_traduit_url';
  static const String voiceTranscription = 'transcription';
  static const String voiceTraduction = 'traduction';
  static const String voiceLangueOriginale = 'langue_originale';
  static const String voiceLangueDestination = 'langue_destination';
  static const String voiceStatut = 'statut';
  static const String voiceCreatedAt = 'created_at';

  /// Valeurs EXACTES du CHECK `statut_audio_valide`.
  static const String voiceStatusPending = 'en_attente';
  static const String voiceStatusProcessing = 'en_traitement';
  static const String voiceStatusDone = 'termine';
  static const String voiceStatusError = 'erreur';

  // --- voice_profiles (profil vocal cloné, un par utilisateur) ---------------
  static const String voiceProfilesTable = 'voice_profiles';
  static const String voiceProfileId = 'id';
  static const String voiceProfileUserId = 'user_id';
  static const String voiceProfileRemoteId = 'voicestudio_profile_id';
  static const String voiceProfileLangue = 'langue';
  static const String voiceProfileConsentement = 'consentement';
  static const String voiceProfileConsentementDate = 'consentement_date';
  static const String voiceProfileCreatedAt = 'created_at';

  // --- calls -----------------------------------------------------------------
  static const String callsTable = 'calls';
  static const String callId = 'id';
  static const String callCallerId = 'caller_id';
  static const String callReceiverId = 'receiver_id';
  static const String callRoomName = 'room_name';
  static const String callStatut = 'statut';
  static const String callDateDebut = 'date_debut';
  static const String callDateFin = 'date_fin';
  static const String callDuree = 'duree';
  static const String callCreatedAt = 'created_at';
  static const String callTranslationRequested = 'translation_requested';
  static const String callTranslationEnabled = 'translation_enabled';
  static const String callTranslationUnavailableReason =
      'translation_unavailable_reason';
  static const String callCallerLanguage = 'caller_language';
  static const String callCalleeLanguage = 'callee_language';
  static const String callEndReason = 'end_reason';

  /// Valeurs EXACTES du CHECK `statut_appel_valide`.
  static const String callStatusPending = 'en_attente';
  static const String callStatusActive = 'en_cours';
  static const String callStatusEnded = 'termine';
  static const String callStatusMissed = 'manque';
  static const String callStatusDeclined = 'refuse';

  // --- Storage (bucket PRIVÉ : uniquement des URL signées, jamais publiques) -
  static const String voiceBucket = 'voice-notes';

  // --- Realtime Presence -----------------------------------------------------
  static const String presenceChannel = 'allo-presence';
  static const String presenceUserKey = 'user_id';
}

/// Contrat du relais FastAPI pour les fonctions vocales.
abstract final class VoiceRelayContract {
  static const String sendVoicePath = '/api/messages/voice';
  static String deleteVoicePath(String id) =>
      '/api/voice/${Uri.encodeComponent(id)}';

  /// Création réelle du profil vocal (multipart audio + consentement).
  static const String createProfilePath = '/voice/profiles/sample';
  static const String myProfilePath = '/voice/profiles/me';

  static const String fieldAudio = 'audio';
  static const String fieldConversationId = 'conversation_id';
  static const String fieldClientId = 'client_id';
  static const String fieldSenderLanguage = 'sender_language';
  static const String fieldRecipientLanguage = 'recipient_language';
  static const String fieldDurationMs = 'duration_ms';
  static const String fieldLanguage = 'langue';
  static const String fieldName = 'nom';
  static const String fieldText = 'texte';
  static const String fieldConsent = 'consentement';

  /// Type MIME du fichier envoyé (AAC dans un conteneur MP4, d'après le
  /// réglage d'enregistrement). À aligner sur ce que Deepgram accepte côté relais.
  static const String audioMimeType = 'audio/mp4';

  /// Lecture prudente de l'identifiant renvoyé, si le relais en renvoie un.
  static String? parseServerMessageId(Map<String, dynamic>? json) {
    final value = json?['message_id'] ?? json?['id'];
    return value?.toString();
  }

  /// Identifiant du profil vocal renvoyé par le backend.
  static String? parseVoiceProfileId(Map<String, dynamic>? json) {
    final value = json?['voicestudio_profile_id'] ?? json?['id'];
    final text = value?.toString();
    return (text == null || text.isEmpty) ? null : text;
  }
}

/// Contrat des routes contacts et annuaire (`backend/app/routers/contacts.py`).
abstract final class ContactsContract {
  static const String contactsPath = '/api/contacts';
  static const String usersSearchPath = '/api/users/search';
  static String searchPath(String query) =>
      '$usersSearchPath?q=${Uri.encodeQueryComponent(query)}';
  static String acceptPath(String userId) =>
      '$contactsPath/${Uri.encodeComponent(userId)}/accept';
  static String contactPath(String userId) =>
      '$contactsPath/${Uri.encodeComponent(userId)}';
  static const String fieldContactUserId = 'contact_user_id';
}

/// Contrat du backend FastAPI pour les appels (`backend/app/routers/calls.py`).
abstract final class CallsContract {
  static const String callsPath = '/calls';
  static String callPath(String id) =>
      '/calls/${Uri.encodeComponent(id)}';
  static String acceptPath(String id) =>
      '/calls/${Uri.encodeComponent(id)}/accept';
  static String tokenPath(String id) =>
      '/calls/${Uri.encodeComponent(id)}/token';
  static String statusPath(String id) =>
      '/calls/${Uri.encodeComponent(id)}/status';

  static const String fieldReceiverId = 'receiver_id';
  static const String fieldTranslationRequested = 'translation_requested';
  static const String fieldSourceLanguage = 'source_language';
  static const String fieldTargetLanguage = 'target_language';
  static const String fieldStatut = 'statut';
}
