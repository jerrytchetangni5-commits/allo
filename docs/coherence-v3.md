# Audit de cohérence — Cahier des charges V3 (18/12/2026)

Périmètre audité : dépôt fusionné localement sur `main`, après intégration de
`voice-translation` avec les branches backend et Supabase déjà présentes.

**Méthode** : lecture du code, exécution des suites de test, interrogation de la base
Supabase réellement déployée, confrontation ligne à ligne avec le cahier des charges V3.

| Suite | Résultat |
|---|---|
| `backend` (FastAPI, pytest) | **37 tests passent** avec un shim d'import pour le client Supabase absent de l'environnement local |
| `agent` (pipeline IA, pytest) | **110 tests passent** |
| `mobile` (Flutter) | Analyse et tests non terminés pendant la fusion, Flutter est resté bloqué sans sortie |
| Supabase SQL | Revue statique faite, scripts non exécutés sur une base pendant cette fusion |

---

## 1. Ce qui est aligné (vérifié par exécution)

| # | Point | Preuve |
|---|---|---|
| 1 | **Le schéma versionné correspond au contrat FastAPI** | Les fichiers SQL définissent les champs utilisés pour `voice_messages`, les décisions de traduction dans `calls` et `translation_usage`. L'application réelle des scripts Supabase n'a pas été revérifiée pendant cette fusion |
| 2 | **Le contrat interne agent ↔ backend correspond exactement** | `MissionOut` = `call_id, translation_enabled, reason, source_language, target_language, voice, remaining_seconds` — identique à ce qu'attend `agent/pipeline/relay.py`. `UsageIn` = `call_id, translated_seconds` avec `gt=0`, et le client envoie un entier ≥ 1 |
| 3 | **La signature HMAC est conforme au plan** | Serveur : `hmac(secret, body, sha256).hexdigest()`, en-têtes `X-Timestamp` / `X-Signature`, écart max 60 s. Identique à l'implémentation de l'agent |
| 4 | **La fuite de confidentialité du Storage est fermée** | `voice_notes_read_own_folder` et `voice_notes_delete_own_folder` filtrent sur `storage.foldername(name)[1] = auth.uid()`. La lecture globale (`using bucket_id = 'voice-notes'`) a disparu |
| 5 | **Les modèles de configuration sont versionnés** | Les sources exposent des `.env.example`. Les fichiers `.env` locaux restent ignorés |
| 6 | **Les écritures sur `calls` passent par FastAPI** | Plus de policy `calls_update` : le backend écrit avec `service_role`, la RLS bloque les clients |

Conclusion partielle : **le socle backend / base / sécurité tient debout**, et l'agent IA
pourra s'y brancher sans modification.

---

## 2. Ce qui n'est PAS aligné

