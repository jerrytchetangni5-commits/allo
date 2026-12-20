# Backend Allo (Membre 2)

API FastAPI pour : profils vocaux, appels LiveKit (tokens), historique/messages, et pont interne agent<->backend.

## Prérequis
- Python 3.11+
- Un projet Supabase (schéma appliqué depuis `backend/supabase/`)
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
uvicorn app.main:app --reload --port 8000
```

## Endpoints
- `GET /health`
- `POST /voice/profiles` (auth Supabase Bearer) — enregistre un profil vocal (consentement requis)
- `GET /voice/profiles/me` (auth)
- `DELETE /voice/profiles/me` (auth)
- `POST /calls` (auth) — crée un appel + retourne un token LiveKit
- `POST /calls/{id}/accept` (auth, destinataire) — accepte + token
- `POST /calls/{id}/token` (auth, participant) — renouvelle le token
- `PATCH /calls/{id}/status` (auth, participant) — met à jour le statut (`en_attente|en_cours|termine|manque|refuse`)
- `GET /calls` / `GET /calls/{id}` (auth)
- `GET /conversations/{id}/messages` (auth, membre)
- `GET /conversations/{id}/messages/{message_id}/voice` (auth, membre)
- `POST /conversations/{id}/voice-messages` (auth, expéditeur du message)
- `GET /internal/calls/{call_id}/mission` (signature HMAC) — ordre de mission pour l'agent
- `POST /internal/calls/{call_id}/usage` (signature HMAC) — déclaration de consommation

## Authentification
- Routes publiques: `/health`.
- Routes utilisateur: header `Authorization: Bearer <access_token Supabase>`. Le backend vérifie le jeton via Supabase Auth et contrôle l'appartenance (membre conversation / participant appel) avec la clé `service_role`.
- Routes internes `/internal/*`: `X-Timestamp` (epoch s) + `X-Signature` = HMAC-SHA256(`INTERNAL_API_SECRET`, corps brut). Rejet si horodatage > 60s ou signature invalide.

## Notes
- Statuts et colonnes: strictement ceux de `backend/supabase/01_schema.sql` (français).
- La table `translation_usage` n'existe pas dans le schéma actuel: voir `backend/DEMANDES_M3.md`.
- Ne jamais commiter `backend/.env`.
