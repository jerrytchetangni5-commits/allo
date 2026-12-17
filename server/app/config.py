from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    environment: str = "development"
    public_api_url: str = "http://127.0.0.1:8000"

    voicestudio_base_url: str = "http://127.0.0.1:3900"
    omnivoice_api_key: str = ""

    livekit_url: str = ""
    livekit_api_key: str = ""
    livekit_api_secret: str = ""

    supabase_url: str = ""
    supabase_service_role_key: str = ""

    deepgram_api_key: str = ""
    gemini_api_key: str = ""
    gemini_model: str = ""


settings = Settings()

