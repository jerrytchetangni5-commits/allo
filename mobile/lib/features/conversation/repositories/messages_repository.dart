import 'dart:async';

import 'package:flutter/foundation.dart';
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

/// Supabase PostgreSQL + Realtime pour les messages (`messages` joint à
/// `voice_messages`), relais FastAPI pour l'envoi des notes vocales.
class SupabaseMessagesRepository implements MessagesRepository {
  SupabaseMessagesRepository(this._client, this._gateway);

  final sb.SupabaseClient _client;
  final VoiceRelayGateway _gateway;

  static const String _joinedSelect =
      '*, ${SupabaseSchema.voiceMessagesTable}(*)';

  @override
  bool get isSimulated => false;

  String _requireUserId() {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AppFailure.unauthorized();
    return id;
  }

  /// Ignore la ligne `messages` provisoire d'une note vocale dont la ligne
  /// `voice_messages` n'est pas encore visible.
  bool _isIncomplete(Map<String, dynamic> row) {
    if (MessageDto.embeddedVoiceRow(row) != null) return false;
    return (row[SupabaseSchema.messageContenu]?.toString() ?? '').isEmpty;
  }

  Map<String, dynamic>? _mapRow(Object? raw) =>
      raw is Map ? Map<String, dynamic>.from(raw) : null;

  @override
  Future<List<ChatMessage>> fetch(String conversationId) async {
    _requireUserId();
    try {
      final rows = await _client
          .from(SupabaseSchema.messagesTable)
          .select(_joinedSelect)
          .eq(SupabaseSchema.messageConversationId, conversationId)
          .order(SupabaseSchema.messageCreatedAt, ascending: false)
          .limit(100);
      final messages = <ChatMessage>[];
      for (final raw in rows) {
        final row = _mapRow(raw);
        if (row == null || _isIncomplete(row)) continue;
        messages.add(MessageDto.fromRow(row));
      }
      return messages.reversed.toList();
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  Future<Map<String, dynamic>?> _fetchJoined(String messageId) async {
    final row = await _client
        .from(SupabaseSchema.messagesTable)
        .select(_joinedSelect)
        .eq(SupabaseSchema.messageId, messageId)
        .maybeSingle();
    return _mapRow(row);
  }

  @override
  Stream<ChatMessage> watch(String conversationId) {
    late final StreamController<ChatMessage> controller;
    sb.RealtimeChannel? channel;
    final pending = <String>{}; // évite les rafales d'événements identiques
    var closed = false;

    Future<void> emitMessage(String messageId) async {
      if (closed || controller.isClosed) return;
      if (!pending.add(messageId)) return;
      try {
        final row = await _fetchJoined(messageId);
        if (closed || controller.isClosed || row == null) return;
        if (_isIncomplete(row)) return;
        controller.add(MessageDto.fromRow(row));
      } catch (error) {
        debugPrint('Allo : message temps réel illisible ($error).');
      } finally {
        pending.remove(messageId);
      }
    }

    controller = StreamController<ChatMessage>(
      onListen: () {
        void onMessage(sb.PostgresChangePayload payload) {
          final id = payload.newRecord[SupabaseSchema.messageId]?.toString();
          if (id != null && id.isNotEmpty) unawaited(emitMessage(id));
        }

        void onVoice(sb.PostgresChangePayload payload) {
          final messageId =
              payload.newRecord[SupabaseSchema.voiceMessageMessageId]
                  ?.toString();
          if (messageId != null && messageId.isNotEmpty) {
            unawaited(emitMessage(messageId));
          }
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
            callback: onMessage,
          )
          ..onPostgresChanges(
            event: sb.PostgresChangeEvent.update,
            schema: 'public',
            table: SupabaseSchema.messagesTable,
            filter: filter,
            callback: onMessage,
          )
          ..onPostgresChanges(
            event: sb.PostgresChangeEvent.insert,
            schema: 'public',
            table: SupabaseSchema.voiceMessagesTable,
            callback: onVoice,
          )
          ..onPostgresChanges(
            event: sb.PostgresChangeEvent.update,
            schema: 'public',
            table: SupabaseSchema.voiceMessagesTable,
            callback: onVoice,
          )
          ..subscribe();
        channel = created;
      },
      onCancel: () async {
        closed = true;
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
            SupabaseSchema.messageContenu: text,
            SupabaseSchema.messageLanguage: language.code,
          })
          .select()
          .single();
      return MessageDto.fromRow(
        Map<String, dynamic>.from(row),
        clientId: clientId,
      );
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
          peaksSimulated: note.simulated,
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
    // Le schéma réel ne comporte pas de colonne de lecture.
  }

  @override
  void setActive(String? conversationId) {}
}
