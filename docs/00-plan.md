# Plan de travail — Appels vocaux traduits (MVP)

Reference de travail du projet `allo`. Remplace le cahier V2 (Supabase, Flutter, FastAPI)
pour toute decision d'implementation. Etat d'avancement : `docs/01-etat-des-lieux.md`.

## 1. Decisions de depart

- API metier : **Laravel 13** (PHP), qui remplace Supabase du cahier V2 : authentification
  Sanctum, presence et signalisation par Reverb. Laravel Rust est ecarte.
- Agent temps reel : **Python**. LiveKit Agents n'existe qu'en Python et en Node.js.
- Media : **LiveKit**. Serveur local en developpement (`livekit-server --dev`), puis
  LiveKit Cloud (plan Build, gratuit) pour les tests sur telephone.
- Clonage et synthese : **VoiceStudio** (Docker, CPU, moteur PocketTTS, version epinglee).
- Transcription : **Deepgram Nova-3**. Traduction : **Gemini 3.x Flash** (identifiant lu
  dans la configuration).
- Base : **MySQL** (Laragon). File d'attente : base de donnees. Pas de Redis au MVP.
- Client de test web (une page HTML avec `livekit-client`) a la place du mobile pendant
  tout le developpement du backend.
- Hors perimetre : OTP par SMS, iOS (PushKit, CallKit), langues autres que francais,
  anglais et espagnol.

## 2. Architecture

Cinq processus sur la machine de developpement : `api` (Laravel), `reverb` (WebSocket
Laravel), `agent` (worker Python LiveKit), `voicestudio` (Docker, port 3900 lie a
127.0.0.1, cle API), `livekit` (serveur media). Voir `docs/architecture.md`.

**Flux d'un appel.** Le client appelle l'API, qui cree l'appel, renvoie un jeton LiveKit et
pousse la sonnerie au destinataire. Le destinataire accepte et recoit son jeton. Les deux
rejoignent la salle `call_{uuid}`. L'agent est envoye automatiquement dans la salle et
traduit chaque sens. A la fin, le webhook LiveKit et l'agent cloturent l'appel et debitent
le quota.

**Conventions.**

- Identites LiveKit : `user:{id}` et `interpreter` (agent).
- Attributs de participant poses par l'API dans le jeton, donc non modifiables par le
  client : `lang`, `voice_profile`, `quota_s`.
- Pistes de l'agent : `tr:{identite du destinataire}`, visibles du seul destinataire
  (permissions de souscription par participant).
- Messages de donnees : `status` (agent vers clients), `captions` (agent vers destinataire,
  texte traduit), `control` (client vers agent : mode Traduction ou Voix originale).
- Aucun audio ni texte transcrit n'est stocke ou journalise.

## 3. Phase 0 — Environnement (1 jour)

- PHP 8.4 dans Laragon (Laravel 13 accepte PHP 8.3 a 8.5), Composer 2, MySQL 8.
- Docker Desktop (WSL2), Python 3.11 ou plus recent, `uv`, Git.
- Binaire `livekit-server` : `livekit-server --dev` fournit des cles de developpement
  integrees.
