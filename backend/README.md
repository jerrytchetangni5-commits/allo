# Backend Allo (Membre 2)

API FastAPI pour : profils vocaux, appels LiveKit (tokens), historique/messages, notes vocales et pont interne agent <-> backend.

Les routes sont exposées à la racine, sans préfixe `/api`. Certaines routes constituent encore des contrats de relais : `POST /voice/profiles` enregistre un identifiant VoiceStudio déjà existant et un booléen de consentement, sans transmettre l'empreinte ou l'enregistrement de consentement. `DELETE /voice/profiles/me` supprime d'abord le profil VoiceStudio distant, puis sa ligne Supabase. Cette suppression requiert `VOICESTUDIO_BASE_URL` et garde les métadonnées de consentement si VoiceStudio est indisponible. `POST /conversations/{id}/voice-messages` crée une ligne en attente, mais ne reçoit pas l'audio et ne lance pas le pipeline STT/traduction/TTS.

## Prérequis
- Python 3.11+
- Un projet Supabase avec le schéma M3 appliqué
- Un projet LiveKit (Cloud ou self-hosted)

## Installation
```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env  # puis remplir les vraies valeurs
```

## Lancer
```bash
cd backend
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Docker :
```bash
cd backend
docker compose up --build
```

## Déploiement public (Render / Fly / Railway)

Le backend est déployable via `backend/Dockerfile` (recommandé) ou buildpack Python. Le conteneur écoute sur `$PORT`.

- **Render** : utiliser le blueprint `render.yaml` à la racine (service `allo-backend`, `rootDir: backend`, healthcheck `/health`). Renseigner les secrets dans le dashboard.
- **Railway** : créer un service depuis le repo, root `backend/` (ou Dockerfile), start/Procfile fourni (`backend/Procfile`). Ajouter les variables d'env.
- **Fly** : `fly launch` depuis `backend/` avec le Dockerfile, puis `fly secrets set ...`.

Variables à définir côté plateforme (ne jamais committer les valeurs) : `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `INTERNAL_API_SECRET`, `CORS_ORIGINS`.

Sécurité recommandée en public :
- `ENABLE_DEV_ROUTES=false` (routes `/dev/*` = mémoire vive, clé session sans auth forte, peut lancer un agent local).
- `AGENT_AUTOSTART=false` (backend hébergé seul).
- `ENABLE_DOCS=false`.
- `CORS_ORIGINS` restreint à l'origine exacte du front/collaborateur (pas `*`).
- Ne jamais exposer `SUPABASE_SERVICE_ROLE_KEY` au frontend/mobile.

Pour un test rapide sans hébergement : tunnel local (`ngrok http 8000` / `cloudflared tunnel --url http://localhost:8000`) avec les mêmes précautions.

## Routes

### Publique
- `GET /health`

### Utilisateur (`Authorization: Bearer <access_token Supabase>`)
- `POST /voice/profiles` — enregistre un profil vocal (consentement obligatoire)
- `GET /voice/profiles/me`
- `DELETE /voice/profiles/me`
- `POST /calls` — crée un appel (+ token LiveKit), vérifie l'acceptation réciproque du contact et l'absence d'appel actif
- `GET /calls`
- `GET /calls/{id}`
- `POST /calls/{id}/accept` — destinataire uniquement (+ token)
- `POST /calls/{id}/token` — renouvellement pour participant
- `PATCH /calls/{id}/status` — `en_attente|en_cours|termine|manque|refuse`
- `GET /conversations/{id}/messages`
- `GET /conversations/{id}/messages/{message_id}/voice`
- `GET /conversations/{id}/messages/{message_id}/voice/url?kind=original|translated`
- `POST /conversations/{id}/voice-messages`

### Interne (signature HMAC)
- `GET /internal/calls/{call_id}/mission`
- `POST /internal/calls/{call_id}/usage`
- `PATCH /internal/voice-messages/{voice_message_id}`

## Contrats rapides

### `POST /calls`
```json
{
  "receiver_id": "<uuid>",
  "translation_requested": true,
  "source_language": "fr",
  "target_language": "en"
}
```
Réponse `201` :
```json
{
  "call": {"id": "<uuid>", "statut": "en_attente", "room_name": "allo-..."},
  "livekit": {"url": "wss://...", "token": "<jwt>", "room_name": "allo-..."}
}
```
`translation_requested` et les langues sont persistés si les colonnes M3 sont présentes ; sinon le backend retombe sur les colonnes historiques.

### `GET /internal/calls/{call_id}/mission`
```json
{
  "call_id": "<uuid>",
  "translation_enabled": true,
  "reason": null,
  "source_language": "fr",
  "target_language": "en",
  "voice": "<voicestudio_profile_id>",
  "remaining_seconds": 900
}
```
Raisons de refus : `not_requested`, `same_language`, `voice_missing`, `quota_exhausted`.

### `POST /internal/calls/{call_id}/usage`
```json
{"call_id": "<uuid>", "translated_seconds": 12}
```
Réponse `204`. `translated_seconds` est incrémental : l'agent peut appeler cette route plusieurs fois par appel. La RPC `consume_translation_quota` ajoute les secondes à la ligne de l'appel ; le repli met à jour la ligne existante au lieu d'en insérer une deuxième.

### `GET .../voice/url`
Réponse `200` :
```json
{
  "url": "https://...signed...",
  "expires_in": 300,
  "path": "<user_id>/<message_id>.traduit.m4a",
  "kind": "translated"
}
```

## Authentification
- Routes utilisateur : header `Authorization: Bearer <access_token Supabase>`. Le backend vérifie le jeton via Supabase Auth et contrôle les droits avec la clé `service_role` (membre de conversation, participant à l'appel, propriétaire du profil vocal).
- Routes internes : `X-Timestamp` (epoch s) + `X-Signature` = HMAC-SHA256(`INTERNAL_API_SECRET`, corps brut). Rejet si horodatage > 60 s ou signature invalide.

## Notes
- Colonnes et statuts strictement alignés sur le schéma Supabase (noms français).
- L'agent ne lit/écrit jamais directement `voice_messages` : il passe par `PATCH /internal/voice-messages/{id}`.
- Chemins Storage : original `<user_id>/<message_id>.m4a`, traduit `<user_id>/<message_id>.traduit.m4a` lorsque le champ ne contient pas déjà un chemin relatif.
- `backend/.env` ne doit jamais être commité.

## Tests
```bash
cd backend
pytest -q
```
