# Allo — Multi-Component Python/Flutter Project

High-signal guidance for OpenCode sessions. Every line must answer: "Would an agent miss this without help?"

---

## Repository Structure

- `backend/` — FastAPI V3 (port 8000), Supabase Auth, internal HMAC, LiveKit tokens
- `agent/` — LiveKit worker (Python 1.9), translation pipeline (`check`, `dev`, `note` modes)
- `mobile/` — Flutter app (not yet connected to V3 backend; uses simulated services)
- `api/` — Laravel legacy API (historical)
- `server/` — V2 server container (historical; `docker-compose.yml` present but not used by V3)

---

## Backend (FastAPI)

### Entrypoint
`backend/app/main.py` — routers, CORS, Supabase Auth middleware, LiveKit token handler

### Start
```bash
cd backend
uv sync
uv run python -m app.main --host 127.0.0.1 --port 8000
```

### API Contracts
- Auth: Bearer tokens from Supabase
- Agent→Backend: internal HMAC verification
- LiveKit: token issuance for call participants

### Testing
See `backend/README.md` — run tests from backend directory with pytest

---

## Agent (LiveKit Workers)

### Modes
- `check` — availability/status
- `dev` — development pipeline (Deepgram → Gemini → VoiceStudio → LiveKit track)
- `note` — debug/logging

### Installation
```bash
cd agent
uv sync                         # creates .venv from uv.lock
cp .env.example .env            # fill Deepgram, Gemini, VoiceStudio keys
```

### Verification
```bash
uv run python -c "from allo_agent.settings import settings; print(settings.missing() or 'config complete')"
```

### Run
```bash
uv run python -m allo_agent dev
```

### Constraints
- No audio/transcripts written to disk or logged
- Agent identity: `interpreter` (read from JWT token, never from client)
- External service calls have waiting delays; do not raise exceptions on timeouts

---

## Mobile (Flutter)

- UI only; simulation mode does not require backend or LiveKit
- Dark theme only; uses Fraunces type
- Compilation fixes are expected on first `flutter run` (untested by author)

---

## Environment & Scripts

### Check Environment
`./scripts/check-env.sh` — outputs PASS/WARN/FAIL per line; exit code 1 if any FAIL

### Docker (legacy V2 only)
`docker-compose.yml` starts the V2 server container on port 8000 — do not use with V3 backend

---

## Testing

- Backend: run pytest from `backend/` directory
- Mobile: `flutter test` from `mobile/` (tests exist but were not executed)

---

## Environment Variables (Never Commit)

- Backend: Supabase DSN/keys, LiveKit API credentials
- Agent: Deepgram, Gemini, VoiceStudio API keys
- Mobile: Firebase config (simulation mode: none required)

Common guard: never commit `.env` files, API keys, bench results with transcriptions, or audio samples.

---

## Supabase Schema Orders

Apply migrations in sequence:

1. `backend/supabase/01_schema.sql`
2. `backend/supabase/02_securite_realtime_storage.sql`
3. `backend/supabase/05_relay_m3.sql`
4. `backend/supabase/04_verifications.sql`

---

## Key Dependencies

Backend: FastAPI, Supabase, LiveKit — `backend/requirements.txt`

Agent: LiveKit Agents, Deepgram, Gemini, uv — `agent/pyproject.toml`

Mobile: Flutter (not yet fetched or run)