- Comptes : Deepgram (200 $ de credits a l'inscription), Google AI Studio (cle Gemini),
  LiveKit Cloud (plan Build), Firebase (FCM, phase 4).
- Monorepo : `api/` (Laravel), `agent/` (Python), `bench/` (banc d'essai et client de test
  web), `infra/` (docker-compose, exemples .env), `docs/`.
- VoiceStudio : reprendre la commande Docker CPU de <https://voicestudio.sh/download>
  (image `ghcr.io/voicestudio-labs/voicestudio:stable`, port publie sur
  `127.0.0.1:3900` uniquement, volume `omnivoice-data:/app/omnivoice_data`). Sous Windows,
  remplacer le montage `~/.cache/huggingface` par un volume nomme
  (`hf-cache:/root/.cache/huggingface`). Ajouter `-e OMNIVOICE_API_KEY=` suivi d'une cle
  aleatoire, puis tester qu'une requete sans cle depuis un autre conteneur est refusee.
  Le premier lancement telecharge les poids des modeles.
- Ouvrir `http://localhost:3900`, activer le moteur PocketTTS (Reglages, Moteurs) et
  accepter ses conditions d'acces.

**Termine quand :** `php -v` affiche 8.4, VoiceStudio repond sur `http://localhost:3900`,
`uv --version` repond.

## 4. Phase 1 — Banc d'essai (2 a 3 jours) — point de decision

But : mesurer la chaine IA avant d'ecrire l'API. Dossier `bench/`. Machine : celle qui
hebergera VoiceStudio en demonstration.

1. Creer un profil clone (`POST /profiles`, `kind=clone`) avec 15 s de francais lu,
   transcription connue.
2. Script Python : 10 phrases francaises enregistrees -> Deepgram -> Gemini -> VoiceStudio
   (`POST /v1/audio/speech`, `voice` = identifiant du profil, `language=en`,
   `response_format=pcm`). Consigner par phrase : delai de transcription finale, premier
   jeton de traduction, premier octet audio, fin de synthese.
3. Refaire la synthese par le WebSocket `/ws/tts` (relever le format des messages dans la
   reference API).
4. Lancer 1, 2 puis 3 syntheses simultanees.
5. Faire ecouter les sorties anglaise et espagnole a trois personnes : le clone est-il
   reconnaissable ?
6. Supprimer le profil (`DELETE /profiles/{id}`), puis verifier que le fichier de reference
   a disparu du volume.
7. Verifier si l'empreinte PocketTTS est mise en cache : meme profil, deux requetes
   successives, le delai du premier fragment baisse-t-il ?

Seuils proposes (a ajuster) : premier fragment audio en 1,2 s ou moins (mediane) ; deux
flux simultanes sans coupure ; clone reconnaissable par la majorite des testeurs. En cas
d'echec : essayer OmniVoice sur GPU ou une autre machine avant de poursuivre.

**Termine quand :** `docs/decision-bench.md` consigne les mesures et la decision (moteur,
machine, seuils).

## 5. Phase 2 — Fondations de l'API (3 jours)

- Creer le projet : `composer global require laravel/installer`, puis `laravel new api`
  (sans kit de demarrage, Pest, MySQL), ou `composer create-project laravel/laravel api`.
  Puis `php artisan install:api` (Sanctum).
- Migrations : voir la section 12.
- Authentification : `POST /api/auth/register`, `POST /api/auth/login`,
  `POST /api/auth/logout`, `GET` et `PATCH /api/me`. Jeton Sanctum. Declaration de majorite
  obligatoire a l'inscription.
- Transverses : ressources API, erreurs JSON homogenes (`code`, `message`), limites de
  debit (connexion : 5 par minute), politiques d'acces, `GET /api/health`.

**Termine quand :** `php artisan test` passe ; une collection Bruno ou Postman couvre
l'authentification.

## 6. Phase 3 — Empreinte vocale (3 jours)

- Service `VoiceStudioClient` (client HTTP, URL et cle en `.env`) : `createProfile`,
  `recordConsent`, `revokeConsent`, `deleteProfile`, `speech`.
- `GET /api/voice/prompt` : renvoie un texte de lecture aleatoire (table `voice_prompts`,
  40 a 60 mots) et son `prompt_id`. Le serveur retient le texte : `ref_text` ne vient jamais
  du client.
- `POST /api/voice/profile` (multipart : audio WAV PCM 16 bits mono, `prompt_id`) : valider
  duree (10 a 20 s), taille (10 Mo au plus) et format ; appeler `POST /profiles`
  (`kind=clone`, `ref_audio`, `ref_text`, `language`) ; supprimer le fichier temporaire.
  Statut `pending` jusqu'au consentement.
- `POST /api/voice/consent` (multipart : audio de consentement ; le texte a lire, avec nom
  et date, est genere par le serveur) : appeler `POST /profiles/{id}/consent` ; statut
  `ready`.
- `POST /api/voice/preview` (`target_language`) : synthese d'une phrase temoin, reponse
  audio.
- `DELETE /api/voice` : suppression du consentement et du profil chez VoiceStudio, puis en
  base.
- Journal d'audit pour chaque action biometrique, sans audio. Limite : 3 enrolements par
  jour et par compte.

**Termine quand :** le cycle texte de lecture, profil, consentement, apercu, suppression
fonctionne par API et les fichiers disparaissent du volume VoiceStudio.

## 7. Phase 4 — Contacts, presence, appels, notifications (4 jours)

- Contacts : `GET /api/contacts`, `POST /api/contacts`, `DELETE /api/contacts/{id}`,
  `GET /api/users/search?q=`.
- Reverb : `php artisan install:broadcasting`, autorisation de `/broadcasting/auth` par
  `auth:sanctum`. Canal de presence `presence-online`, canal prive `private-user.{id}`,
  evenements `IncomingCall`, `CallAccepted`, `CallDeclined`, `CallEnded`.
- Appels : `POST /api/calls` (`callee_id`), `POST /api/calls/{id}/accept`, `/decline`,
  `/end`, `GET /api/calls`, `GET /api/calls/{id}`.
- Machine a etats : `ringing`, puis `active`, puis `ended` ; sorties `declined`, `missed`
  (sonnerie de 45 s, commande planifiee), `failed`.
- Regles : appel refuse si le destinataire est hors ligne ou occupe, ou si le quota est
  epuise ; un seul appel actif par utilisateur.
- Notifications : `POST /api/devices` (jeton FCM), `DELETE /api/devices/{id}`. Sonnerie
  envoyee en message de donnees a priorite haute, par un canal de notification FCM
  (`laravel-notification-channels/fcm`, ou `kreait/laravel-firebase` 7.1 ou plus pour
  Laravel 13). Purger les jetons invalides.

**Termine quand :** deux clients de test (script ou page Echo) deroulent appel, acceptation,
refus, expiration et fin.

## 8. Phase 5 — Integration LiveKit (2 a 3 jours)

- Variables : `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`.
- Service `LiveKitTokenService` : JWT HS256 avec `iss` (cle API), `sub` (identite
  `user:{id}`), `name`, `nbf`, `exp` (10 minutes), `video` (`room` = `call_{uuid}`,
  `roomJoin`, `canPublish`, `canSubscribe`, `canPublishData`) et `attributes` (`lang`,
  `voice_profile`, `quota_s`). Signer avec `firebase/php-jwt`, ou avec un SDK PHP
  communautaire (`agence104/livekit-server-sdk`) apres avoir verifie qu'il gere les
  attributs.
- `POST /api/calls` renvoie `{call, livekit_url, token}` ; accept renvoie le jeton du
  destinataire.
- Webhook `POST /api/webhooks/livekit` : verifier la signature avant tout traitement ;
  traiter `participant_joined` (dont l'arrivee de l'agent), `participant_left`,
  `room_finished` (duree et fin de l'appel).
- Dispatch de l'agent : automatique (worker sans nom d'agent). Alerte si l'agent n'a pas
  rejoint la salle 10 s apres le premier participant.
- Client de test web `bench/web-client/index.html` : prend un jeton, rejoint la salle,
  publie le micro, s'abonne a la seule piste `tr:{moi}` et affiche `status` et `captions`.
  Abonnement automatique desactive.

**Termine quand :** deux onglets du client de test rejoignent une salle avec des jetons issus
de l'API et Laravel recoit les webhooks.

## 9. Phase 6 — Agent Python (6 a 10 jours)

Dossier `agent/` : `uv init`, puis
`uv add 'livekit-agents[deepgram,google,silero]' httpx websockets pydantic-settings`.
Partir du demarrage rapide LiveKit Agents (commande `dev`) et de l'exemple communautaire
d'interprete liste en references : il applique la meme architecture (une session de
traduction par participant, pistes `translated-...`, permissions de souscription).

