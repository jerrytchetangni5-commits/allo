"""Configuration de l'agent, lue depuis l'environnement (agent/.env en developpement)."""

from __future__ import annotations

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
    voicestudio_api_key: str = ""

    api_base_url: str = "http://127.0.0.1:8000"
    internal_api_secret: str = ""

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
