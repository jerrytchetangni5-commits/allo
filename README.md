# Allo — appels vocaux avec traduction et clonage de voix (MVP)

Deux interlocuteurs qui ne parlent pas la meme langue se parlent : chacun entend la
traduction dans sa langue, avec le timbre de son correspondant. Traduction par segments
(proposition ou phrase), pas d'interpretation simultanee.

- Plan de travail : [`docs/00-plan.md`](docs/00-plan.md)
- Etat de la machine : [`docs/01-etat-des-lieux.md`](docs/01-etat-des-lieux.md)
- Decisions : [`docs/02-decisions.md`](docs/02-decisions.md)
- Architecture : [`docs/architecture.md`](docs/architecture.md)

## Structure

| Dossier | Contenu |
|---|---|
| `api/` | API metier Laravel 13 : comptes, contacts, appels, quotas, enrolement vocal, jetons LiveKit, webhooks, push |
| `agent/` | Worker Python LiveKit Agents : transcription, traduction, synthese, publication audio |
| `bench/` | Banc d'essai de la chaine IA (phase 1) et client de test web |
| `infra/` | `docker-compose.yml` (VoiceStudio, agent), exemples de `.env` |
| `docs/` | Plan, etat des lieux, decisions, architecture |
| `scripts/` | `check-env.sh`, `dev-up.sh` |
| `tools/` | Binaires locaux (`livekit-server`), non versionnes |
| `mobile/`, `server/` | Heritage du cahier V2 (Flutter, FastAPI) — hors perimetre, non maintenu |

## Demarrage

```bash
./scripts/check-env.sh          # etat de la chaine, PASS/WARN/FAIL
cp api/.env.example api/.env    # puis renseigner les cles (section 14 du plan)
cp agent/.env.example agent/.env
./scripts/dev-up.sh             # livekit + api + reverb + queue + schedule
```

MySQL (Laragon) doit tourner, base `allo` :

```bash
mysql -u root -e "CREATE DATABASE IF NOT EXISTS allo CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
cd api && php artisan migrate
```

VoiceStudio : app native (moteur PocketTTS a installer dans Reglages > Modeles), ou
`cd infra && docker compose up -d voicestudio` des que Docker est installe.

Agent : `cd agent && uv run python -m allo_agent check` (et `dev` a partir de la phase 6).

## Regles non negociables

- Aucun audio ni texte transcrit n'est stocke ni journalise.
- VoiceStudio n'ecoute que sur `127.0.0.1:3900` ; jamais expose, jamais modifie (AGPL-3.0).
- Salle, identite et attributs LiveKit sont imposes par l'API, pas par le client.
- Secrets uniquement dans les `.env` (ignores par Git).
