import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/conversation.dart';
import '../models/message.dart';
import '../models/profile.dart';

class ChatRepository {
  ChatRepository(this._client);

  final SupabaseClient _client;

  static const _profileColumns =
      'id, username, nom, prenom, telephone, langue, avatar_url, statut, created_at';

  Future<List<Conversation>> listConversations() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const [];

    final memberRows = await _client
        .from('conversation_members')
        .select('conversation_id')
        .eq('user_id', uid);

    final convIds = memberRows
        .map((r) => r['conversation_id'] as String)
        .toSet()
        .toList();
    if (convIds.isEmpty) return const [];

    final convRows = await _client
        .from('conversations')
        .select('id, created_by, created_at')
        .inFilter('id', convIds);

    final allMembers = await _client
        .from('conversation_members')
        .select('conversation_id, user_id')
        .inFilter('conversation_id', convIds);

    final otherIds = allMembers
        .where((r) => r['user_id'] != uid)
        .map((r) => r['user_id'] as String)
        .toSet()
        .toList();

    final Map<String, Profile> profiles = {};
    if (otherIds.isNotEmpty) {
      final rows = await _client
          .from('profiles')
          .select(_profileColumns)
          .inFilter('id', otherIds);
      profiles.addAll({
        for (final row in rows) row['id'] as String: Profile.fromMap(row),
      });
    }

    final result = <Conversation>[];
    for (final conv in convRows) {
      final convId = conv['id'] as String;
      final otherId = allMembers
          .where((m) => m['conversation_id'] == convId && m['user_id'] != uid)
          .map((m) => m['user_id'] as String)
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => null);

      Message? last;
      final messages = await _client
          .from('messages')
          .select('id, conversation_id, sender_id, contenu, langue_originale, created_at')
          .eq('conversation_id', convId)
          .order('created_at', ascending: false)
          .limit(1);
      if (messages.isNotEmpty) last = Message.fromMap(messages.first);

      result.add(
        Conversation(
          id: convId,
          other: otherId == null ? null : profiles[otherId],
          lastMessage: last,
        ),
      );
    }

    result.sort((a, b) {
      final ad = a.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bd = b.lastMessage?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bd.compareTo(ad);
    });
    return result;
  }

  Future<List<Message>> listMessages(String conversationId, {int limit = 50}) async {
    final rows = await _client
        .from('messages')
        .select('id, conversation_id, sender_id, contenu, langue_originale, created_at')
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false)
        .limit(limit);

    return rows.map((r) => Message.fromMap(r)).toList().reversed.toList();
  }

  Future<Message> sendMessage({
    required String conversationId,
    required String contenu,
    required String langueOriginale,
  }) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Utilisateur non connecté');

    final row = await _client
        .from('messages')
        .insert({
          'conversation_id': conversationId,
          'sender_id': uid,
          'contenu': contenu,
          'langue_originale': langueOriginale,
        })
        .select('id, conversation_id, sender_id, contenu, langue_originale, created_at')
        .single();

    return Message.fromMap(row);
  }

  RealtimeChannel subscribeToMessages(
    String conversationId,
    void Function(Message message) onInsert,
  ) {
    return _client
        .channel('messages:$conversationId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            final map = payload.newRecord;
            if (map.isEmpty) return;
            onInsert(Message.fromMap(map));
          },
        )
        .subscribe();
  }
}
