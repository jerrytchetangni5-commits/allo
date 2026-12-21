import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/auth_service.dart';
import '../../services/profile_repository.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late final ProfileRepository _profiles;
  late final AuthService _auth;

  @override
  void initState() {
    super.initState();
    final client = Supabase.instance.client;
    _profiles = ProfileRepository(client);
    _auth = AuthService(client);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _profiles.getMyProfile(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text('Erreur: ${snapshot.error}'));
        }
        final profile = snapshot.data;
        final email = Supabase.instance.client.auth.currentUser?.email ?? '';

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const CircleAvatar(radius: 40, child: Icon(Icons.person, size: 40)),
            const SizedBox(height: 12),
            Text(
              profile?.displayName ?? 'Profil',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(email, textAlign: TextAlign.center),
            const Divider(height: 32),
            ListTile(
              leading: const Icon(Icons.language),
              title: const Text('Langue'),
              trailing: Text(profile?.langue ?? 'fr'),
            ),
            ListTile(
              leading: const Icon(Icons.circle),
              title: const Text('Statut'),
              trailing: Text(profile?.statut ?? 'hors_ligne'),
            ),
            ListTile(
              leading: const Icon(Icons.phonelink_setup),
              title: const Text('ID utilisateur'),
              subtitle: Text(profile?.id ?? ''),
            ),
            const SizedBox(height: 24),
            FilledButton.tonalIcon(
              onPressed: () async {
                await _profiles.updateStatus('hors_ligne');
                await _auth.signOut();
              },
              icon: const Icon(Icons.logout),
              label: const Text('Se déconnecter'),
            ),
          ],
        );
      },
    );
  }
}
