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
}
