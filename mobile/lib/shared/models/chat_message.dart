import 'package:flutter/foundation.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/shared/models/voice_note.dart';

/// État d'acheminement d'un message que j'ai envoyé.
enum MessageDelivery { sending, sent, delivered, read, failed }

/// Message d'une conversation : texte ou note vocale.
@immutable
sealed class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.createdAt,
    required this.delivery,
    this.clientId,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final DateTime createdAt;
  final MessageDelivery delivery;

  /// Identifiant généré par l'application pour rapprocher le message optimiste
  /// de sa version confirmée par le serveur.
  final String? clientId;

  bool isMine(String myUserId) => senderId == myUserId;

  ChatMessage withDelivery(MessageDelivery value);
}

final class TextMessage extends ChatMessage {
  const TextMessage({
    required super.id,
    required super.conversationId,
    required super.senderId,
    required super.createdAt,
    required super.delivery,
    required this.text,
    required this.language,
    this.translatedText,
    this.translatedLanguage,
    super.clientId,
  });

  /// Texte tel qu'écrit par l'expéditeur.
  final String text;
  final Language language;

  /// Traduction dans la langue du lecteur, quand le serveur l'a fournie.
  final String? translatedText;
  final Language? translatedLanguage;

  bool get hasTranslation =>
      translatedText != null && translatedText!.isNotEmpty;

  @override
  TextMessage withDelivery(MessageDelivery value) => TextMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        createdAt: createdAt,
        delivery: value,
        text: text,
        language: language,
        translatedText: translatedText,
        translatedLanguage: translatedLanguage,
        clientId: clientId,
      );
}

final class VoiceMessage extends ChatMessage {
  const VoiceMessage({
    required super.id,
    required super.conversationId,
    required super.senderId,
    required super.createdAt,
    required super.delivery,
    required this.note,
    super.clientId,
  });

  final VoiceNote note;

  @override
  VoiceMessage withDelivery(MessageDelivery value) => VoiceMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        createdAt: createdAt,
        delivery: value,
        note: note,
        clientId: clientId,
      );

  VoiceMessage withNote(VoiceNote value) => VoiceMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        createdAt: createdAt,
        delivery: delivery,
        note: value,
        clientId: clientId,
      );
}
