import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';

/// Conversion d'une ligne `messages` en [ChatMessage]. Hypothèses de schéma :
/// SupabaseSchema (à confirmer avec le Membre 3).
abstract final class MessageDto {
  static VoiceStage parseStage(Object? raw, {required bool hasTranslation}) {
    switch (raw?.toString()) {
      case 'transcribing':
        return VoiceStage.transcribing;
      case 'translating':
        return VoiceStage.translating;
      case 'synthesizing':
        return VoiceStage.synthesizing;
      case 'available':
        return VoiceStage.available;
      case 'failed':
        return VoiceStage.failed;
      case 'processing':
        return VoiceStage.processing;
      default:
        return hasTranslation ? VoiceStage.available : VoiceStage.processing;
    }
  }

  static Duration? _millis(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
    return value == null ? null : Duration(milliseconds: value);
  }

  static DateTime _date(Object? raw) =>
      DateTime.tryParse('${raw ?? ''}')?.toLocal() ?? DateTime.now();

  static List<double> _peaks(Object? raw) {
    if (raw is! List) return const <double>[];
    return raw
        .whereType<num>()
        .map((value) => value.toDouble().clamp(0.0, 1.0).toDouble())
        .toList();
  }

  static String? _text(Object? raw) {
    final value = raw?.toString();
    return (value == null || value.isEmpty) ? null : value;
  }

  static MessageDelivery _delivery(Map<String, dynamic> row) {
    if (row[SupabaseSchema.messageReadAt] != null) return MessageDelivery.read;
    if (row[SupabaseSchema.messageDeliveredAt] != null) {
      return MessageDelivery.delivered;
    }
    return MessageDelivery.sent;
  }

  static ChatMessage fromRow(Map<String, dynamic> row) {
    final id = row[SupabaseSchema.messageId].toString();
    final conversationId = row[SupabaseSchema.messageConversationId].toString();
    final senderId = row[SupabaseSchema.messageSenderId].toString();
    final createdAt = _date(row[SupabaseSchema.messageCreatedAt]);
    final clientId = _text(row[SupabaseSchema.messageClientId]);
    final language =
        Language.fromCode(_text(row[SupabaseSchema.messageLanguage])) ??
            Language.fr;
    final translatedLanguage = Language.fromCode(
      _text(row[SupabaseSchema.messageTranslatedLanguage]),
    );

    if (row[SupabaseSchema.messageKind] == 'voice') {
      final originalPath = _text(row[SupabaseSchema.voiceOriginalPath]);
      final translatedPath = _text(row[SupabaseSchema.voiceTranslatedPath]);
      final peaks = _peaks(row[SupabaseSchema.voicePeaks]);
      return VoiceMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        createdAt: createdAt,
        delivery: _delivery(row),
        clientId: clientId,
        note: VoiceNote(
          originalLanguage: language,
          originalDuration:
              _millis(row[SupabaseSchema.voiceDurationMs]) ?? Duration.zero,
          peaks: peaks,
          peaksSimulated: false,
          stage: parseStage(
            row[SupabaseSchema.voiceStage],
            hasTranslation: translatedPath != null,
          ),
          translatedLanguage: translatedLanguage,
          translatedDuration: _millis(row[SupabaseSchema.voiceTranslatedDurationMs]),
          originalAudio:
              originalPath == null ? null : AudioRef.remote(originalPath),
          translatedAudio:
              translatedPath == null ? null : AudioRef.remote(translatedPath),
          originalTranscript: _text(row[SupabaseSchema.voiceTranscript]),
          translatedTranscript:
              _text(row[SupabaseSchema.voiceTranslatedTranscript]),
          failureMessage: _text(row[SupabaseSchema.voiceFailureReason]),
        ),
      );
    }

    return TextMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      createdAt: createdAt,
      delivery: _delivery(row),
      clientId: clientId,
      text: _text(row[SupabaseSchema.messageBody]) ?? '',
      language: language,
      translatedText: _text(row[SupabaseSchema.messageTranslatedBody]),
      translatedLanguage: translatedLanguage,
    );
  }
}