1. Connexion : joindre la salle en abonnement audio seul ; attendre deux participants
   `user:*` ; lire leurs attributs. Sans second participant apres 60 s : quitter.
2. Par sens de parole (locuteur S, destinataire D) :
   - `rtc.AudioStream` sur la piste de S, puis transcription en flux (Deepgram Nova-3,
     langue de S, resultats intermediaires, fin d'enonce) ;
   - traduction en flux (Gemini, temperature 0, consigne verrouillee : la sortie est la
     traduction seule ; contexte des 2 derniers enonces) ;
   - decoupage au fil de l'eau par proposition ou phrase ; chaque segment part aussitot a
     VoiceStudio (profil de S, langue de D, PCM 24 kHz) ;
   - publication dans un `rtc.AudioSource` : piste `tr:{identite de D}`, souscription
     limitee a D.
3. Anti-echo : tant que l'agent envoie de l'audio a D, ignorer la transcription de la piste
   de D, avec une queue de 400 ms. Tester avec un casque.
4. Modes degrades : aucun fragment audio apres 4 s ou VoiceStudio indisponible : texte sur
   `captions` ; echec de transcription : message `status` demandant la voix originale.
5. Controle : ecouter `control` ; en mode Voix originale, suspendre le traitement (aucun
   decompte).
6. Quota et metriques : toutes les 30 s, `POST /api/internal/calls/{id}/usage` ; a la fin de
   chaque enonce, `POST /api/internal/calls/{id}/metrics`. Si l'API signale le quota
   epuise : bascule en voix originale et message `status`.
7. Resilience : reconnexion a VoiceStudio avec delai croissant, delai d'attente sur chaque
   appel externe, aucune exception non geree dans la boucle audio.

**Termine quand :** deux onglets (francais et anglais) se parlent avec traduction ; mediane
fin d'enonce -> premier audio de 2,5 s ou moins ; un appel de 10 minutes sans plantage ;
VoiceStudio arrete en cours d'appel declenche les sous-titres.

## 10. Phase 7 — Quotas, historique, durcissement (3 jours)

- `GET /api/usage` ; quota initial de 1 800 s par mois (configurable,
  `QUOTA_MONTHLY_SECONDS`) ; refus a la creation de l'appel (`quota_exceeded`).
- `GET /api/calls` pagine (historique).
- Suppression de compte : tache qui supprime le profil VoiceStudio, revoque le consentement,
  purge contacts, appareils et jetons, anonymise les appels.
- Securite : appliquer la section 13.
- Observabilite : journaux structures sans contenu transcrit ; requetes SQL sur
  `call_metrics` (mediane et p90 par jour) ; `GET /api/health` qui interroge aussi
  VoiceStudio et LiveKit.

**Termine quand :** la liste de la section 13 est appliquee et les quotas coupent bien un
appel en cours.

## 11. Phase 8 — Deploiement de developpement (2 jours)

- `infra/docker-compose.yml` : `voicestudio` (version epinglee, volumes nommes) et `agent`.
  Dans le reseau Docker, l'agent appelle `http://voicestudio:3900` avec la cle API.
- Laravel : `php artisan serve` (ou Laragon), `php artisan reverb:start`,
  `php artisan queue:work`, `php artisan schedule:work`.
- Exposition de l'API et de Reverb par tunnel public (Cloudflare Tunnel) ou acces prive
  (Tailscale). VoiceStudio reste sur 127.0.0.1.
- LiveKit Cloud (plan Build) pour les tests sur telephone : un agent auto-heberge compte
  comme participant WebRTC.

**Termine quand :** un telephone en donnees mobiles atteint `/api/health` et un appel
traduit passe de bout en bout avec le client de test.

## 12. Modele de donnees

Toutes les tables ont `id` et `created_at`, `updated_at`, sauf mention contraire.

| Table | Colonnes |
|---|---|
| `users` | `name`, `email` (unique), `phone` (nul), `password`, `language` (fr, en, es), `adult_confirmed_at` |
| `voice_prompts` | `language`, `text`, `active` |
| `voice_profiles` | `user_id` (unique), `voicestudio_profile_id` (unique), `language`, `status` (pending, ready, failed), `prompt_id`, `consent_text`, `consent_at`, `consent_version` |
| `contacts` | `user_id`, `contact_id` (paire unique) |
| `calls` | `id` (uuid), `caller_id`, `callee_id`, `room_name`, `status`, `ringing_expires_at`, `answered_at`, `ended_at`, `end_reason`, `duration_s`, `translated_s` |
| `call_metrics` | `call_id`, `direction`, `utterance_idx`, `stt_final_ms`, `mt_first_token_ms`, `tts_first_chunk_ms`, `e2e_ms`, `chars_in`, `chars_out` (aucun texte) |
| `usage_ledger` | `user_id`, `call_id`, `seconds`, `period` (AAAA-MM) ; index (`user_id`, `period`) |
| `devices` | `user_id`, `platform`, `fcm_token` (unique), `app_version`, `last_seen_at` |
| `audit_logs` | `user_id`, `action`, `meta` (JSON sans audio), `ip` |
| `personal_access_tokens` | table Sanctum |

## 13. Securite et confidentialite

- VoiceStudio : port lie a 127.0.0.1, `OMNIVOICE_API_KEY` definie, jamais expose ; seuls
  l'API et l'agent l'appellent. Ne jamais appeler `hosted-sync` ni activer `hosted`.
- Marquage de l'audio : marquage inaudible active, marquage audible desactive
  (`/watermark/settings`).
- API interne (agent vers Laravel) : en-tetes `X-Timestamp` et `X-Signature` (HMAC-SHA256
  du corps), rejet au-dela de 60 s d'ecart.
- Webhook LiveKit : signature verifiee avant tout traitement.
- Jetons LiveKit : courts ; salle, identite et attributs imposes par le serveur.
- Donnees biometriques : audio de reference uniquement dans le volume VoiceStudio (disque
  chiffre) ; aucun audio ni transcription en base ou dans les journaux ; suppression
  complete a la demande.
- Majorite exigee (VoiceStudio interdit le clonage de la voix d'un enfant) ; texte de
  lecture impose par le serveur ; consentement parle ; limite de creations de profil.
- Entree non fiable : le texte transcrit est une donnee ; consigne de traduction verrouillee.
- Limites de debit, validation stricte des fichiers, CORS restreint, secrets uniquement dans
  `.env` (jamais dans Git).
- Licence AGPL-3.0 : ne pas modifier VoiceStudio.

## 14. Variables d'environnement

- API : `APP_KEY`, `DB_*`, `REVERB_*`, `VOICESTUDIO_URL`, `VOICESTUDIO_API_KEY`,
  `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `INTERNAL_API_SECRET`,
  `FCM_CREDENTIALS`, `QUOTA_MONTHLY_SECONDS`.
- Agent : `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `DEEPGRAM_API_KEY`,
  `GEMINI_API_KEY`, `GEMINI_MODEL`, `VOICESTUDIO_URL`, `VOICESTUDIO_API_KEY`,
  `API_BASE_URL`, `INTERNAL_API_SECRET`.

## 15. Risques et points ouverts

- Latence ou qualite du clone sous les seuils de la phase 1 : changer de moteur ou de machine
  avant la phase 2.
- Concurrence de VoiceStudio non documentee : mesure a la phase 1 ; MVP limite a un appel
  actif.
- Permissions de souscription par participant : a valider au premier prototype de l'agent.
- LiveKit Cloud Build : 5 000 minutes WebRTC par mois et 100 connexions simultanees ; un
  agent auto-heberge compte comme participant (trois participants par appel).
- Quota gratuit de Gemini : a verifier dans AI Studio pour le modele retenu.
- VoiceStudio evolue vite (versions 0.x) : version epinglee, test avant chaque mise a jour.
- Disponibilite : serveur heberge sur un poste personnel (coupures d'electricite et de
  connexion).

## 16. References

- VoiceStudio : <https://voicestudio.sh/download> ·
  <https://voicestudio.sh/docs/api-reference/voices> ·
  <https://voicestudio.sh/docs/api-reference/audio> ·
  <https://voicestudio.sh/docs/authentication> · <https://voicestudio.sh/acceptable-use>
- LiveKit : <https://docs.livekit.io/agents/> ·
  <https://docs.livekit.io/home/server/generating-tokens/> ·
  <https://docs.livekit.io/home/concepts/authentication> ·
  <https://docs.livekit.io/transport/media/publish.md> · <https://livekit.com/pricing.md>
- Exemple communautaire d'interprete LiveKit Agents :
  <https://github.com/Zakir1109022/cpl-voice-interpreter>
- SDK PHP communautaires LiveKit : <https://packagist.org/packages/agence104/livekit-server-sdk> ·
  <https://packagist.org/packages/maatrics/livekit-server-sdk-php>
- Laravel 13 : <https://dev.to/muhammadyasiramin/how-to-install-laravel-13-requirements-installer-and-first-run-4n3e>
- Notifications FCM : <https://packagist.org/packages/laravel-notification-channels/fcm>
