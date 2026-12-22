import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/message.dart';
import '../models/voice_message.dart';
import 'api_client.dart';
import 'chat_repository.dart';

class VoiceRepository {
  VoiceRepository(this._client, this._chat, this._api);

  final SupabaseClient _client;
  final ChatRepository _chat;
  final ApiClient _api;

  static const _columns =
      'id, message_id, audio_original_url, audio_traduit_url, transcription, traduction, langue_originale, langue_destination, statut, created_at';

  Future<List<VoiceMessage>> listForMessages(Set<String> messageIds) async {
    if (messageIds.isEmpty) return const [];
    final rows = await _client
        .from('voice_messages')
        .select(_columns)
        .inFilter('message_id', messageIds.toList());
    return rows.map((r) => VoiceMessage.fromMap(r)).toList();
  }

  Future<VoiceMessage?> getForMessage(String messageId) async {
    final row = await _client
        .from('voice_messages')
        .select(_columns)
        .eq('message_id', messageId)
        .maybeSingle();
    if (row == null) return null;
    return VoiceMessage.fromMap(row);
  }

  /// 1) crée le messages, 2) uploade l'audio dans voice-notes,
  /// 3) déclare la note au backend FastAPI (service_role).
  Future<Message> sendVoiceNote({
    required String conversationId,
    required String filePath,
    required String langueOriginale,
    required String langueDestination,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Utilisateur non connecté');

    final message = await _chat.sendMessage(
      conversationId: conversationId,
      contenu: '🎤 Note vocale',
      langueOriginale: langueOriginale,
    );

    final storagePath = '$uid/${message.id}.m4a';
    final bytes = await File(filePath).readAsBytes();
    await _client.storage.from('voice-notes').uploadBinary(
          storagePath,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'audio/mp4',
            upsert: true,
          ),
        );

    await _api.postJson(
      '/conversations/$conversationId/voice-messages',
      {
        'message_id': message.id,
        'audio_original_url': storagePath,
        'langue_originale': langueOriginale,
        'langue_destination': langueDestination,
      },
    );

    return message;
  }

  Future<String> signedUrl({
    required String conversationId,
    required String messageId,
    required String kind,
  }) async {
    final res = await _api.getJson(
      '/conversations/$conversationId/messages/$messageId/voice/url?kind=$kind',
    );
    final url = res['url'] as String?;
    if (url == null || url.isEmpty) {
      throw Exception('URL signée indisponible');
    }
    return url;
  }

  RealtimeChannel subscribeToVoiceMessages(
    void Function(VoiceMessage voice) onChange,
  ) {
    return _client
        .channel('voice_messages:chat')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'voice_messages',
          callback: (payload) {
            final map = payload.newRecord;
            final id = map['message_id'] as String?;
            if (id == null) return;
            onChange(VoiceMessage.fromMap(map));
          },
        )
        .subscribe();
  }

  static VoiceRepository create() {
    final client = Supabase.instance.client;
    return VoiceRepository(client, ChatRepository(client), ApiClient.create());
  }
}
