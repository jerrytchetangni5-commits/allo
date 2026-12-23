import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';

/// Conversion d'une ligne `messages` (+ éventuel `voice_messages` embarqué) en
/// [ChatMessage]. Le schéma réel ne stocke ni durée, ni forme d'onde, ni accusé
/// de lecture : ces informations retombent sur des valeurs neutres.
abstract final class MessageDto {
  static VoiceStage parseStage(Object? raw, {required bool hasTranslation}) {
    switch (raw?.toString()) {
      // Valeurs réelles du CHECK `statut_audio_valide`.
      case SupabaseSchema.voiceStatusPending:
      case SupabaseSchema.voiceStatusProcessing:
        return VoiceStage.processing;
      case SupabaseSchema.voiceStatusDone:
        return VoiceStage.available;
      case SupabaseSchema.voiceStatusError:
        return VoiceStage.failed;
      default:
        return hasTranslation ? VoiceStage.available : VoiceStage.processing;
    }
  }

  static DateTime _date(Object? raw) =>
      DateTime.tryParse('${raw ?? ''}')?.toLocal() ?? DateTime.now();

  static String? _text(Object? raw) {
    final value = raw?.toString();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// Ligne `voice_messages` embarquée : objet (relation 1–1) ou liste.
  static Map<String, dynamic>? embeddedVoiceRow(Map<String, dynamic> row) {
    final raw = row[SupabaseSchema.voiceMessagesTable];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      return Map<String, dynamic>.from(raw.first as Map);
    }
    return null;
  }

  /// Chemin Storage exploitable pour `createSignedUrl` à partir de la valeur
  /// stockée (`voice-notes/<uid>/<id>.m4a`, `<uid>/<id>.m4a` ou URL absolue).
  static String? _storagePath(
    String? raw, {
    required String senderId,
    required String messageId,
    required bool translated,
  }) {
    final fallback = translated
        ? '$senderId/$messageId.traduit.m4a'
        : '$senderId/$messageId.m4a';
    var value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    const marker = '/${SupabaseSchema.voiceBucket}/';
    if (value.contains(marker)) {
      value = value.split(marker).last;
    } else {
      final prefix = '${SupabaseSchema.voiceBucket}/';
      if (value.startsWith(prefix)) {
        value = value.substring(prefix.length);
      }
    }
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return fallback;
    }
    value = value.replaceFirst(RegExp(r'^/+'), '');
    return value.isEmpty ? fallback : value;
  }

  static ChatMessage fromRow(Map<String, dynamic> row, {String? clientId}) {
    final id = row[SupabaseSchema.messageId].toString();
    final conversationId =
        row[SupabaseSchema.messageConversationId].toString();
    final senderId = row[SupabaseSchema.messageSenderId].toString();
    final createdAt = _date(row[SupabaseSchema.messageCreatedAt]);
    final voiceRow = embeddedVoiceRow(row);

    if (voiceRow != null) {
      final language = Language.fromCode(
            _text(voiceRow[SupabaseSchema.voiceLangueOriginale]) ??
                _text(row[SupabaseSchema.messageLanguage]),
          ) ??
          Language.fr;
      final translatedLanguage = Language.fromCode(
        _text(voiceRow[SupabaseSchema.voiceLangueDestination]),
      );
      final originalPath = _storagePath(
        _text(voiceRow[SupabaseSchema.voiceOriginalUrl]),
        senderId: senderId,
        messageId: id,
        translated: false,
      );
      final translatedPath = _storagePath(
        _text(voiceRow[SupabaseSchema.voiceTranslatedUrl]),
        senderId: senderId,
        messageId: id,
        translated: true,
      );
      final stage = parseStage(
        voiceRow[SupabaseSchema.voiceStatut],
        hasTranslation: translatedPath != null,
      );
      return VoiceMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        createdAt: createdAt,
        delivery: MessageDelivery.sent,
        clientId: clientId,
        note: VoiceNote(
          originalLanguage: language,
          originalDuration: Duration.zero,
          peaks: const <double>[],
          peaksSimulated: false,
          stage: stage,
          translatedLanguage: translatedLanguage,
          translatedDuration:
              translatedPath == null ? null : Duration.zero,
          originalAudio:
              originalPath == null ? null : AudioRef.remote(originalPath),
          translatedAudio:
              translatedPath == null ? null : AudioRef.remote(translatedPath),
          originalTranscript:
              _text(voiceRow[SupabaseSchema.voiceTranscription]),
          translatedTranscript:
              _text(voiceRow[SupabaseSchema.voiceTraduction]),
        ),
      );
    }

    return TextMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      createdAt: createdAt,
      delivery: MessageDelivery.sent,
      clientId: clientId,
      text: _text(row[SupabaseSchema.messageContenu]) ?? '',
      language:
          Language.fromCode(_text(row[SupabaseSchema.messageLanguage])) ??
              Language.fr,
      translatedText: null,
      translatedLanguage: null,
    );
  }
}
