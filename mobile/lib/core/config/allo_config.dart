/// Réglages de compilation d'Allo, tous passés par `--dart-define`.
/// Aucun secret n'a sa place ici.
abstract final class AlloConfig {
  /// `--dart-define=ALLO_REAL_CALLS=true` : utilise le vrai service LiveKit
  /// au lieu de l'appel simulé. Exige ALLO_API_BASE et un jeton utilisateur.
  static const bool realCalls = bool.fromEnvironment('ALLO_REAL_CALLS');

  /// Adresse du relais FastAPI, par exemple `http://192.168.1.20:8001`.
  static const String apiBaseUrl =
      String.fromEnvironment('ALLO_API_BASE', defaultValue: '');

  /// Jeton de test passé à la compilation, en attendant l'écran de connexion.
  /// Ne jamais livrer un binaire avec cette valeur : elle est lisible dans l'APK.
  static const String debugAuthToken =
      String.fromEnvironment('ALLO_AUTH_TOKEN', defaultValue: '');

  /// `--dart-define=ALLO_TEST_CALL_ID=<uuid>` : raccourci de développement.
  /// Au lancement, l'application entre directement dans cet appel sans passer
  /// par l'écran « appel entrant ». À retirer une fois le flux réel câblé.
  static const String testCallId =
      String.fromEnvironment('ALLO_TEST_CALL_ID', defaultValue: '');

  /// Vrai si un appel réel est possible (service + adresse + jeton).
  static bool get canMakeRealCalls =>
      realCalls && apiBaseUrl.isNotEmpty && debugAuthToken.isNotEmpty;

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
}
