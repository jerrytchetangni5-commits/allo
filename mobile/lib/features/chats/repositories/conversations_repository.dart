import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/services/supabase_errors.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/contacts/models/contact_dto.dart';
import 'package:allo/features/conversation/models/message_dto.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/contact.dart';
import 'package:allo/shared/models/conversation.dart';

/// Liste et ouverture des conversations individuelles.
abstract class ConversationsRepository {
  bool get isSimulated;

  /// Émet à chaque changement susceptible de modifier la liste (nouveau
  /// message, lecture…).
  Stream<void> get changes;

  Future<List<Conversation>> fetchAll();

  Future<Conversation?> byId(String id);

  /// Retourne la conversation existante avec ce contact, ou la crée.
  Future<Conversation> openOrCreateWith(String contactId);
}

class DemoConversationsRepository implements ConversationsRepository {
  DemoConversationsRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Stream<void> get changes => _backend.conversationsChanged;

  @override
  Future<List<Conversation>> fetchAll() => _backend.fetchConversations();

  @override
  Future<Conversation?> byId(String id) => _backend.conversationById(id);

  @override
  Future<Conversation> openOrCreateWith(String contactId) =>
      _backend.openOrCreateWith(contactId);
}

/// Supabase : `conversations` + `conversation_members`, profils des
/// interlocuteurs et derniers messages. Le nombre de non lus est à zéro : le
/// schéma réel ne comporte pas d'accusé de lecture.
class SupabaseConversationsRepository implements ConversationsRepository {
  SupabaseConversationsRepository(this._client) {
    _changes = StreamController<void>.broadcast(
      onListen: _subscribe,
      onCancel: _unsubscribe,
    );
  }

  final sb.SupabaseClient _client;
  late final StreamController<void> _changes;
  sb.RealtimeChannel? _channel;

  @override
  bool get isSimulated => false;

  @override
  Stream<void> get changes => _changes.stream;

