from collections.abc import Mapping
from typing import Any

import httpx

from app.config import settings


class VoiceStudioError(RuntimeError):
    pass


class VoiceStudioClient:
    def __init__(self) -> None:
        self._base_url = settings.voicestudio_base_url.rstrip("/")

    def _headers(self) -> Mapping[str, str]:
        # Alias de variables : accepte VOICESTUDIO_API_KEY, OMNIVOICE_API_KEY
        key = settings.omnivoice_api_key or settings._alias_voicestudio_api_key or settings._alias_omnivoice_api_key
        if not key:
            return {}
        return {"Authorization": f"Bearer {key}"}

    async def health(self) -> dict[str, Any]:
        try:
            async with httpx.AsyncClient(timeout=10) as client:
                response = await client.get(
                    f"{self._base_url}/v1/audio/voices",
                    headers=self._headers(),
                )
                response.raise_for_status()
                return response.json()
        except httpx.HTTPError as exc:
            raise VoiceStudioError("VoiceStudio is unavailable") from exc

    async def create_profile(
        self,
        *,
        name: str,
        ref_audio: bytes,
        ref_text: str,
        language: str,
    ) -> dict[str, Any]:
        files = {"ref_audio": ("reference.wav", ref_audio, "audio/wav")}
        data = {
            "name": name,
            "ref_text": ref_text,
            "language": language,
            "kind": "clone",
        }
        try:
            async with httpx.AsyncClient(timeout=30) as client:
                response = await client.post(
                    f"{self._base_url}/profiles",
                    headers=self._headers(),
                    data=data,
                    files=files,
                )
                response.raise_for_status()
                return response.json()
        except httpx.HTTPError as exc:
            raise VoiceStudioError("Could not create the voice profile") from exc

    async def delete_profile(self, profile_id: str) -> None:
        try:
            async with httpx.AsyncClient(timeout=30) as client:
                response = await client.delete(
                    f"{self._base_url}/profiles/{profile_id}",
                    headers=self._headers(),
                )
                response.raise_for_status()
        except httpx.HTTPError as exc:
            raise VoiceStudioError("Could not delete the voice profile") from exc


voicestudio = VoiceStudioClient()
