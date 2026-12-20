import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/contact.dart';
import '../models/profile.dart';

class ContactsRepository {
  ContactsRepository(this._client);

  final SupabaseClient _client;

  static const _profileColumns =
      'id, username, nom, prenom, telephone, langue, avatar_url, statut, created_at';

  Future<List<Contact>> listMyContacts() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const [];

    final rows = await _client
        .from('contacts')
        .select('id, contact_user_id, statut, created_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false);

    final ids = rows
        .map((r) => r['contact_user_id'] as String)
        .where((id) => id != uid)
        .toSet()
        .toList();
    if (ids.isEmpty) return const [];

    final profiles = await _client
        .from('profiles')
        .select(_profileColumns)
        .inFilter('id', ids);

    final byId = <String, Profile>{
      for (final row in profiles) row['id'] as String: Profile.fromMap(row),
    };

    return rows
        .where((r) => byId.containsKey(r['contact_user_id']))
        .map(
          (r) => Contact(
            id: r['id'] as String,
            contactUserId: r['contact_user_id'] as String,
            statut: (r['statut'] ?? 'en_attente') as String,
            profile: byId[r['contact_user_id']]!,
          ),
        )
        .toList();
  }

  Future<List<Profile>> searchProfiles(String term) async {
    final uid = _client.auth.currentUser?.id;
    final q = term.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final rows = await _client
        .from('profiles')
        .select(_profileColumns)
        .neq('id', uid ?? '')
        .limit(50);

    return rows
        .map((r) => Profile.fromMap(r))
        .where((p) {
          final haystack = [
            p.username,
            p.prenom,
            p.nom,
            p.telephone,
          ].join(' ').toLowerCase();
          return haystack.contains(q);
        })
        .toList();
  }

  Future<void> addContact(String contactUserId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Utilisateur non connecté');
    if (uid == contactUserId) throw ArgumentError('Vous ne pouvez pas vous ajouter vous-même');

    await _client.from('contacts').insert({
      'user_id': uid,
      'contact_user_id': contactUserId,
      'statut': 'en_attente',
    });
  }
}
