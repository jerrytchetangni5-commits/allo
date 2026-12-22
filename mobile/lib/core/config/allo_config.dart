/// Réglages de compilation d'Allo, tous passés par `--dart-define`.
/// Aucun secret n'a sa place ici.
abstract final class AlloConfig {
  /// `--dart-define=ALLO_FIREBASE=true` : active Firebase Cloud Messaging réel.
  /// Nécessite google-services.json (Android) et GoogleService-Info.plist (iOS).
  static const bool useFirebase = bool.fromEnvironment('ALLO_FIREBASE');

  /// `--dart-define=ALLO_MIC=denied` : simule un refus de permission micro
  /// dans le mode démonstration (défaut : `granted`).
  static const String demoMicPermission =
      String.fromEnvironment('ALLO_MIC', defaultValue: 'granted');

  /// `--dart-define=ALLO_SKIP_ONBOARDING=true` : démarre sur l'accueil avec
  /// un profil vocal simulé déjà prêt.
  static const bool skipOnboarding =
      bool.fromEnvironment('ALLO_SKIP_ONBOARDING');

  /// Durée minimale d'enregistrement avant de pouvoir terminer.
  /// `--dart-define=ALLO_MIN_RECORD_SECONDS=5` pour accélérer les essais.
  static const int minRecordingSeconds =
      int.fromEnvironment('ALLO_MIN_RECORD_SECONDS', defaultValue: 12);

  /// `--dart-define=ALLO_MOCK_AUDIO=true` : revient aux niveaux et à l'aperçu
  /// simulés (utile sur un appareil sans micro). Par défaut, micro et lecture
  /// réels : c'est le comportement attendu de l'application.
  static const bool mockAudio = bool.fromEnvironment('ALLO_MOCK_AUDIO');

  /// Appel réel : URL du serveur LiveKit, jeton de salle et nom de la salle.
  ///
  /// Le jeton est à durée limitée et se fabrique côté serveur ; en
  /// développement il vient de `scripts/dev-tokens.py`. Rien de tout cela ne
  /// doit être livré dans une version publique : sans ces valeurs, l'app reste
  /// en mode démonstration.
  static const String livekitUrl =
      String.fromEnvironment('ALLO_LIVEKIT_URL');
  static const String livekitToken =
      String.fromEnvironment('ALLO_LIVEKIT_TOKEN');
  static const String livekitRoom = String.fromEnvironment('ALLO_ROOM');

  /// Service d'appel du reseau (backend FastAPI) : signalisation, liste des
  /// correspondants en ligne, acces LiveKit. Vide = pas d'appel reseau.
  ///
  /// `--dart-define=ALLO_API_URL=http://192.168.1.20:8000` en developpement.
  static const String apiUrl = String.fromEnvironment('ALLO_API_URL');

  /// Vrai si l'application peut appeler d'autres appareils (service d'appel).
  static bool get networkCalls => apiUrl.trim().isNotEmpty;

  /// Interlocuteur affiché pour l'appel de test.
  static const String testPeerName =
      String.fromEnvironment('ALLO_PEER_NAME', defaultValue: 'Mateo Alvarez');

  /// Vrai si un vrai appel est possible (serveur + jeton fournis).
  static bool get realCalls =>
      livekitUrl.trim().isNotEmpty && livekitToken.trim().isNotEmpty;
}