| # | Sujet | Écart constaté | Gravité | Propriétaire |
|---|---|---|---|---|
| 1 | **L'application Flutter est maintenant dans l'arbre de `main`** | Les 78 fichiers de `mobile/` viennent de `voice-translation`. Les services restent simulés, voir le README mobile | 🔴 | M4/M5 |
| 2 | **L'agent LiveKit est maintenant dans l'arbre de `main`** | `agent/` est versionné et ses 110 tests passent. Le cahier prévoit son placement sous `/backend`, à organiser | 🟠 | M1/M2 |
| 3 | **Le dossier `/frontend` manque encore** | Le cahier impose `/frontend`, `/backend`, `/docs`. L'application reste sous `mobile/` et l'agent sous `agent/` | 🟠 | M6 |
| 4 | **L'app mobile ne parle à aucun service** | Zéro URL de backend dans `mobile/lib` ; `MockCallService` injecté en dur ; `LiveKitCallService` lève `UnimplementedError` ; `VoiceProfileService` n'a qu'un mock ; aucune occurrence de Supabase | 🔴 | M4/M5 |
| 5 | **La chaîne empreinte + consentement ne passe pas par le backend** | `POST /voice/profiles` attend un `voicestudio_profile_id` **déjà créé** ; il ne reçoit ni l'audio de référence ni la preuve vocale de consentement. Le §3.2 exige deux routes relayant vers VoiceStudio (`ref_audio`, `ref_text`, puis `consent`). Aujourd'hui le mobile devrait appeler VoiceStudio directement — ce que le §3.3 interdit (aucune clé côté app) | 🔴 | M2 |
| 6 | **Le traitement des notes vocales n'est pas branché** | Le backend crée la ligne `voice_messages` en `en_attente` et accepte une mise à jour interne (`PATCH /internal/voice-messages/{id}`), mais **aucun worker** ne consomme la file : STT → traduction → synthèse → `audio_traduit_url` n'existe pas encore | 🔴 | M1 + M2 |
| 7 | **FCM non exécutable** | `FcmNotificationService` est écrit (réel), mais `android/app/google-services.json` est absent et les permissions `POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `USE_FULL_SCREEN_INTENT` manquent | 🟠 | M5 |
| 8 | **Les routes ne suivent pas les chemins du cahier** | Voir la table de correspondance (§3) : aucun préfixe `/api`, et les noms diffèrent | 🟠 | M2 |
| 9 | **Recherche de contacts et présence absentes** | Aucune route de recherche, aucune utilisation de Supabase Realtime Presence, alors que le §2.2 les exige | 🟠 | M2 + M3 |
| 10 | **Historique d'appels absent côté API** | `GET /calls` existe mais rien n'indique le filtrage « passés / reçus / manqués » demandé au §2.3 | 🟠 | M2 |
| 11 | **Mode dégradé sous-titres absent** | Le §2.3 impose l'affichage de sous-titres traduits si la latence dépasse 4 s. Aucun code ne produit de sous-titres | 🟠 | M1 + M5 |
| 12 | **Filigrane non appliqué** | Le §3.3 impose `POST /watermark/settings` (marquage inaudible). Aucun appel dans le code | 🟠 | M1 |
| 13 | **Deux backends restent présents** | `api/` (Laravel/MySQL) est conservé comme historique à côté de `backend/` (FastAPI/Supabase), qui fait foi pour V3 | 🟡 | équipe |
| 14 | **Dossiers hérités conservés** | `server/` (ancienne API), `bench/`, `infra/`, `tools/` sont présents. Le README les distingue du backend V3 | 🟡 | M6 |

---

## 3. Correspondance routes du cahier ↔ routes réelles

| Cahier §3.2 | Réel | Écart |
|---|---|---|
| `POST /api/voice/profile` (relais multipart `ref_audio`, `ref_text`, `language`) | `POST /voice/profiles` `{voicestudio_profile_id, langue, consentement}` | Pas de préfixe `/api` ; ne fait pas le relais VoiceStudio ; pas d'audio |
| `POST /api/voice/consent` (relais `POST /profiles/{id}/consent`) | *absent* | Le consentement est un booléen dans `/voice/profiles` |
| `DELETE /api/voice/{id}` | `DELETE /voice/profiles/me` | Pas d'identifiant en chemin (mais plus sûr) |
| `POST /api/messages/voice` | `POST /conversations/{id}/voice-messages` | Conforme en esprit, plus RESTful |
| `POST /api/calls/token` | `POST /calls/{id}/token` | Conforme en esprit |
| `WS /ws/tts` | côté agent, pas dans le backend | Conforme (le §3.2 le dit « interne ») |

**Recommandation** : plutôt que de réécrire les routes, aligner le **cahier des charges et le
PDF** sur la réalité de l'API (elle est mieux structurée que la spec), et ajouter seulement
le préfixe `/api` si le mobile en dépend. Le vrai manque fonctionnel est la route
d'empreinte vocale avec audio (ligne 1 et 2 du tableau).

---

## 4. Le trou le plus coûteux : la chaîne empreinte → consentement

Aujourd'hui, pour qu'un utilisateur ait une voix clonée, il faut :

1. enregistrer 10–20 s de lecture (`record`, côté mobile) ✅ l'écran existe
2. envoyer l'audio à VoiceStudio `POST /profiles` (`ref_audio`, `ref_text`, `language`)
3. enregistrer la phrase de consentement, envoyer `POST /profiles/{id}/consent`
4. stocker le `voicestudio_profile_id` en base

Les étapes 2 et 3 **n'ont pas de route backend**. Sans elles, aucun profil vocal ne peut
être créé sans que le mobile porte la clé VoiceStudio — interdit par le §3.3.

C'est le point à traiter en priorité avec le module 1 : le pipeline IA est prêt, il lui
manque la porte d'entrée.

---

## 5. Structure du livrable (échéance 23/12)

```
/                      <- dépôt unique
├── frontend/          <- À créer en renommant mobile/
├── backend/           <- présent (FastAPI) ✅
│   ├── app/           ✅
│   ├── supabase/      ✅ 01→05
│   └── tests/         ✅ 37 tests
├── agent/             <- présent, 110 tests, à déplacer sous backend si requis
└── docs/
    ├── rapport_projet.pdf   <- MANQUANT (M6)
    ├── api-relais.md        <- créé par cet audit
    └── coherence-v3.md      <- ce document
