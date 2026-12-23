import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/core/utils/text_search.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/chats/repositories/conversations_repository.dart';
import 'package:allo/shared/models/chat_message.dart';
import 'package:allo/shared/models/conversation.dart';

final conversationsRepositoryProvider = Provider<ConversationsRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoConversationsRepository(ref.watch(demoBackendProvider));
  }
  return SupabaseConversationsRepository(requireSupabase(ref).client);
});

@immutable
class ChatsState {
  const ChatsState({this.list = const Loadable.loading(), this.query = ''});

  final Loadable<List<Conversation>> list;
  final String query;

  List<Conversation> get all => list.data ?? const <Conversation>[];

  /// Conversations correspondant à la recherche (nom, identifiant, numéro ou
  /// texte du dernier message).
  List<Conversation> get visible {
    final q = query.trim();
    if (q.isEmpty) return all;
    return all.where((c) {
      final last = c.lastMessage;
      final text = last is TextMessage ? last.text : null;
      return matchesQuery(q, [
        c.contact.displayName,
        c.contact.username,
        c.contact.phone,
        text,
      ]);
    }).toList();
  }

  int get unreadTotal => all.fold(0, (sum, c) => sum + c.unreadCount);
}

class ChatsController extends Notifier<ChatsState> {
  int _generation = 0;
  Timer? _debounce;

  @override
  ChatsState build() {
    final repository = ref.watch(conversationsRepositoryProvider);
    final userId = ref.watch(currentUserIdProvider);
    final subscription = repository.changes.listen((_) => _scheduleReload());
    ref.onDispose(() {
      subscription.cancel();
      _debounce?.cancel();
      _generation++;
    });
    if (userId != null) {
      final generation = ++_generation;
      Future<void>.microtask(() => _load(generation));
    }
    return const ChatsState();
  }

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 250),
      () => reload(silent: true),
    );
  }

  Future<void> _load(int generation, {bool silent = false}) async {
    try {
      final list = await ref.read(conversationsRepositoryProvider).fetchAll();
      if (generation != _generation) return;
      state = ChatsState(list: Loadable.data(list), query: state.query);
    } catch (error) {
      if (generation != _generation) return;
      if (silent && state.list.hasData) return;
      state = ChatsState(
        list: Loadable.error(AppFailure.from(error)),
        query: state.query,
      );
    }
  }

  /// Recharge la liste. `silent` : sans repasser par l'état de chargement
  /// (mises à jour temps réel).
  Future<void> reload({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) state = ChatsState(query: state.query);
    await _load(generation, silent: silent);
  }

  void setQuery(String query) {
    state = ChatsState(list: state.list, query: query);
  }

  /// Ouvre (ou crée) la conversation avec un contact et rafraîchit la liste.
  Future<Conversation> openWith(String contactId) async {
    final conversation = await ref
        .read(conversationsRepositoryProvider)
        .openOrCreateWith(contactId);
    unawaited(reload(silent: true));
    return conversation;
  }
}

final chatsControllerProvider =
    NotifierProvider<ChatsController, ChatsState>(ChatsController.new);

/// Total des messages non lus, pour le badge de la barre de navigation.
final unreadTotalProvider = Provider<int>(
  (ref) => ref.watch(chatsControllerProvider.select((s) => s.unreadTotal)),
);
