# Allo

Appels vocaux sur Internet avec traduction en temps réel, restituée dans la voix clonée de la personne qui parle. Ce dépôt contient l'interface Flutter (Android et iOS) et un **mode démonstration** complet : il se lance sur un émulateur sans backend, sans compte LiveKit et sans configuration Firebase.

> **État de vérification.** Ce code a été écrit sans accès à un SDK Flutter : il n'a **ni été compilé ni exécuté** par son auteur. Les tests sont fournis mais n'ont pas été lancés. Attendez-vous à corriger quelques erreurs de compilation ou de typage au premier `flutter run` (voir « Premier lancement »). Rien dans l'interface ne prétend qu'une intégration réelle fonctionne : les services simulés sont signalés comme tels.

## Direction artistique en bref

*Le fil.* Un trait fin traverse l'écran d'appel : au-dessus, la voix originale en faisceau de traits ivoire ; en dessous, la voix traduite en ambre. Pendant la transcription, la traduction et la préparation de la voix, un segment lumineux traverse le fil. Thème sombre uniquement (appels en poche, la nuit, écrans OLED). Fraunces pour les titres et phrases à lire, Hanken Grotesk pour l'interface. Toutes les valeurs esthétiques sont dans `lib/core/theme/app_theme.dart`.

## Prérequis

- Flutter (canal stable récent) avec Dart 3, un émulateur Android ou un simulateur iOS.
- Une connexion Internet au premier lancement : `google_fonts` télécharge Fraunces et Hanken Grotesk à l'exécution, puis les met en cache. Pour un fonctionnement hors ligne, déclarez les fichiers de police dans `pubspec.yaml` (voir la documentation de `google_fonts`).

## Installation

Ce dossier ne contient ni `android/` ni `ios/`. Créez le projet puis copiez ce dépôt par-dessus :

```bash
flutter create --project-name allo --platforms=android,ios allo
cd allo
# copiez ici lib/, test/, pubspec.yaml, analysis_options.yaml de ce dépôt
rm -f test/widget_test.dart
flutter pub get
dart pub upgrade --tighten   # écrit dans pubspec.yaml les versions réellement résolues
flutter run
```

Les dépendances sont déclarées en `any` : aucune version n'est inventée, c'est `pub` qui choisit des versions compatibles entre elles. Après `--tighten`, versionnez `pubspec.yaml` et `pubspec.lock`.

Dépendances et justification :

| Paquet | Rôle |
|---|---|
| `flutter_riverpod` | état (API `Notifier`) |
| `go_router` | navigation et transitions |
| `google_fonts` | Fraunces et Hanken Grotesk |
| `firebase_core`, `firebase_messaging` | notifications d'appel (non initialisés en démo) |
| `flutter_localizations` | libellés système en français |
| `livekit_client` | **commenté** : à activer à l'intégration LiveKit |

## Lancer la démonstration

```bash
flutter run                                  # parcours complet, services simulés
flutter run --dart-define=ALLO_SKIP_ONBOARDING=true     # démarre sur l'accueil, profil prêt
flutter run --dart-define=ALLO_MIN_RECORD_SECONDS=5     # enregistrement minimal plus court
flutter run --dart-define=ALLO_MIC=denied               # simule un micro refusé
flutter run --dart-define=ALLO_FIREBASE=true            # FCM réel (voir plus bas)
```

Parcours conseillé :

1. **Onboarding** : acceptez le consentement, lisez le texte guidé (le bouton « Terminer » s'active après la durée minimale), écoutez l'aperçu FR / EN / ES, validez.
2. **Accueil** : touchez un appelant pour simuler une notification d'appel. Lucía Ferrer illustre le cas « traduction indisponible ».
3. **Appel entrant** : répondre avec traduction, en audio original, ou refuser.
4. **Appel en cours** : les étapes (écoute, transcription, traduction, préparation, diffusion) défilent seules ; changez la langue FR / EN / ES, coupez le micro, désactivez la traduction ; une coupure suivie d'une reconnexion est simulée vers 40 s.

Ce qui est simulé et signalé comme tel : les niveaux audio (« Niveaux simulés »), l'aperçu vocal (aucun son), la suppression du profil (message honnête : aucune demande serveur), l'appelant, la coupure réseau.

## Lancer en mode réel (backend V3)

```bash
cp .env.example .env
# renseignez SUPABASE_URL, SUPABASE_ANON_KEY et ALLO_API_BASE_URL
flutter pub get
flutter run --dart-define-from-file=.env
```

Le backend FastAPI doit tourner sur l'URL indiquée (par défaut `http://127.0.0.1:8000` sur émulateur Android : `http://10.0.2.2:8000`). Les migrations Supabase doivent être appliquées dans l'ordre `backend/supabase/01_schema.sql`, `02_securite_realtime_storage.sql`, `05_relay_m3.sql`, `04_verifications.sql`, `06_relais_quota_atomique.sql`. Sans `SUPABASE_URL`/`SUPABASE_ANON_KEY`, l'application démarre automatiquement en mode démonstration.

## Architecture

```
lib/
├── main.dart · app.dart
├── core/
│   ├── config/allo_config.dart      réglages --dart-define
│   ├── models/                      language, call_models, voice_models
│   ├── providers.dart               services et statut du profil vocal
│   ├── theme/app_theme.dart         couleurs, espacements, rayons, ombres, durées, typographies, thème Material 3
│   ├── router/                      app_router (routes, transitions), call_coordinator (notification → appel → navigation)
│   ├── services/                    interfaces + simulations (voir ci-dessous)
│   └── utils/                       haptics, formatters, elapsed_clock
├── shared/
│   ├── animations/                  motion (réduction des animations), pressable, reveal
│   └── widgets/                     glyphes, fond, boutons, fil de progression, langue, pastille d'état, avatar, visualiseur, dialogue
├── features/
│   ├── home/ · onboarding/ · incoming_call/ · active_call/
└── data/demo/demo_data.dart
```

Règles tenues : aucun widget n'appelle le réseau ni l'audio ; les écrans parlent à des contrôleurs Riverpod, qui parlent à des interfaces de services ; les écrans d'appel ne naviguent jamais (c'est `CallCoordinator`) ; les animations sont libérées dans `dispose()` et respectent `MediaQuery.disableAnimations`.

