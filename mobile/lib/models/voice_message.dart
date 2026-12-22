class VoiceMessage {
  const VoiceMessage({
    required this.id,
    required this.messageId,
    this.audioOriginalUrl,
    this.audioTraduitUrl,
    this.transcription,
    this.traduction,
    this.langueOriginale,
    this.langueDestination,
    required this.statut,
    this.createdAt,
  });

  final String id;
  final String messageId;
  final String? audioOriginalUrl;
  final String? audioTraduitUrl;
  final String? transcription;
  final String? traduction;
  final String? langueOriginale;
  final String? langueDestination;
  final String statut;
  final DateTime? createdAt;

  factory VoiceMessage.fromMap(Map<String, dynamic> map) {
    return VoiceMessage(
      id: map['id'] as String,
      messageId: map['message_id'] as String,
      audioOriginalUrl: map['audio_original_url'] as String?,
      audioTraduitUrl: map['audio_traduit_url'] as String?,
      transcription: map['transcription'] as String?,
      traduction: map['traduction'] as String?,
      langueOriginale: map['langue_originale'] as String?,
      langueDestination: map['langue_destination'] as String?,
      statut: (map['statut'] ?? 'en_attente') as String,
      createdAt: map['created_at'] == null
          ? null
          : DateTime.tryParse(map['created_at'] as String),
    );
  }

  bool get isReady => statut == 'termine';
  bool get hasError => statut == 'erreur';
}
