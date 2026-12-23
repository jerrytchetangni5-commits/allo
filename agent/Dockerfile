# Worker LiveKit de traduction Allo.
#
# S'enregistre aupres de LiveKit et recoit automatiquement les salles : c'est le mode
# a utiliser en hebergement, personne n'est la pour lancer une commande par appel.
#
# Variables attendues au runtime (voir README) :
#   LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET
#   RELAY_URL (backend FastAPI), INTERNAL_API_SECRET
#   VOICESTUDIO_URL, VOICESTUDIO_API_KEY
#   DEEPGRAM_API_KEY, GEMINI_API_KEY, GEMINI_MODEL
FROM python:3.13-slim

ENV PYTHONUNBUFFERED=1 \
    UV_LINK_MODE=copy \
    UV_PROJECT_ENVIRONMENT=/app/.venv

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app

# Pas de `uv.lock` versionne dans ce depot : la resolution se fait a la construction.
# Des qu'un lock sera commite, passer ces deux commandes en `--frozen`.
COPY pyproject.toml ./
RUN uv sync --no-dev --no-install-project

COPY README.md ./
COPY src ./src
RUN uv sync --no-dev

ENV PATH="/app/.venv/bin:$PATH"

# Verification au demarrage : sort en erreur si une cle manque, plutot que de
# s'enregistrer a moitie.
CMD ["python", "-m", "allo_agent", "worker"]
