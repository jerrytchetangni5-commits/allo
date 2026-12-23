/// ════════════════════════════════════════════════════════════════════════════
///  HYPOTHÈSES À CONFIRMER — schéma Supabase et contrat du relais FastAPI
/// ════════════════════════════════════════════════════════════════════════════
///
/// Le cahier des charges ne détaille ni le schéma PostgreSQL, ni les buckets
/// Storage, ni le corps de la requête vocale. Tout ce qui est ci-dessous est
/// une HYPOTHÈSE de travail, centralisée ici pour être corrigée en un seul
/// endroit (et nulle part ailleurs dans le code) :
///
///  * schéma, colonnes et règles RLS      → à confirmer avec le Membre 3 ;
///  * champs multipart, réponse, suivi    → à confirmer avec les Membres 1 et 2 ;
///  * historique des appels               → à coordonner avec le Membre 2
///    (aucune route n'est inventée : voir UnconfiguredCallHistoryRepository).
///
/// Mode démonstration : ces constantes ne sont jamais utilisées.
abstract final class SupabaseSchema {
  // --- profiles (une ligne par utilisateur, id = auth.users.id) -------------
  static const String profilesTable = 'profiles';
  static const String profileId = 'id';
  static const String profileDisplayName = 'display_name';
  static const String profileUsername = 'username';
  static const String profileEmail = 'email';
  static const String profilePhone = 'phone';
  static const String profileLanguage = 'language'; // 'fr' | 'en' | 'es'
  static const String profileAvatarUrl = 'avatar_url';

  /// 'none' | 'processing' | 'ready'
  static const String profileVoiceStatus = 'voice_status';
  static const String profileVoiceProfileId = 'voice_profile_id';
  static const String profileVoiceOnboardingRequired =
      'voice_onboarding_required';

  // --- contacts (owner_id possède contact_id) -------------------------------
  static const String contactsTable = 'contacts';
  static const String contactOwnerId = 'owner_id';
  static const String contactUserId = 'contact_id';

  // --- conversations (individuelles : user_a et user_b) ---------------------
  static const String conversationsTable = 'conversations';
  static const String conversationId = 'id';
  static const String conversationUserA = 'user_a';
  static const String conversationUserB = 'user_b';
  static const String conversationUpdatedAt = 'updated_at';

  // --- messages (texte et vocal) --------------------------------------------
  static const String messagesTable = 'messages';
  static const String messageId = 'id';
  static const String messageConversationId = 'conversation_id';
  static const String messageSenderId = 'sender_id';
  static const String messageCreatedAt = 'created_at';
  static const String messageDeliveredAt = 'delivered_at';
  static const String messageReadAt = 'read_at';
  static const String messageClientId = 'client_id';

  /// 'text' | 'voice'
  static const String messageKind = 'kind';
  static const String messageBody = 'body';
  static const String messageLanguage = 'language';
  static const String messageTranslatedBody = 'translated_body';
  static const String messageTranslatedLanguage = 'translated_language';

  /// Étape de traitement : 'processing' | 'transcribing' | 'translating' |
  /// 'synthesizing' | 'available' | 'failed'
  static const String voiceStage = 'voice_stage';
  static const String voiceFailureReason = 'voice_failure_reason';
  static const String voiceDurationMs = 'voice_duration_ms';
  static const String voiceTranslatedDurationMs = 'voice_translated_duration_ms';
  static const String voiceOriginalPath = 'voice_original_path';
  static const String voiceTranslatedPath = 'voice_translated_path';

  /// Pics de la forme d'onde (liste JSON de nombres 0..1), si le backend les fournit.
  static const String voicePeaks = 'voice_peaks';
  static const String voiceTranscript = 'voice_transcript';
  static const String voiceTranslatedTranscript = 'voice_translated_transcript';

  // --- Storage (bucket PRIVÉ : uniquement des URL signées, jamais publiques) -
  static const String voiceBucket = 'voice-notes';

  // --- Realtime Presence -----------------------------------------------------
  static const String presenceChannel = 'allo-presence';
  static const String presenceUserKey = 'user_id';
}

/// Contrat du relais FastAPI pour les fonctions vocales.
abstract final class VoiceRelayContract {
  // CONFIRMÉS par le cahier des charges :
  static const String sendVoicePath = '/api/messages/voice';
  static String deleteVoicePath(String id) =>
      '/api/voice/${Uri.encodeComponent(id)}';

  // À CONFIRMER avec les Membres 1 et 2 :
  static const String fieldAudio = 'audio';
  static const String fieldConversationId = 'conversation_id';
  static const String fieldClientId = 'client_id';
  static const String fieldSenderLanguage = 'sender_language';
  static const String fieldRecipientLanguage = 'recipient_language';
  static const String fieldDurationMs = 'duration_ms';

  /// Type MIME du fichier envoyé (AAC dans un conteneur MP4, d'après le
  /// réglage d'enregistrement). À aligner sur ce que Deepgram accepte côté relais.
  static const String audioMimeType = 'audio/mp4';

  /// Lecture prudente de l'identifiant renvoyé, si le relais en renvoie un.
  static String? parseServerMessageId(Map<String, dynamic>? json) {
    final value = json?['message_id'] ?? json?['id'];
    return value?.toString();
  }
}
