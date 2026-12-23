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

/// Supabase : conversations, profils des interlocuteurs et derniers messages.
/// Limites connues (à améliorer avec une vue ou une fonction SQL du Membre 3) :
/// le dernier message et le nombre de non lus sont calculés sur les 300 messages
/// les plus récents seulement. Hypothèses de schéma : SupabaseSchema.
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
      final rows = await _client
          .from(SupabaseSchema.conversationsTable)
          .select()
          .or('${SupabaseSchema.conversationUserA}.eq.$uid,'
              '${SupabaseSchema.conversationUserB}.eq.$uid')
          .order(SupabaseSchema.conversationUpdatedAt, ascending: false);
      if (rows.isEmpty) return const <Conversation>[];

      String otherOf(Map<String, dynamic> row) {
        final a = row[SupabaseSchema.conversationUserA].toString();
        final b = row[SupabaseSchema.conversationUserB].toString();
        return a == uid ? b : a;
      }

      final otherIds = rows.map(otherOf).toSet().toList();
      final profileRows = await _client
          .from(SupabaseSchema.profilesTable)
          .select()
          .filter(SupabaseSchema.profileId, 'in', '(${otherIds.join(',')})');
      final contacts = <String, Contact>{
        for (final row in profileRows)
          row[SupabaseSchema.profileId].toString():
              ContactDto.fromProfileRow(row),
      };

      final conversationIds =
          rows.map((r) => r[SupabaseSchema.conversationId].toString()).toList();
      final messageRows = await _client
          .from(SupabaseSchema.messagesTable)
          .select()
          .filter(SupabaseSchema.messageConversationId, 'in',
              '(${conversationIds.join(',')})')
          .order(SupabaseSchema.messageCreatedAt, ascending: false)
          .limit(300);

      final last = <String, ChatMessage>{};
      final unread = <String, int>{};
      for (final row in messageRows) {
        final message = MessageDto.fromRow(row);
        last.putIfAbsent(message.conversationId, () => message);
        if (message.senderId != uid &&
            row[SupabaseSchema.messageReadAt] == null) {
          unread[message.conversationId] =
              (unread[message.conversationId] ?? 0) + 1;
        }
      }

      final conversations = <Conversation>[];
      for (final row in rows) {
        final id = row[SupabaseSchema.conversationId].toString();
        final contact = contacts[otherOf(row)];
        if (contact == null) continue;
        conversations.add(Conversation(
          id: id,
          contact: contact,
          updatedAt: last[id]?.createdAt ??
              DateTime.tryParse('${row[SupabaseSchema.conversationUpdatedAt]}')
                  ?.toLocal() ??
              DateTime.now(),
          unreadCount: unread[id] ?? 0,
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
      final existing = await _client
          .from(SupabaseSchema.conversationsTable)
          .select()
          .or('and(${SupabaseSchema.conversationUserA}.eq.$uid,'
              '${SupabaseSchema.conversationUserB}.eq.$contactId),'
              'and(${SupabaseSchema.conversationUserA}.eq.$contactId,'
              '${SupabaseSchema.conversationUserB}.eq.$uid)')
          .maybeSingle();
      var id = existing?[SupabaseSchema.conversationId]?.toString();
      if (id == null) {
        final created = await _client
            .from(SupabaseSchema.conversationsTable)
            .insert({
              SupabaseSchema.conversationUserA: uid,
              SupabaseSchema.conversationUserB: contactId,
            })
            .select()
            .single();
        id = created[SupabaseSchema.conversationId].toString();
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
