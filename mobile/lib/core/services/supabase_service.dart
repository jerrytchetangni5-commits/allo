import 'package:supabase_flutter/supabase_flutter.dart';

/// Point d'accès unique à Supabase (Auth, PostgreSQL, Realtime, Storage).
/// Il n'existe qu'UNE initialisation et UN client dans toute l'application :
/// les repositories reçoivent ce service, ils n'appellent jamais
/// `Supabase.initialize` eux-mêmes.
class SupabaseService {
  SupabaseService._(this.client);

  final SupabaseClient client;

  /// À appeler une seule fois, dans `main()`, en mode réel uniquement.
  static Future<SupabaseService> initialize({
    required String url,
    required String anonKey,
  }) async {
    await Supabase.initialize(url: url, anonKey: anonKey);
    return SupabaseService._(Supabase.instance.client);
  }

  /// Jeton d'accès de la session courante, transmis au relais FastAPI.
  String? get accessToken => client.auth.currentSession?.accessToken;

  String? get userId => client.auth.currentUser?.id;

  /// URL signée à durée limitée d'un fichier d'un bucket PRIVÉ. Aucun lien
  /// public permanent n'est jamais produit.
  Future<String> signedUrl(String bucket, String path, int seconds) {
    return client.storage.from(bucket).createSignedUrl(path, seconds);
  }
}