## Sécurité et vie privée

- Seule la voix de l'utilisateur est enregistrée, avec un consentement explicite obligatoire (`submitSample` refuse sans lui).
- Aucun échantillon n'est conservé après l'envoi ni écrit dans les logs ; `RecordedSample` ne contient aucun octet audio.
- `deleteProfile` renvoie un `DeletionReceipt` : le message dit si un serveur a confirmé la suppression. La simulation répond `serverConfirmed: false`.

## Remplacer les simulations par les vraies intégrations

Un seul point de bascule : `lib/core/providers.dart`. Faites-le service par service, en gardant l'application utilisable à chaque étape.

1. **Niveaux audio du micro.** Implémentez `AudioLevelSource` (`lib/core/services/audio_service.dart`) : convertissez l'amplitude du micro en valeur 0–1 émise 20 à 30 fois par seconde. Avec le paquet `record`, `AudioRecorder.onAmplitudeChanged(...)` fournit une amplitude en dBFS ; une conversion simple est `((db + 60) / 60).clamp(0.0, 1.0)`. Vérifiez l'API de la version résolue. `isSimulated` doit renvoyer `false` : la mention « simulés » disparaît alors d'elle-même.
2. **Profil vocal.** Écrivez un `VoiceProfileService` réel : demande de permission micro, enregistrement (fichier temporaire supprimé après envoi), envoi à votre backend avec le jeton de l'utilisateur et la preuve de consentement, lecture du statut, suppression. Renvoyez `serverConfirmed: true` uniquement si le serveur l'a confirmé.
3. **Aperçu vocal.** Un `VoicePreviewService` réel récupère l'audio synthétisé par votre moteur de voix pour chaque langue et le joue (`play` émet la position, annuler l'abonnement met en pause).
4. **Appel (LiveKit).** Activez `livekit_client` dans `pubspec.yaml`, puis complétez `LiveKitCallService` (`lib/core/services/livekit_call_service.dart`, étapes détaillées dans le fichier). Le jeton d'accès doit venir de votre backend, jamais de l'application. Les états du pipeline (`transcribing`, `translating`…) doivent être publiés par votre agent serveur et reflétés dans `snapshots`. Prévoyez les permissions micro (`RECORD_AUDIO` sur Android, `NSMicrophoneUsageDescription` sur iOS) et le mode audio en arrière-plan.
5. **Notifications d'appel.** `FcmNotificationService` (activé par `ALLO_FIREBASE=true`) normalise les messages `data` en `IncomingCall` (format dans `parseIncomingCallPayload`). Ajoutez `google-services.json` et `GoogleService-Info.plist`.

   **Une notification FCM seule n'affiche pas d'écran d'appel plein écran natif.** Il reste du travail natif :
   - *Android* : message FCM de priorité haute, notification avec « full-screen intent » (permission `USE_FULL_SCREEN_INTENT`, soumise à restrictions récentes) ou intégration `ConnectionService` / Telecom ; le gestionnaire d'arrière-plan `alloFirebaseBackgroundHandler` est le point d'entrée.
   - *iOS* : notification VoIP PushKit et CallKit (l'appel doit être déclaré à CallKit dès réception de la notification). Les notifications FCM ordinaires ne suffisent pas.
   - Des paquets existent pour CallKit/ConnectionService (par exemple `flutter_callkit_incoming`) : évaluez-les, je ne les ai pas vérifiés.

## Premier lancement : où regarder si ça ne compile pas

- Versions : si `pub` résout des API différentes de celles utilisées (Riverpod, go_router, google_fonts), les points sensibles sont `NotifierProvider.autoDispose`, `PopScope.onPopInvokedWithResult` et `GoogleFonts.getFont`.
- `flutter analyze` doit signaler le moindre import manquant ou type incorrect.
- Le thème est volontairement construit sans `dialogTheme` ni `cardTheme`, dont le type a changé selon les versions de Flutter.

## Tests

```bash
flutter test
```

- `test/services_test.dart` : charge FCM, niveaux simulés, profil vocal (consentement, suppression honnête, chronomètre), aperçu, scénario d'appel complet avec coupure et reconnexion.
- `test/widgets_test.dart` : sélecteur de langue, pastille d'état, écran d'appel entrant (les trois actions), écran d'appel en cours (micro, traduction, haut-parleur, langue, raccrochage).
- `test/onboarding_flow_test.dart` : onboarding de bout en bout, permission micro refusée.

Les tests injectent une horloge manuelle (`ManualClock`) et désactivent polices réseau et haptique (`test/test_utils.dart`).
