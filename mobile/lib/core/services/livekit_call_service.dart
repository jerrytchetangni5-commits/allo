import 'package:allo/core/services/call_service.dart';

/// EMPLACEMENT de l'implémentation LiveKit de [CallService]. Rien n'est
/// connecté : tant que les méthodes ne sont pas écrites, toute utilisation
/// échoue explicitement plutôt que de simuler un appel.
///
/// Étapes d'intégration (détail dans le README) :
///  1. activer `livekit_client` dans pubspec.yaml ;
///  2. obtenir de votre backend l'URL du serveur et un jeton d'accès à durée
///     limitée pour la salle de l'appel (jamais de secret dans l'application) ;
///  3. `acceptCall` : créer la `Room`, se connecter, publier le micro ;
///  4. `setMicrophoneMuted` / `setSpeakerEnabled` : piloter la piste locale et
///     la sortie audio ;
///  5. traduction : l'agent côté serveur publie la piste « voix traduite » ;
///     `setTranslationEnabled` et `setTargetLanguage` envoient une commande à
///     cet agent (canal de données) et `snapshots` reflète ses états ;
///  6. `originalLevels` / `translatedLevels` : alimenter deux
///     `AudioLevelSource` à partir des niveaux des pistes reçues ;
///  7. `hangUp` : quitter la salle et libérer les pistes.
class LiveKitCallService implements CallService {
  @override
  bool get isSimulated => false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'LiveKitCallService : "${invocation.memberName}" n\'est pas encore '
      'implémenté. Voir les étapes d\'intégration dans ce fichier.',
    );
  }
}
