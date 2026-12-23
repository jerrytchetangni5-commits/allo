import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings
from app.routers import calls, contacts, dev_calls, health, internal, messages, voice

logger = logging.getLogger("allo_backend")


@asynccontextmanager
async def lifespan(_app: FastAPI):
    missing = settings.missing()
    if missing:
        logger.warning("Configuration incomplète: %s", ", ".join(missing))
    yield
    # Aucun agent de traduction ne doit survivre au backend.
    if settings.enable_dev_routes:
        dev_calls.arreter_tous_agents()


def create_app() -> FastAPI:
    app = FastAPI(
        title="Allo Backend",
        version="0.1.0",
        lifespan=lifespan,
        docs_url="/docs" if settings.enable_docs else None,
        redoc_url="/redoc" if settings.enable_docs else None,
        openapi_url="/openapi.json" if settings.enable_docs else None,
    )

    origins = settings.cors_origin_list
    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins,
        allow_credentials=origins != ["*"],
        allow_methods=["*"],
        allow_headers=["*"],
    )

    app.include_router(health.router)
    app.include_router(voice.router)
    # Memes operations sous le prefixe /api attendu par l'application mobile.
    app.include_router(voice.api_router)
    app.include_router(calls.router)
    # Signalisation d'essai (memoire vive) : permet a deux appareils de
    # s'appeler vraiment sans Supabase. Voir app/routers/dev_calls.py.
    # Desactivee par defaut : exposee en public, elle delivre des jetons LiveKit a
    # quiconque s'enregistre et lance des agents locaux.
    if settings.enable_dev_routes:
        logger.warning("Routes /dev actives (non securise pour une exposition publique).")
        app.include_router(dev_calls.router)
    app.include_router(messages.router)
    app.include_router(contacts.router)
    app.include_router(internal.router)
    return app


app = create_app()
