class Message {
  const Message({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.contenu,
    required this.langueOriginale,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String contenu;
  final String langueOriginale;
  final DateTime? createdAt;

  factory Message.fromMap(Map<String, dynamic> map) {
    return Message(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      senderId: map['sender_id'] as String,
      contenu: (map['contenu'] ?? '') as String,
      langueOriginale: (map['langue_originale'] ?? 'fr') as String,
      createdAt: map['created_at'] == null
          ? null
          : DateTime.tryParse(map['created_at'] as String),
    );
  }
}