  void _subscribe() {
    final channel = _client.channel('allo-conversations-list');
    channel
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.all,
          schema: 'public',
          table: SupabaseSchema.messagesTable,
          callback: (_) {
            if (!_changes.isClosed) _changes.add(null);
          },
        )
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.all,
          schema: 'public',
          table: SupabaseSchema.conversationMembersTable,
          callback: (_) {
            if (!_changes.isClosed) _changes.add(null);
          },
        )
        .subscribe();
    _channel = channel;
  }

  Future<void> _unsubscribe() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await _client.removeChannel(channel);
  }

  String _requireUserId() {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw AppFailure.unauthorized();
    return id;
  }

  @override
  Future<List<Conversation>> fetchAll() async {
    final uid = _requireUserId();
    try {
      final myMemberships = await _client
          .from(SupabaseSchema.conversationMembersTable)
          .select(SupabaseSchema.memberConversationId)
          .eq(SupabaseSchema.memberUserId, uid);
      final conversationIds = myMemberships
          .map((row) => row[SupabaseSchema.memberConversationId]?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      if (conversationIds.isEmpty) return const <Conversation>[];

      final conversationRows = await _client
          .from(SupabaseSchema.conversationsTable)
          .select()
          .inFilter(SupabaseSchema.conversationId, conversationIds);
      if (conversationRows.isEmpty) return const <Conversation>[];

      final memberRows = await _client
          .from(SupabaseSchema.conversationMembersTable)
          .select(
            '${SupabaseSchema.memberConversationId},'
            '${SupabaseSchema.memberUserId}',
          )
          .inFilter(SupabaseSchema.memberConversationId, conversationIds);

      final others = <String, String>{};
      for (final row in memberRows) {
        final convId = row[SupabaseSchema.memberConversationId]?.toString();
        final memberId = row[SupabaseSchema.memberUserId]?.toString();
        if (convId == null || memberId == null || memberId == uid) continue;
        others[convId] = memberId;
      }
      final otherIds = others.values.toSet().toList();
      if (otherIds.isEmpty) return const <Conversation>[];

      final profileRows = await _client
          .from(SupabaseSchema.profilesTable)
          .select()
          .inFilter(SupabaseSchema.profileId, otherIds);
      final contacts = <String, Contact>{
        for (final row in profileRows)
          row[SupabaseSchema.profileId].toString():
              ContactDto.fromProfileRow(row),
      };

      final messageRows = await _client
          .from(SupabaseSchema.messagesTable)
          .select('*, ${SupabaseSchema.voiceMessagesTable}(*)')
          .inFilter(SupabaseSchema.messageConversationId, conversationIds)
          .order(SupabaseSchema.messageCreatedAt, ascending: false)
          .limit(300);

      final last = <String, ChatMessage>{};
      for (final row in messageRows) {
        final map = Map<String, dynamic>.from(row as Map);
        // Un message vocal est créé en deux temps : `messages` d'abord
        // (`contenu` vide), puis `voice_messages`. On ignore la ligne texte
        // vide en attendant la jointure.
        if (MessageDto.embeddedVoiceRow(map) == null &&
            (map[SupabaseSchema.messageContenu]?.toString() ?? '').isEmpty) {
          continue;
        }
        final message = MessageDto.fromRow(map);
        last.putIfAbsent(message.conversationId, () => message);
      }

      final conversations = <Conversation>[];
      for (final raw in conversationRows) {
        final row = Map<String, dynamic>.from(raw as Map);
        final id = row[SupabaseSchema.conversationId].toString();
        final otherId = others[id];
        final contact = otherId == null ? null : contacts[otherId];
        if (contact == null) continue;
        conversations.add(Conversation(
          id: id,
          contact: contact,
          updatedAt: last[id]?.createdAt ??
              DateTime.tryParse(
                      '${row[SupabaseSchema.conversationCreatedAt]}')
                  ?.toLocal() ??
              DateTime.now(),
          unreadCount: 0,
          lastMessage: last[id],
        ));
      }
      conversations.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return conversations;
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }

  @override
  Future<Conversation?> byId(String id) async {
    final all = await fetchAll();
    for (final conversation in all) {
      if (conversation.id == id) return conversation;
    }
    return null;
  }

  @override
  Future<Conversation> openOrCreateWith(String contactId) async {
    final uid = _requireUserId();
    try {
      final mine = await _client
          .from(SupabaseSchema.conversationMembersTable)
          .select(SupabaseSchema.memberConversationId)
          .eq(SupabaseSchema.memberUserId, uid);
      final myIds = mine
          .map((row) => row[SupabaseSchema.memberConversationId]?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      String? id;
      if (myIds.isNotEmpty) {
        final shared = await _client
            .from(SupabaseSchema.conversationMembersTable)
            .select(SupabaseSchema.memberConversationId)
            .eq(SupabaseSchema.memberUserId, contactId)
            .inFilter(SupabaseSchema.memberConversationId, myIds)
            .limit(1);
        if (shared.isNotEmpty) {
          id = shared.first[SupabaseSchema.memberConversationId]?.toString();
        }
      }
      if (id == null) {
        final created = await _client
            .from(SupabaseSchema.conversationsTable)
            .insert({SupabaseSchema.conversationCreatedBy: uid})
            .select(SupabaseSchema.conversationId)
            .single();
        id = created[SupabaseSchema.conversationId].toString();
        await _client.from(SupabaseSchema.conversationMembersTable).insert([
          {
            SupabaseSchema.memberConversationId: id,
            SupabaseSchema.memberUserId: uid,
          },
          {
            SupabaseSchema.memberConversationId: id,
            SupabaseSchema.memberUserId: contactId,
          },
        ]);
      }
      final conversation = await byId(id);
      if (conversation == null) {
        throw const AppFailure(
          FailureKind.notFound,
          'La conversation est introuvable.',
        );
      }
      return conversation;
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }
}
