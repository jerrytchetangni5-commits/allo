/// Configuration de l'application mobile Allo.
///
/// Les valeurs sont fournies au build via `--dart-define` (voir `run_dev.ps1`).
/// Aucune clé ne doit être écrite en dur dans ce fichier ni commitée dans git.
class AppConfig {
  const AppConfig._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Adresse du relais FastAPI.
  /// - Émulateur Android : http://10.0.2.2:8000
  /// - Téléphone physique : `http://<IP_DE_TA_MACHINE>:8000`
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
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
