import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/profile.dart';
import '../../services/contacts_repository.dart';

class ContactsTab extends StatefulWidget {
  const ContactsTab({super.key});

  @override
  State<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends State<ContactsTab> {
  late final ContactsRepository _repo;
  final _searchController = TextEditingController();

  List<dynamic> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = ContactsRepository(Supabase.instance.client);
    _load();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final contacts = await _repo.listMyContacts();
      if (!mounted) return;
      setState(() {
        _items = contacts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _onSearchChanged() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) {
      await _load();
      return;
    }
    setState(() => _loading = true);
    try {
      final profiles = await _repo.searchProfiles(q);
      if (!mounted) return;
      setState(() {
        _items = profiles;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              labelText: 'Rechercher un contact',
              hintText: 'nom, identifiant ou téléphone',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? const Center(child: Text('Aucun résultat'))
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final item = _items[i];
                        if (item is Profile) return _buildSearchResult(item);
                        return _buildContact(item);
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildContact(dynamic contact) {
    final profile = contact.profile as Profile;
    final online = profile.statut == 'en_ligne';
    return ListTile(
      leading: CircleAvatar(
        child: Text(_initials(profile.displayName)),
      ),
      title: Text(profile.displayName),
      subtitle: Text('@${profile.username} · ${profile.langue}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.circle,
            size: 10,
            color: online ? Colors.green : Colors.grey,
          ),
          const SizedBox(width: 8),
          Chip(
            label: Text(contact.statut),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResult(Profile profile) {
    return ListTile(
      leading: CircleAvatar(child: Text(_initials(profile.displayName))),
      title: Text(profile.displayName),
      subtitle: Text('@${profile.username} · ${profile.langue}'),
      trailing: FilledButton.tonal(
        onPressed: () async {
          try {
            await _repo.addContact(profile.id);
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Demande envoyée à ${profile.displayName}')),
            );
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
            );
          }
        },
        child: const Text('Ajouter'),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.first.toUpperCase();
    return (parts.first.characters.first + parts.last.characters.first)
        .toUpperCase();
  }
}
