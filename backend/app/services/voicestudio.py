from urllib.parse import quote

import httpx

from app.config import settings


class VoiceStudioError(RuntimeError):
    """Raised when a remote VoiceStudio profile cannot be deleted safely."""


async def delete_voice_profile(profile_id: str) -> None:
    base_url = settings.voicestudio_base_url.strip().rstrip("/")
    if not base_url:
        raise VoiceStudioError("VoiceStudio is not configured")

    headers = {}
    api_key = settings.voicestudio_api_key.strip()
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"

    url = f"{base_url}/profiles/{quote(profile_id, safe='')}"
    try:
        async with httpx.AsyncClient(timeout=15) as client:
            response = await client.delete(url, headers=headers)
        # A missing remote profile is already in the desired deletion state.
        if response.status_code == 404:
            return
        response.raise_for_status()
    except httpx.HTTPError as exc:
        raise VoiceStudioError("VoiceStudio profile deletion failed") from exc
