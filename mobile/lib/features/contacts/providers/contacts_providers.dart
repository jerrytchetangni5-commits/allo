import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:allo/core/config/allo_config.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/providers.dart';
import 'package:allo/core/utils/loadable.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/contacts/models/contact_models.dart';
import 'package:allo/features/contacts/repositories/contacts_repository.dart';
import 'package:allo/shared/models/contact.dart';

final contactsRepositoryProvider = Provider<ContactsRepository>((ref) {
  if (AlloConfig.isDemo) {
    return DemoContactsRepository(ref.watch(demoBackendProvider));
  }
  return ApiContactsRepository(ref.watch(apiClientProvider));
});

@immutable
class ContactsState {
  const ContactsState({
    this.list = const Loadable.loading(),
    this.incoming = const <Contact>[],
    this.outgoing = const <Contact>[],
    this.query = '',
    this.search,
    this.busy = false,
  });

  final Loadable<List<Contact>> list;
  final List<Contact> incoming;
  final List<Contact> outgoing;
  final String query;

  /// Recherche dans l'annuaire (mode réel uniquement) ; `null` tant qu'aucune
  /// recherche distante n'est demandée.
  final Loadable<List<DirectoryUser>>? search;

  /// Une mutation (ajout, acceptation, suppression) est en cours.
  final bool busy;

  List<Contact> get all => list.data ?? const <Contact>[];

  /// Recherche instantanée et LOCALE par nom, identifiant ou numéro, sur les
  /// contacts déjà chargés.
  List<Contact> get visible {
    final q = query.trim();
    if (q.isEmpty) return all;
    return all.where((c) => c.matches(q)).toList();
  }

  ContactsState copyWith({
    Loadable<List<Contact>>? list,
    List<Contact>? incoming,
    List<Contact>? outgoing,
    String? query,
    Loadable<List<DirectoryUser>>? search,
    bool clearSearch = false,
    bool? busy,
  }) {
    return ContactsState(
      list: list ?? this.list,
      incoming: incoming ?? this.incoming,
      outgoing: outgoing ?? this.outgoing,
      query: query ?? this.query,
      search: clearSearch ? null : (search ?? this.search),
      busy: busy ?? this.busy,
    );
  }
}

class ContactsController extends Notifier<ContactsState> {
  int _generation = 0;
  int _searchGeneration = 0;
  Timer? _searchDebounce;

  ContactsRepository get _repository => ref.read(contactsRepositoryProvider);

  @override
  ContactsState build() {
    ref.watch(contactsRepositoryProvider);
    final userId = ref.watch(currentUserIdProvider);
    ref.onDispose(() {
      _generation++;
      _searchGeneration++;
      _searchDebounce?.cancel();
    });
    if (userId != null) {
      final generation = ++_generation;
      Future<void>.microtask(() => _load(generation));
    }
    return const ContactsState();
  }

  Future<void> _load(int generation) async {
    try {
      final directory = await _repository.fetchDirectory();
      if (generation != _generation) return;
      state = state.copyWith(
        list: Loadable.data(directory.accepted),
        incoming: directory.incoming,
        outgoing: directory.outgoing,
      );
    } catch (error) {
      if (generation != _generation) return;
      state = state.copyWith(list: Loadable.error(AppFailure.from(error)));
    }
  }

  Future<void> reload() async {
    final generation = ++_generation;
    state = ContactsState(query: state.query, busy: state.busy);
    await _load(generation);
    _scheduleSearch(immediate: true);
  }

  void setQuery(String query) {
    state = state.copyWith(query: query);
    _scheduleSearch();
  }

  void retrySearch() => _scheduleSearch(immediate: true);

  Future<AddContactOutcome> addUser(String userId) async {
    final outcome = await _mutate(() => _repository.addContact(userId));
    return outcome ?? AddContactOutcome.pending;
  }

  Future<void> acceptUser(String userId) async {
    await _mutate(() => _repository.acceptContact(userId));
  }

  Future<void> removeContact(String userId) async {
    await _mutate(() => _repository.removeContact(userId));
  }

  Future<T?> _mutate<T>(Future<T> Function() action) async {
    if (state.busy) return null;
    state = state.copyWith(busy: true);
    try {
      final result = await action();
      final generation = ++_generation;
      await _load(generation);
      _scheduleSearch(immediate: true);
      return result;
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  void _scheduleSearch({bool immediate = false}) {
    _searchDebounce?.cancel();
    final generation = ++_searchGeneration;
    final q = state.query.trim();
    if (_repository.isSimulated || q.length < 2) {
      if (state.search != null) state = state.copyWith(clearSearch: true);
      return;
    }
    state = state.copyWith(search: const Loadable.loading());
    _searchDebounce = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 300),
      () => _runSearch(q, generation),
    );
  }

  Future<void> _runSearch(String query, int generation) async {
    try {
      final users = await _repository.searchUsers(query);
      if (generation != _searchGeneration) return;
      state = state.copyWith(search: Loadable.data(users));
    } catch (error) {
      if (generation != _searchGeneration) return;
      state = state.copyWith(search: Loadable.error(AppFailure.from(error)));
    }
  }
}

final contactsControllerProvider =
    NotifierProvider<ContactsController, ContactsState>(ContactsController.new);
