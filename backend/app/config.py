from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    supabase_url: str = ""
    supabase_anon_key: str = ""
    supabase_service_role_key: str = ""

    livekit_url: str = ""
    livekit_api_key: str = ""
    livekit_api_secret: str = ""

    voicestudio_base_url: str = ""
    voicestudio_api_key: str = ""

    # Secret partagé avec l'agent (X-Signature HMAC-SHA256 du corps).
    internal_api_secret: str = ""

    # CORS: liste séparée par des virgules, ou "*" en dev.
    cors_origins: str = "*"

    # Routes /dev/* (signalisation d'essai en memoire vive, sans auth forte).
    # Fermees par defaut : un backend expose ne doit pas les ouvrir.
    enable_dev_routes: bool = False
    # Documentation OpenAPI (/docs, /redoc, /openapi.json).
    enable_docs: bool = False

    # Quota mensuel de traduction (secondes). 0 = pas de quota configuré -> refuser la traduction.
    monthly_translation_quota_seconds: int = 0

    # Durée de validité des URL signées (secondes).
    signed_url_ttl_seconds: int = 300

    # Agent de traduction lance automatiquement a chaque appel accepte.
    # Vide = valeur deduite du depot (agent/.venv). Mettre AGENT_AUTOSTART=false
    # pour le lancer a la main (`python -m allo_agent dev ...`).
    agent_dir: str = ""
    agent_python: str = ""
    agent_voice: str = "cosette"
    agent_autostart: bool = True

    # Durée de validité d'un jeton LiveKit participant (secondes).
    livekit_token_ttl_seconds: int = 3600

    @property
    def cors_origin_list(self) -> list[str]:
        value = self.cors_origins.strip()
        if not value or value == "*":
            return ["*"]
        return [origin.strip() for origin in value.split(",") if origin.strip()]

    def missing(self) -> list[str]:
        required = {
            "SUPABASE_URL": self.supabase_url,
            "SUPABASE_SERVICE_ROLE_KEY": self.supabase_service_role_key,
            "LIVEKIT_URL": self.livekit_url,
            "LIVEKIT_API_KEY": self.livekit_api_key,
            "LIVEKIT_API_SECRET": self.livekit_api_secret,
            "INTERNAL_API_SECRET": self.internal_api_secret,
        }
        return [name for name, value in required.items() if not str(value).strip()]


settings = Settings()
