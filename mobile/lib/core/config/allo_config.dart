/// Réglages de compilation d'Allo, tous passés par `--dart-define`
/// (ou `--dart-define-from-file=.env`). Aucun secret n'a sa place ici.
abstract final class AlloConfig {
  // --- Voix & Appels (Membre 5) -------------------------------------------

  /// `--dart-define=ALLO_FIREBASE=true` : active Firebase Cloud Messaging réel.
  /// Nécessite google-services.json (Android) et GoogleService-Info.plist (iOS).
  static const bool useFirebase = bool.fromEnvironment('ALLO_FIREBASE');

  /// `--dart-define=ALLO_MIC=denied` : simule un refus de permission micro
  /// dans le parcours vocal de démonstration (défaut : `granted`).
  static const String demoMicPermission =
      String.fromEnvironment('ALLO_MIC', defaultValue: 'granted');

  /// `--dart-define=ALLO_SKIP_ONBOARDING=true` : les nouveaux comptes de
  /// démonstration n'ont pas à passer par l'onboarding vocal.
  static const bool skipOnboarding =
      bool.fromEnvironment('ALLO_SKIP_ONBOARDING');

  /// Durée minimale d'enregistrement du profil vocal avant de pouvoir terminer.
  static const int minRecordingSeconds =
      int.fromEnvironment('ALLO_MIN_RECORD_SECONDS', defaultValue: 12);

  // --- Social & Chat (Membre 4) -------------------------------------------

  /// URL du projet Supabase. Vide : mode démonstration.
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Clé « anon » (publique par conception, protégée par les règles RLS).
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// URL du relais FastAPI, sans « / » final. Nécessaire aux notes vocales
  /// et à la suppression du profil vocal.
  static const String apiBaseUrl = String.fromEnvironment('ALLO_API_BASE_URL');

  /// `--dart-define=ALLO_FORCE_DEMO=true` : démonstration même si Supabase est configuré.
  static const bool forceDemo = bool.fromEnvironment('ALLO_FORCE_DEMO');

  /// Mode démonstration : données fictives, aucun accès réseau.
  static bool get isDemo =>
      forceDemo || supabaseUrl.isEmpty || supabaseAnonKey.isEmpty;

  /// Le relais FastAPI est-il configuré ?
  static bool get hasRelayApi => apiBaseUrl.isNotEmpty;


  // --- Appels reels (signalisation + LiveKit) ------------------------------

  /// Service d'appel du reseau (backend FastAPI) : signalisation, presence,
  /// acces LiveKit. Vide = pas d'appel reel.
  static const String apiUrl = String.fromEnvironment('ALLO_API_URL');

  /// Vrai si l'application peut appeler d'autres appareils.
  static bool get networkCalls => apiUrl.trim().isNotEmpty;

  /// Appel avec un acces LiveKit fixe (essai local sans backend).
  static const String livekitUrl = String.fromEnvironment('ALLO_LIVEKIT_URL');
  static const String livekitToken =
      String.fromEnvironment('ALLO_LIVEKIT_TOKEN');
  static const String livekitRoom = String.fromEnvironment('ALLO_LIVEKIT_ROOM');

  /// Vrai si un jeton fixe est fourni a la compilation.
  static bool get realCalls =>
      livekitUrl.trim().isNotEmpty && livekitToken.trim().isNotEmpty;

  /// Interlocuteur affiche pour l'appel de test.
  static const String testPeerName =
      String.fromEnvironment('ALLO_PEER_NAME', defaultValue: 'Mateo Alvarez');

  /// Longueur minimale du mot de passe côté application. À aligner sur la
  /// configuration Supabase Auth.
  static const int minPasswordLength = 8;

  /// Durée maximale d'une note vocale (arrêt et envoi automatiques).
  static const int maxVoiceNoteSeconds = 180;

  /// En dessous de cette durée, l'enregistrement est jeté (appui involontaire).
  static const int minVoiceNoteMilliseconds = 800;

  /// Durée de validité des URL signées des fichiers audio privés.
  static const int signedUrlSeconds = 1800;
}
