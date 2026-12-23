import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/services/api_client.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/contacts/models/contact_dto.dart';
import 'package:allo/features/contacts/models/contact_models.dart';
import 'package:allo/shared/models/contact.dart';

/// Contacts de l'utilisateur et annuaire public.
///
/// La RLS Supabase (`02_securite_realtime_storage.sql`) limite `profiles` à
/// soi-même et aux contacts acceptés : la recherche d'utilisateurs inconnus
/// passe donc uniquement par les routes contrôlées du backend.
abstract class ContactsRepository {
  bool get isSimulated;

  Future<List<Contact>> fetchContacts();

  Future<ContactsDirectory> fetchDirectory();

  Future<List<DirectoryUser>> searchUsers(String query);

  Future<AddContactOutcome> addContact(String userId);

  Future<void> acceptContact(String userId);

  Future<void> removeContact(String userId);
}

/// DÉMONSTRATION : contacts fictifs en mémoire. Aucun ajout réel n'est
/// simulé ; l'interface ne propose ces actions qu'en mode réel.
class DemoContactsRepository implements ContactsRepository {
  DemoContactsRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Future<List<Contact>> fetchContacts() => _backend.fetchContacts();

  @override
  Future<ContactsDirectory> fetchDirectory() async =>
      ContactsDirectory(accepted: await fetchContacts());

  @override
  Future<List<DirectoryUser>> searchUsers(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const <DirectoryUser>[];
    final contacts = await fetchContacts();
    return [
      for (final contact in contacts)
        if (contact.matches(q))
          DirectoryUser(contact: contact, relation: ContactRelation.contact),
    ];
  }

  @override
  Future<AddContactOutcome> addContact(String userId) async {
    throw AppFailure.notConfigured("L'ajout de contacts");
  }

  @override
  Future<void> acceptContact(String userId) async {
    throw AppFailure.notConfigured("L'acceptation d'un contact");
  }

  @override
  Future<void> removeContact(String userId) async {
    throw AppFailure.notConfigured('La suppression de contacts');
  }
}

/// MODE RÉEL : toutes les opérations passent par le backend FastAPI
/// (`/api/contacts`, `/api/users/search`), qui seul peut lire l'annuaire
/// sans contourner la RLS du téléphone.
class ApiContactsRepository implements ContactsRepository {
  ApiContactsRepository(this._client);

  final ApiClient _client;

  @override
  bool get isSimulated => false;

  @override
  Future<List<Contact>> fetchContacts() async =>
      (await fetchDirectory()).accepted;

  @override
  Future<ContactsDirectory> fetchDirectory() async {
    final response = await _client.get(ContactsContract.contactsPath);
    final json = response.jsonMap ?? const <String, dynamic>{};
    return ContactsDirectory(
      accepted: _parseContactList(json['items']),
      incoming: _parseContactList(json['incoming']),
      outgoing: _parseContactList(json['outgoing']),
    );
  }

  @override
  Future<List<DirectoryUser>> searchUsers(String query) async {
    final q = query.trim();
    if (q.length < 2) return const <DirectoryUser>[];
    final response = await _client.get(ContactsContract.searchPath(q));
    final rawItems = response.jsonMap?['items'];
    if (rawItems is! List) return const <DirectoryUser>[];
    final results = <DirectoryUser>[];
    for (final item in rawItems) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(item);
      if ((row[SupabaseSchema.profileId]?.toString() ?? '').isEmpty) continue;
      results.add(
        DirectoryUser(
          contact: ContactDto.fromProfileRow(row),
          relation: _parseRelation(row['relation']?.toString()),
        ),
      );
    }
    return results;
  }

  @override
  Future<AddContactOutcome> addContact(String userId) async {
    final response = await _client.post(
      ContactsContract.contactsPath,
      body: {ContactsContract.fieldContactUserId: userId},
    );
    final statut = response.jsonMap?['statut']?.toString();
    return statut == SupabaseSchema.contactStatusAccepted
        ? AddContactOutcome.accepted
        : AddContactOutcome.pending;
  }

  @override
  Future<void> acceptContact(String userId) async {
    await _client.post(ContactsContract.acceptPath(userId));
  }

  @override
  Future<void> removeContact(String userId) async {
    await _client.delete(ContactsContract.contactPath(userId));
  }

  static List<Contact> _parseContactList(Object? raw) {
    if (raw is! List) return const <Contact>[];
    final contacts = <Contact>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(item);
      if ((row[SupabaseSchema.profileId]?.toString() ?? '').isEmpty) continue;
      contacts.add(ContactDto.fromProfileRow(row));
    }
    return contacts;
  }

  static ContactRelation _parseRelation(String? raw) => switch (raw) {
        'pending_in' => ContactRelation.pendingIn,
        'pending_out' => ContactRelation.pendingOut,
        'contact' => ContactRelation.contact,
        'blocked' => ContactRelation.blocked,
        _ => ContactRelation.none,
      };
}
