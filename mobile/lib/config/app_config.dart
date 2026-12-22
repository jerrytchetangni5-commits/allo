/// Configuration de l'application mobile Allo.
///
/// Les valeurs sont fournies au build via `--dart-define` (voir `run_dev.ps1`).
/// Aucune clé ne doit être écrite en dur dans ce fichier ni commitée dans git.
class AppConfig {
  const AppConfig._();

  // Valeurs par défaut : le projet Supabase de l'équipe et sa clé *publique*
  // (celle qui est faite pour être embarquée dans l'application). La clé secrète,
  // elle, ne doit jamais figurer ici : elle reste côté backend.
  // On peut toujours surcharger au build avec --dart-define.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://unifsjiijuzwvpadslbu.supabase.co',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_qQxDTXLTKuIC25J8jguyFw_eRtKb61A',
  );

  /// Adresse du relais FastAPI.
  /// - Émulateur Android : http://10.0.2.2:8000
  /// - Téléphone physique : `http://<IP_DE_TA_MACHINE>:8000`
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.100.9:8001',
  );

  static bool get hasSupabaseConfig =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  static List<String> get missingKeys {
    final missing = <String>[];
    if (supabaseUrl.trim().isEmpty) missing.add('SUPABASE_URL');
    if (supabaseAnonKey.trim().isEmpty) missing.add('SUPABASE_ANON_KEY');
    return missing;
  }
}
