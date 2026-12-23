import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:allo/core/models/language.dart';
import 'package:allo/features/auth/providers/auth_providers.dart';
import 'package:allo/features/contacts/models/contact_models.dart';
import 'package:allo/features/contacts/providers/contacts_providers.dart';
import 'package:allo/features/contacts/repositories/contacts_repository.dart';
import 'package:allo/features/contacts/screens/contacts_screen.dart';
import 'package:allo/shared/models/contact.dart';

import 'test_utils.dart';

class _FakeContactsRepository implements ContactsRepository {
  _FakeContactsRepository({
    required List<Contact> accepted,
    required List<Contact> incoming,
    List<Contact> outgoing = const [],
  })  : accepted = List.of(accepted),
        incoming = List.of(incoming),
        outgoing = List.of(outgoing);

  final List<Contact> accepted;
  final List<Contact> incoming;
  final List<Contact> outgoing;
  final List<String> searchQueries = [];
  final List<String> added = [];
  final List<String> acceptedIds = [];
  final List<String> removed = [];

  @override
  bool get isSimulated => false;

  @override
  Future<List<Contact>> fetchContacts() async => accepted;

  @override
  Future<ContactsDirectory> fetchDirectory() async => ContactsDirectory(
        accepted: accepted,
        incoming: incoming,
        outgoing: outgoing,
      );

  @override
  Future<List<DirectoryUser>> searchUsers(String query) async {
    searchQueries.add(query);
    if (query.trim().toLowerCase() != 'zoé' && query.trim().toLowerCase() != 'zoe') {
      return const [];
    }
    return const [
      DirectoryUser(
        contact: Contact(
          id: 'zoe',
          displayName: 'Zoé Bernard',
          language: Language.fr,
          username: 'zoe',
        ),
        relation: ContactRelation.none,
      ),
    ];
  }

  @override
  Future<AddContactOutcome> addContact(String userId) async {
    added.add(userId);
    outgoing.add(
      const Contact(id: 'zoe', displayName: 'Zoé Bernard', language: Language.fr),
    );
    return AddContactOutcome.pending;
  }

  @override
  Future<void> acceptContact(String userId) async {
    acceptedIds.add(userId);
    final found = incoming.where((c) => c.id == userId).toList();
    accepted.addAll(found);
    incoming.removeWhere((c) => c.id == userId);
  }

  @override
  Future<void> removeContact(String userId) async {
    removed.add(userId);
    incoming.removeWhere((c) => c.id == userId);
    outgoing.removeWhere((c) => c.id == userId);
  }
}

Widget _screen(_FakeContactsRepository repository) => ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWithValue(repository),
        currentUserIdProvider.overrideWithValue('me'),
      ],
      child: const MaterialApp(
        home: Scaffold(body: ContactsScreen()),
      ),
    );

void main() {
  configureAlloTests();

  testWidgets('affiche les demandes reçues et accepte un contact',
      (tester) async {
    usePhoneScreen(tester);
    final repository = _FakeContactsRepository(
      accepted: const [
        Contact(
          id: 'nina',
          displayName: 'Nina Martin',
          language: Language.en,
          username: 'nina',
        ),
      ],
      incoming: const [
        Contact(
          id: 'ami',
          displayName: 'Amina Diallo',
          language: Language.fr,
          username: 'amina',
        ),
      ],
    );

    await tester.pumpWidget(_screen(repository));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Nina Martin'), findsOneWidget);
    expect(find.text('Demandes reçues'), findsOneWidget);
    expect(find.text('Amina Diallo'), findsOneWidget);

    await tester.tap(find.text('Accepter'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(repository.acceptedIds, ['ami']);
    expect(find.text('Demandes reçues'), findsNothing);
    expect(find.text('Amina Diallo'), findsOneWidget);
  });

  testWidgets('recherche dans l’annuaire et envoie une demande',
      (tester) async {
    usePhoneScreen(tester);
    final repository = _FakeContactsRepository(
      accepted: const [
        Contact(
          id: 'nina',
          displayName: 'Nina Martin',
          language: Language.en,
          username: 'nina',
        ),
      ],
      incoming: const [],
    );

    await tester.pumpWidget(_screen(repository));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.enterText(find.byType(TextField).first, 'zoe');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(repository.searchQueries, contains('zoe'));
    expect(find.text('Annuaire Allo'), findsOneWidget);
    expect(find.text('Zoé Bernard'), findsOneWidget);

    await tester.tap(find.text('Ajouter'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(repository.added, ['zoe']);
    expect(find.textContaining('Demande envoyée'), findsOneWidget);
  });

  testWidgets('propose de retirer un contact accepté', (tester) async {
    usePhoneScreen(tester);
    final repository = _FakeContactsRepository(
      accepted: const [
        Contact(
          id: 'nina',
          displayName: 'Nina Martin',
          language: Language.en,
          username: 'nina',
        ),
      ],
      incoming: const [],
    );

    await tester.pumpWidget(_screen(repository));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.bySemanticsLabel('Retirer Nina Martin'));
    await tester.pump();
    expect(find.text('Retirer ce contact ?'), findsOneWidget);
    await tester.tap(find.text('Retirer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(repository.removed, ['nina']);
  });
}
