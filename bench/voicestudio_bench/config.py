"""Configuration du banc d'essai, lue depuis l'environnement et bench/.env."""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

BENCH_DIR = Path(__file__).resolve().parent.parent


def _load_dotenv() -> None:
    """Charge bench/.env sans dependance externe (KEY=VALUE, lignes # ignorees)."""
    for name in (BENCH_DIR / ".env", BENCH_DIR.parent / "server" / ".env"):
        if not name.is_file():
            continue
        for raw in name.read_text(encoding="utf-8", errors="ignore").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            key = key.strip()
            value = value.strip().strip('"').strip("'")
            # Le premier fichier trouve gagne : on ne veut pas ecraser bench/.env.
            os.environ.setdefault(key, value)


_load_dotenv()


def _env(key: str, default: str = "") -> str:
    return os.environ.get(key, default).strip()


@dataclass
class Config:
    # Deepgram
    deepgram_api_key: str = field(default_factory=lambda: _env("DEEPGRAM_API_KEY"))
    deepgram_model: str = field(default_factory=lambda: _env("DEEPGRAM_MODEL", "nova-3"))
    deepgram_url: str = field(
        default_factory=lambda: _env("DEEPGRAM_URL", "https://api.deepgram.com/v1/listen")
    )

    # Gemini
    gemini_api_key: str = field(default_factory=lambda: _env("GEMINI_API_KEY"))
    gemini_model: str = field(default_factory=lambda: _env("GEMINI_MODEL"))
    gemini_base_url: str = field(
        default_factory=lambda: _env(
            "GEMINI_BASE_URL", "https://generativelanguage.googleapis.com/v1beta"
        )
    )

    # VoiceStudio (jamais expose publiquement)
    voicestudio_base_url: str = field(
        default_factory=lambda: _env("VOICESTUDIO_BASE_URL")
        or _env("VOICESTUDIO_URL")
        or "http://127.0.0.1:3900"
    )
    voicestudio_api_key: str = field(
        default_factory=lambda: _env("OMNIVOICE_API_KEY") or _env("VOICESTUDIO_API_KEY")
    )
    # /v1/audio/speech attend un alias OpenAI (tts-1, tts-1-hd, gpt-4o-mini-tts)
    # resolu vers le moteur ACTIF, ou un id de moteur VoiceStudio (pockettts,
    # omnivoice, kittentts...). "pocket-tts" (nom du depot Hugging Face) est
    # refuse par l'API : ne pas le mettre ici.
    voicestudio_model: str = field(
        default_factory=lambda: _env("VOICESTUDIO_MODEL", "tts-1")
    )
    voicestudio_timeout: float = field(
        default_factory=lambda: float(_env("VOICESTUDIO_TIMEOUT", "600"))
    )

    # Valeurs de mesure
    finish_timeout: float = field(
        default_factory=lambda: float(_env("BENCH_FINISH_TIMEOUT", "4"))
    )

    def missing(self, stages: list[str]) -> list[str]:
        """Cle(s) manquante(s) pour les etages demandes."""
        needs = {
            "stt": [("DEEPGRAM_API_KEY", self.deepgram_api_key)],
            "translate": [
                ("GEMINI_API_KEY", self.gemini_api_key),
                ("GEMINI_MODEL", self.gemini_model),
            ],
            "tts": [],
        }
        problems: list[str] = []
        for stage in stages:
            for name, value in needs.get(stage, []):
                if not value:
                    problems.append(f"{name} (etage {stage})")
        return problems


CONFIG = Config()