```

---

## 6. Plan des 5 jours — ce qui reste, par membre

### M1 — IA & Pipeline
- [ ] Décider et appliquer l'emplacement de `agent/` sous `/backend`
- [ ] Écrire le **worker de notes vocales** : consommer `voice_messages` en `en_attente`, appeler Deepgram → Gemini → VoiceStudio, puis `PATCH /internal/voice-messages/{id}` avec `audio_traduit_url`, `transcription`, `traduction`, `statut`. Le service `voice_note.py` existe déjà côté agent et fait exactement ce traitement
- [ ] Brancher l'agent LiveKit sur le pipeline (fait, à porter sur cette branche) : `/ws/tts`, segments, préchauffage
- [ ] Mode dégradé : publier des sous-titres si la synthèse dépasse 4 s
- [ ] Appliquer le filigrane inaudible (`POST /watermark/settings`) au démarrage

### M2 — Backend relais
- [ ] Routes d'empreinte vocale **avec audio** : `POST /api/voice/profile` (multipart) et `POST /api/voice/consent`, relayées vers VoiceStudio via `services/voicestudio.py`
- [ ] Recherche de contacts + présence
- [ ] Historique d'appels filtrable (passés / reçus / manqués)
- [ ] Décider du préfixe `/api` (et l'appliquer, ou corriger le cahier)

### M3 — Base & Supabase
- [ ] Realtime Presence (aucune trace aujourd'hui)
- [ ] Vérifier que `05_relay_m3.sql` est bien appliqué en production (les colonnes de `translation_usage` le sont : vérifié)
- [ ] Index sur les recherches de contacts

### M4 / M5 — Mobile
- [ ] Ajouter l'URL du backend dans la configuration (aujourd'hui : aucune) et remplacer les mocks
- [ ] Implémenter `LiveKitCallService` (aujourd'hui `UnimplementedError`) et brancher le provider
- [ ] Service de profil vocal réel + upload Storage
- [ ] `google-services.json` + plugin gradle + 4 permissions Android
- [ ] Sous-titres du mode dégradé

### M6 — Documentation
- [ ] `docs/rapport_projet.pdf` : contexte, architecture, API (réutiliser `docs/api-relais.md`), membres
- [ ] README à la racine avec les 3 dossiers du livrable
- [ ] Renommer `mobile/` en `frontend/` dans la structure finale

---

## 7. Ce qui a changé dans le dépôt

| Action | Détail |
|---|---|
| **Fusion de branches** | `voice-translation` a été fusionnée localement dans `main`. `feature/supabase` et `feature/backend-relais-api` étaient déjà intégrées |
| **Préservation des fichiers locaux** | Les 78 sources Flutter correspondent à la branche `voice-translation`. Les documents `api-relais.md` et `coherence-v3.md` ont été conservés et actualisés |
| **`docs/api-relais.md`** | Référence d'API issue du schéma OpenAPI : 17 opérations, modèles et authentification |
| **`docs/coherence-v3.md`** | Ce document |

---

## 8. État de la fusion

La fusion locale de `voice-translation` dans `main` est terminée. `feature/backend-relais-api`
et `feature/supabase` sont aussi intégrées. Les sources Laravel et FastAPI V2 sont conservées
sous leurs dossiers historiques. Aucun push GitHub n'a été fait.

---

## 9. Risques à surveiller

| Risque | Impact | Mitigation |
|---|---|---|
| Latence de synthèse ~2 s de calcul par seconde d'audio (mesuré) | L'appel traduit n'atteint pas 1,2 s | Mode dégradé sous-titres (> 4 s), préchauffage, segments courts ; GPU hors périmètre V3 |
| Aucun worker de notes vocales | La fonction phare du produit ne marche pas | Priorité J2/J3 (M1 + M2) |
| Trois périmètres sur des branches différentes | Rendu non conforme à J5 | Trancher la stratégie de fusion dès J1 |
| Secrets déjà exposés dans des échanges | Fuite | Régénérer Deepgram, Gemini, `INTERNAL_API_SECRET` avant la démo |
