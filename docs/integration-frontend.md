# Intégration des deux applications Flutter

Date : 21/12/2026. Etat : analyse faite, exécution à faire.

## Constat

Deux applications Flutter coexistent à la racine du dépôt :

| Dossier | Package pubspec | Fichiers Dart | Contenu | Propriétaire |
|---|---|---|---|---|
| `mobile/` | **`allo`** | 51 | onboarding vocal, appel entrant, appel en cours, contrôles audio, bandeau IA, sonneries, service LiveKit | M5 |
| `frontend/` | **`allo`** | 23 | auth, chat, contacts, historique, réglages, messages vocaux | M4 |

**Les deux déclarent le même nom de package (`allo`)** : tous les imports sont
`package:allo/...` de part et d'autre. Il n'y a donc **aucun renommage d'import** à faire.
C'est la découverte qui rend la fusion simple.

## Cible

```
frontend/                     <- l'application unique du livrable (§1.3)
├── lib/
│   ├── main.dart             <- point d'entrée unique
│   ├── app.dart              <- routeur + thème
│   ├── config/               <- app_config (M4) + allo_config (M5)
│   ├── core/                 <- socle repris de mobile/ (thème, providers, modèles d'appel)
│   ├── models/               <- modèles sociaux de M4 (contact, conversation, message…)
│   ├── services/             <- services de M4 (api, auth, chat, contacts…) + ceux de M5
│   ├── features/
│   │   ├── auth/             <- M4
│   │   ├── chat/             <- M4
│   │   ├── contacts/         <- M4
│   │   ├── history/          <- M4
│   │   ├── settings/         <- M4
│   │   ├── onboarding/       <- M5
│   │   ├── incoming_call/    <- M5
│   │   ├── active_call/      <- M5
│   │   └── home/             <- à fusionner (voir collision C1)
│   └── shared/               <- widgets et animations communs (M5)
└── android/                  <- applicationId à choisir (voir C4)
```

À la fin, `mobile/` est supprimé. `docs/rapport_projet.pdf` documente cette structure.

## Collisions à traiter

| # | Collision | Décision proposée |
|---|---|---|
| **C1** | Deux écrans d'accueil : `mobile/lib/features/home/screens/home_screen.dart` et `frontend/lib/features/home/home_screen.dart` | Garder celui de M4 (il porte les 4 onglets Contacts / Chats / Historique / Paramètres exigés par le §2.2) et y greffer l'accès à l'onboarding vocal et les boutons d'appel de test |
| **C2** | Deux systèmes de dépendances/services : `mobile/lib/core/providers.dart` (Riverpod) vs `frontend/lib/services/*` (repositories) | Conserver Riverpod comme unique mécanisme d'injection ; envelopper les repositories de M4 dans des `Provider` plutôt que d'appeler les singletons |
| **C3** | Modèles potentiellement dupliqués : `Contact`, `Call`, `Language` existent des deux côtés | Un seul modèle par notion ; garder celui de `mobile/lib/core/models/` pour l'appel, celui de `frontend/lib/models/` pour le social, et supprimer les doublons |
| **C4** | Deux `applicationId` Android : `com.voicestudio.mobile` et `com.allo.allo` | Garder **`com.allo.allo`** (cohérent avec le produit et avec `frontend/`) ; réinstaller l'app sur le téléphone |
| **C5** | Dépendances : `mobile` a `record`, `audioplayers`, `livekit_client`, `http`, `just_audio` ; `frontend` a ses propres paquets | Fusionner les deux `pubspec.yaml` en gardant les versions les plus récentes compatibles, puis `flutter pub get` |
| **C6** | Deux thèmes (`mobile/lib/core/theme/app_theme.dart`, styles de `frontend`) | Garder le thème de `mobile` (322 lignes, tokens nommés) et adapter les écrans de M4 |

## Ordre d'exécution

1. Fusionner les `pubspec.yaml`, résoudre, `flutter pub get`
2. Copier dans `frontend/lib/` : `core/` (sauf `config/`), `shared/`, `features/onboarding`, `features/incoming_call`, `features/active_call`, `data/`
3. Fusionner `allo_config.dart` et `app_config.dart` en un seul fichier de configuration
4. Raccorder le routeur : ajouter `/onboarding`, `/incoming`, `/call` aux routes existantes
5. Fusionner C1 : ajouter l'entrée onboarding et les appels de test dans l'accueil de M4
6. Envelopper les repositories de M4 en `Provider` (C2)
7. `flutter analyze` puis `flutter test` jusqu'à zéro erreur
8. `flutter build apk --debug` et installation sur l'appareil
9. Supprimer `mobile/` du dépôt

## Vérifications à chaque étape

- `flutter analyze` : 0 erreur
- `flutter test` : les 33 tests de `mobile` doivent continuer de passer
- l'app installée porte le même identifiant qu'avant l'étape 8 (sinon deux applis sur le téléphone)
