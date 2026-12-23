# Allo — documentation finale

Ce dossier ne contient plus que les documents de livraison du projet.

## Rapport du projet

**[`Rapport_du_projet_allo.pdf`](Rapport_du_projet_allo.pdf)** — rapport de fin de projet
(IG3-AIP, groupe n°15), 7 pages :

1. **Contexte et présentation du projet** — problématique et vision, périmètre fonctionnel
   livré (MVP), architecture globale.
2. **Diagrammes** — cas d'utilisation, AS-IS (processus actuel), TO-BE (processus cible).
3. **Mise en œuvre** — composants, contrats et flux.
4. **Bilan** — résultats et perspectives.

## Diagrammes (fichiers séparés)

| Fichier | Section du rapport |
|---|---|
| [`diagrammes/01-cas-utilisation.png`](diagrammes/01-cas-utilisation.png) | 2.1 Diagramme de cas d'utilisation |
| [`diagrammes/02-as-is.png`](diagrammes/02-as-is.png) | 2.2 Diagramme AS-IS (processus actuel) |
| [`diagrammes/03-to-be.png`](diagrammes/03-to-be.png) | 2.3 Diagramme TO-BE (processus cible) |

## Rappel d'architecture

```
App Flutter ──POST /calls──► Backend FastAPI (Render) ──► Supabase (données + auth)
     │                              │
     │ jetons LiveKit               │ GET /internal/calls/by-room/{room}/mission
     ▼                              ▼
LiveKit Cloud ◄──dispatch── Worker (agent) ──► Deepgram (STT)
     ▲                                      ──► Gemini (traduction)
     │  piste « traduit-<identité> »        ──► VoiceStudio (TTS + voix clonée)
     └──────────────────────────────────────────┘
```

- **Backend** : `backend/` — FastAPI, Supabase, jetons LiveKit, quota de traduction.
- **Agent** : `agent/` — worker LiveKit auto-dispatché (`python -m allo_agent worker`).
- **Application** : `mobile/` — Flutter (chat, notes vocales traduites, appels).
- **Base** : `backend/supabase/` — migrations SQL (01 → 02 → 05 → 04, puis 06).

## Démarrage rapide

```bash
# Backend (local)
cd backend && ./.venv/Scripts/python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000

# Worker de traduction
cd agent && ./.venv/Scripts/python.exe -m allo_agent worker

# Application
cd mobile && flutter run --dart-define=SUPABASE_URL=... \
  --dart-define=SUPABASE_ANON_KEY=... \
  --dart-define=ALLO_API_BASE_URL=http://127.0.0.1:8000
```

Les documents de travail intermédiaires (plan, état des lieux, décisions, contrats
détaillés) ont été retirés le jour de la livraison ; ils restent disponibles dans
l'historique Git.
