import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'package:allo/core/constants/supabase_schema.dart';
import 'package:allo/core/errors/app_failure.dart';
import 'package:allo/core/services/supabase_errors.dart';
import 'package:allo/data/demo/demo_backend.dart';
import 'package:allo/features/contacts/models/contact_dto.dart';
import 'package:allo/shared/models/contact.dart';

/// Contacts de l'utilisateur. La recherche d'utilisateurs inconnus n'existe
/// pas : aucune route n'est définie, et elle ne doit pas être simulée.
abstract class ContactsRepository {
  bool get isSimulated;

  Future<List<Contact>> fetchContacts();
}

class DemoContactsRepository implements ContactsRepository {
  DemoContactsRepository(this._backend);

  final DemoBackend _backend;

  @override
  bool get isSimulated => true;

  @override
  Future<List<Contact>> fetchContacts() => _backend.fetchContacts();
}

/// Supabase PostgreSQL : lit les liens acceptés de la table `contacts` de
/// l'utilisateur, puis les profils correspondants.
class SupabaseContactsRepository implements ContactsRepository {
  SupabaseContactsRepository(this._client);

  final sb.SupabaseClient _client;

  @override
  bool get isSimulated => false;

  @override
  Future<List<Contact>> fetchContacts() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw AppFailure.unauthorized();
    try {
      final links = await _client
          .from(SupabaseSchema.contactsTable)
          .select(SupabaseSchema.contactUserId)
          .eq(SupabaseSchema.contactOwnerId, uid)
          .eq(SupabaseSchema.contactStatut, SupabaseSchema.contactStatusAccepted);
      final ids = links
          .map((row) => row[SupabaseSchema.contactUserId]?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      if (ids.isEmpty) return const <Contact>[];
      final rows = await _client
          .from(SupabaseSchema.profilesTable)
          .select()
          .inFilter(SupabaseSchema.profileId, ids);
      final contacts = rows.map(ContactDto.fromProfileRow).toList()
        ..sort((a, b) =>
            a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
      return contacts;
    } catch (error) {
      throw mapSupabaseError(error);
    }
  }
}
