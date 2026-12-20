import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings
from app.routers import calls, health, internal, messages, voice

logger = logging.getLogger("allo_backend")


@asynccontextmanager
async def lifespan(_app: FastAPI):
    missing = settings.missing()
    if missing:
        logger.warning("Configuration incomplète: %s", ", ".join(missing))
    yield


def create_app() -> FastAPI:
    app = FastAPI(title="Allo Backend", version="0.1.0", lifespan=lifespan)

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
    app.include_router(calls.router)
    app.include_router(messages.router)
    app.include_router(internal.router)
    return app


app = create_app()
