"""Configuration de l'agent, lue depuis l'environnement (agent/.env en developpement)."""

from __future__ import annotations

from pydantic import AliasChoices, Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Toutes les valeurs viennent de l'environnement ou de agent/.env."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    livekit_url: str = "ws://127.0.0.1:7880"
    livekit_api_key: str = ""
    livekit_api_secret: str = ""

    deepgram_api_key: str = ""
    gemini_api_key: str = ""
    gemini_model: str = ""

    voicestudio_url: str = "http://127.0.0.1:3900"
    # Deux noms acceptes : VOICESTUDIO_API_KEY (canonique) et OMNIVOICE_API_KEY
    # (nom historique, identique dans bench/.env et infra/.env).
    voicestudio_api_key: str = Field(
        "", validation_alias=AliasChoices("VOICESTUDIO_API_KEY", "OMNIVOICE_API_KEY")
    )

    # API_BASE_URL (canonique) ou LARAVEL_API_URL (alias documente).
    # Backend metier du groupe (FastAPI + Supabase). Vide = mode local sans quota.
    relay_url: str = ""

    api_base_url: str = Field(
        "http://127.0.0.1:8000", validation_alias=AliasChoices("API_BASE_URL", "LARAVEL_API_URL")
    )
    internal_api_secret: str = ""

    @property
    def voicestudio_ws_url(self) -> str:
        """URL WebSocket de synthese, deduite de VOICESTUDIO_URL.

        La route HTTP /v1/audio/speech ne sait pas streamer : le flux passe par
        /ws/tts (verifie dans le code du moteur, voir docs/ws-tts-protocole.md).
        """
        base = self.voicestudio_url.rstrip("/")
        if base.startswith("https://"):
            base = "wss://" + base[len("https://") :]
        elif base.startswith("http://"):
            base = "ws://" + base[len("http://") :]
        return base + "/ws/tts"

    def missing(self) -> list[str]:
        """Cles indispensables encore vides, pour un demarrage explicite."""
        required = {
            "LIVEKIT_API_KEY": self.livekit_api_key,
            "LIVEKIT_API_SECRET": self.livekit_api_secret,
            "DEEPGRAM_API_KEY": self.deepgram_api_key,
            "GEMINI_API_KEY": self.gemini_api_key,
            "GEMINI_MODEL": self.gemini_model,
            "VOICESTUDIO_API_KEY": self.voicestudio_api_key,
            "INTERNAL_API_SECRET": self.internal_api_secret,
        }
        return [name for name, value in required.items() if not value.strip()]


settings = Settings()
