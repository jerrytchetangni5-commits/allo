import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/models/language.dart';
import 'package:allo/core/services/supabase_errors.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/conversation/models/message_dto.dart';
import 'package:allo/features/conversation/repositories/voice_relay_gateway.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/voice_note.dart';

/// Messages d'une conversation : lecture, temps réel, envoi.
abstract class MessagesRepository {
  bool get isSimulated;

  /// Messages dans l'ordre chronologique (du plus ancien au plus récent).
  Future<List<ChatMessage>> fetch(String conversationId);

  /// Insertions et mises à jour des messages de la conversation, en temps réel.
  /// Annuler l'abonnement libère le canal.
  Stream<ChatMessage> watch(String conversationId);

  Future<ChatMessage> sendText({
    required String conversationId,
    required String text,
    required String clientId,
    required Language language,
  });

  /// Envoie une note vocale. L'envoi est asynchrone : le message renvoyé est
  /// en cours de traitement ; la version traduite arrive par [watch].
  Future<ChatMessage> sendVoice({
    required String conversationId,
    required RecordedVoiceNote note,
    required String clientId,
    required Language senderLanguage,
    required Language recipientLanguage,
  });

  Future<void> markRead(String conversationId);

  /// Indique quelle conversation est ouverte à l'écran (null : aucune).
  void setActive(String? conversationId);
}

class DemoMessagesRepository implements MessagesRepository {
  DemoMessagesRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Future<List<ChatMessage>> fetch(String conversationId) =>
      _backend.fetchMessages(conversationId);

  @override
  Stream<ChatMessage> watch(String conversationId) =>
      _backend.messageEvents(conversationId);

  @override
  Future<ChatMessage> sendText({
    required String conversationId,
    required String text,
    required String clientId,
    required Language language,
  }) =>
      _backend.sendText(
        conversationId: conversationId,
        text: text,
        clientId: clientId,
        language: language,
      );

  @override
  Future<ChatMessage> sendVoice({
    required String conversationId,
    required RecordedVoiceNote note,
    required String clientId,
    required Language senderLanguage,
    required Language recipientLanguage,
  }) =>
      _backend.sendVoice(
        conversationId: conversationId,
        note: note,
        clientId: clientId,
        senderLanguage: senderLanguage,
        recipientLanguage: recipientLanguage,
      );

  @override
  Future<void> markRead(String conversationId) =>
      _backend.markRead(conversationId);

  @override
  void setActive(String? conversationId) =>
      _backend.setActiveConversation(conversationId);
}

/// Supabase PostgreSQL + Realtime pour les messages, relais FastAPI pour les
/// notes vocales. Hypothèses de schéma : SupabaseSchema (à confirmer avec le
/// Membre 3). Suppose que le backend met à jour la ligne du message au fil du
/// traitement vocal (étape, chemins audio, transcriptions) et que ces mises à
/// jour parviennent par Realtime : tant que rien n'arrive, la note reste
/// « en cours de traitement », jamais « réussie ».
class SupabaseMessagesRepository implements MessagesRepository {
  SupabaseMessagesRepository(this._client, this._gateway);

  final sb.SupabaseClient _client;
  final VoiceRelayGateway _gateway;

  @override
  bool get isSimulated => false;

  String _requireUserId() {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AppFailure.unauthorized();
    return id;
  }

  @override
  Future<List<ChatMessage>> fetch(String conversationId) async {
    try {
      final rows = await _client
          .from(SupabaseSchema.messagesTable)
          .select()
          .eq(SupabaseSchema.messageConversationId, conversationId)
          .order(SupabaseSchema.messageCreatedAt, ascending: false)
          .limit(100);
      return rows.map(MessageDto.fromRow).toList().reversed.toList();
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Stream<ChatMessage> watch(String conversationId) {
    late final StreamController<ChatMessage> controller;
    sb.RealtimeChannel? channel;
    controller = StreamController<ChatMessage>(
      onListen: () {
        void forward(sb.PostgresChangePayload payload) {
          final row = payload.newRecord;
          if (row.isEmpty || controller.isClosed) return;
          controller.add(MessageDto.fromRow(row));
        }

        final filter = sb.PostgresChangeFilter(
          type: sb.PostgresChangeFilterType.eq,
          column: SupabaseSchema.messageConversationId,
          value: conversationId,
        );
        final created = _client.channel('allo-messages-$conversationId');
        created
          ..onPostgresChanges(
            event: sb.PostgresChangeEvent.insert,
            schema: 'public',
            table: SupabaseSchema.messagesTable,
            filter: filter,
            callback: forward,
          )
          ..onPostgresChanges(
            event: sb.PostgresChangeEvent.update,
            schema: 'public',
            table: SupabaseSchema.messagesTable,
            filter: filter,
            callback: forward,
          )
          ..subscribe();
        channel = created;
      },
      onCancel: () async {
        final current = channel;
        channel = null;
        if (current != null) await _client.removeChannel(current);
      },
    );
    return controller.stream;
  }

  @override
  Future<ChatMessage> sendText({
    required String conversationId,
    required String text,
    required String clientId,
    required Language language,
  }) async {
    final uid = _requireUserId();
    try {
      final row = await _client
          .from(SupabaseSchema.messagesTable)
          .insert({
            SupabaseSchema.messageConversationId: conversationId,
            SupabaseSchema.messageSenderId: uid,
            SupabaseSchema.messageKind: 'text',
            SupabaseSchema.messageBody: text,
            SupabaseSchema.messageLanguage: language.code,
            SupabaseSchema.messageClientId: clientId,
          })
          .select()
          .single();
      return MessageDto.fromRow(row);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<ChatMessage> sendVoice({
    required String conversationId,
    required RecordedVoiceNote note,
    required String clientId,
    required Language senderLanguage,
    required Language recipientLanguage,
  }) async {
    final uid = _requireUserId();
    try {
      final serverId = await _gateway.send(
        conversationId: conversationId,
        note: note,
        clientId: clientId,
        senderLanguage: senderLanguage,
        recipientLanguage: recipientLanguage,
      );
      return VoiceMessage(
        id: serverId ?? 'pending-$clientId',
        conversationId: conversationId,
        senderId: uid,
        createdAt: DateTime.now(),
        delivery: MessageDelivery.sent,
        clientId: clientId,
        note: VoiceNote(
          originalLanguage: senderLanguage,
          originalDuration: note.duration,
          peaks: note.peaks,
          peaksSimulated: false,
          // Étape précise inconnue tant que le serveur ne la communique pas.
          stage: VoiceStage.processing,
          originalAudio:
              note.path == null ? null : AudioRef.local(note.path!),
        ),
      );
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<void> markRead(String conversationId) async {
    final uid = _requireUserId();
    try {
      await _client
          .from(SupabaseSchema.messagesTable)
          .update({
            SupabaseSchema.messageReadAt: DateTime.now().toUtc().toIso8601String(),
          })
          .eq(SupabaseSchema.messageConversationId, conversationId)
          .neq(SupabaseSchema.messageSenderId, uid)
          .filter(SupabaseSchema.messageReadAt, 'is', null);
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  void setActive(String? conversationId) {}
}
