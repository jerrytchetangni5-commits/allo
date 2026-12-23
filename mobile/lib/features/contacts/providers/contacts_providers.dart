import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/contacts/repositories/contacts_repository.dart';
import 'package:allo/shared/models/contact.dart';

final contactsRepositoryProvider = Provider<ContactsRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoContactsRepository(ref.watch(demoBackendProvider));
  }
  return SupabaseContactsRepository(requireSupabase(ref).client);
});

@immutable
class ContactsState {
  const ContactsState({this.list = const Loadable.loading(), this.query = ''});

  final Loadable<List<Contact>> list;
  final String query;

  List<Contact> get all => list.data ?? const <Contact>[];

  /// Recherche instantanée et LOCALE par nom, identifiant ou numéro, sur les
  /// contacts déjà chargés. La recherche d'autres utilisateurs n'est pas
  /// connectée au backend : elle n'est donc pas proposée.
  List<Contact> get visible {
    final q = query.trim();
    if (q.isEmpty) return all;
    return all.where((c) => c.matches(q)).toList();
  }
}

class ContactsController extends Notifier<ContactsState> {
  int _generation = 0;

  @override
  ContactsState build() {
    ref.watch(contactsRepositoryProvider);
    final userId = ref.watch(currentUserIdProvider);
    ref.onDispose(() => _generation++);
    if (userId != null) {
      final generation = ++_generation;
      Future<void>.microtask(() => _load(generation));
    }
    return const ContactsState();
  }

  Future<void> _load(int generation) async {
    try {
      final list = await ref.read(contactsRepositoryProvider).fetchContacts();
      if (generation != _generation) return;
      state = ContactsState(list: Loadable.data(list), query: state.query);
    } catch (error) {
      if (generation != _generation) return;
      state = ContactsState(
        list: Loadable.error(AppFailure.from(error)),
        query: state.query,
      );
    }
  }

  Future<void> reload() async {
    final generation = ++_generation;
    state = ContactsState(query: state.query);
    await _load(generation);
  }

  void setQuery(String query) {
    state = ContactsState(list: state.list, query: query);
  }
}

final contactsControllerProvider =
    NotifierProvider<ContactsController, ContactsState>(ContactsController.new);
