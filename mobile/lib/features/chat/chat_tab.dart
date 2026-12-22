import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/conversation.dart';
import '../../services/chat_repository.dart';
import 'chat_screen.dart';

class ChatsTab extends StatefulWidget {
  const ChatsTab({super.key});

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> {
  late final ChatRepository _repo;

  @override
  void initState() {
    super.initState();
    _repo = ChatRepository(Supabase.instance.client);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Conversation>>(
      future: _repo.listConversations(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Erreur: ${snapshot.error}'));
        }
        final conversations = snapshot.data ?? [];
        if (conversations.isEmpty) {
          return const Center(child: Text('Aucune conversation'));
        }
        return RefreshIndicator(
          onRefresh: () async => setState(() {}),
          child: ListView.separated(
            itemCount: conversations.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final conv = conversations[i];
              final last = conv.lastMessage;
              return ListTile(
                leading: CircleAvatar(
                  child: Text(_initials(conv.title)),
                ),
                title: Text(conv.title),
                subtitle: Text(
                  last == null
                      ? 'Aucun message'
                      : '${last.contenu}  ·  ${_formatTime(last.createdAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(conv.other?.langue ?? ''),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ChatScreen(conversation: conv),
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  static String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    return DateFormat.Hm().format(dt.toLocal());
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}
