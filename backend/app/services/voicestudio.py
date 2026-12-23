from urllib.parse import quote

import httpx

from app.config import settings


class VoiceStudioError(RuntimeError):
    """Raised when a remote VoiceStudio call fails."""


class VoiceStudioNotConfigured(VoiceStudioError):
    """Raised when VOICESTUDIO_BASE_URL is empty."""


def _base_url() -> str:
    base_url = settings.voicestudio_base_url.strip().rstrip("/")
    if not base_url:
        raise VoiceStudioNotConfigured("VoiceStudio is not configured")
    return base_url


def _auth_headers() -> dict[str, str]:
    api_key = settings.voicestudio_api_key.strip()
    return {"Authorization": f"Bearer {api_key}"} if api_key else {}


async def create_voice_profile(
    *,
    name: str,
    ref_text: str,
    language: str,
    audio: bytes,
    filename: str = "reference.wav",
    content_type: str = "audio/wav",
) -> str:
    """Create a cloned voice in VoiceStudio and return its remote id."""
    url = f"{_base_url()}/profiles"
    files = {"ref_audio": (filename, audio, content_type)}
    data = {
        "name": name.strip() or "Allo",
        "ref_text": ref_text.strip(),
        "language": language,
        "kind": "clone",
    }
    try:
        async with httpx.AsyncClient(timeout=180) as client:
            response = await client.post(url, data=data, files=files, headers=_auth_headers())
    except httpx.HTTPError as exc:
        raise VoiceStudioError("VoiceStudio profile creation failed") from exc
    if response.status_code >= 400:
        raise VoiceStudioError(f"VoiceStudio refused the profile ({response.status_code})")
    try:
        payload = response.json()
    except ValueError as exc:
        raise VoiceStudioError("VoiceStudio returned an invalid response") from exc
    profile_id = str(payload.get("id") or "").strip()
    if not profile_id:
        raise VoiceStudioError("VoiceStudio returned no profile id")
    return profile_id


async def delete_voice_profile(profile_id: str) -> None:
    base_url = settings.voicestudio_base_url.strip().rstrip("/")
    if not base_url:
        raise VoiceStudioNotConfigured("VoiceStudio is not configured")

    url = f"{base_url}/profiles/{quote(profile_id, safe='')}"
    try:
        async with httpx.AsyncClient(timeout=15) as client:
            response = await client.delete(url, headers=_auth_headers())
        # A missing remote profile is already in the desired deletion state.
        if response.status_code == 404:
            return
        response.raise_for_status()
    except httpx.HTTPError as exc:
        raise VoiceStudioError("VoiceStudio profile deletion failed") from exc
