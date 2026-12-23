"""Configuration de l'application (variables d'environnement et fichier `.env`)."""

from functools import lru_cache
from typing import Literal
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

from pydantic import AnyHttpUrl, Field, SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def to_asyncpg_url(url: str) -> str:
    """Normalise une URL Postgres pour SQLAlchemy + asyncpg."""
    parts = urlsplit(url)
    scheme = parts.scheme
    if scheme in {"postgres", "postgresql"}:
        scheme = "postgresql+asyncpg"
    elif scheme != "postgresql+asyncpg":
        raise ValueError("DATABASE_URL doit commencer par postgresql://")
    # asyncpg attend `ssl=` et non `sslmode=`
    query = [("ssl" if key == "sslmode" else key, value) for key, value in parse_qsl(parts.query)]
    return urlunsplit((scheme, parts.netloc, parts.path, urlencode(query), parts.fragment))


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    # --- Application ---
    app_name: str = "Translation Phone - relais"
    app_env: Literal["dev", "test", "prod"] = "dev"
    api_prefix: str = "/v1"
    log_level: str = "INFO"
    cors_allow_origins: list[str] = Field(default_factory=list)

    # --- Base de données (Postgres Supabase) ---
    database_url: str
    db_pool_size: int = Field(default=5, ge=1)
    db_max_overflow: int = Field(default=5, ge=0)
    db_pool_recycle_seconds: int = Field(default=1800, ge=30)
    # À activer si l'URL passe par le pooler Supavisor en mode « transaction » (port 6543)
    db_transaction_pooler: bool = False
    db_echo: bool = False

    # --- Supabase Auth ---
    supabase_url: AnyHttpUrl
    # Projets historiques (HS256) ; laisser vide pour les clés asymétriques (JWKS)
    supabase_jwt_secret: SecretStr | None = None
    supabase_jwt_audience: str = "authenticated"

    # --- LiveKit ---
    livekit_url: str
    livekit_api_key: str
    livekit_api_secret: SecretStr
    livekit_token_ttl_seconds: int = Field(default=3600, ge=60)

    # --- Règles métier ---
    processing_consent_version: str = "2026-12-v1"
    ring_timeout_seconds: int = Field(default=45, ge=5)
    max_call_duration_seconds: int = Field(default=4 * 3600, ge=60)
    max_active_translated_calls: int = Field(default=1, ge=1)
    monthly_translation_quota_seconds: int = Field(default=30 * 60, ge=0)

    @field_validator("supabase_jwt_secret", mode="before")
    @classmethod
    def _empty_secret_is_none(cls, value: object) -> object:
        return None if value == "" else value

    @field_validator("database_url")
    @classmethod
    def _normalise_database_url(cls, value: str) -> str:
        return to_asyncpg_url(value)

    @property
    def supabase_base_url(self) -> str:
        return str(self.supabase_url).rstrip("/")

    @property
    def jwt_issuer(self) -> str:
        return f"{self.supabase_base_url}/auth/v1"

    @property
    def jwks_url(self) -> str:
        return f"{self.jwt_issuer}/.well-known/jwks.json"

    @property
    def is_prod(self) -> bool:
        return self.app_env == "prod"


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]  # valeurs lues dans l'environnement
