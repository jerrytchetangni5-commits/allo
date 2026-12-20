import httpx
import pytest

from app.config import settings
from app.services.voicestudio import VoiceStudioError, delete_voice_profile


class FakeAsyncClient:
    def __init__(self, response):
        self.response = response
        self.calls = []

    async def __aenter__(self):
        return self

    async def __aexit__(self, *_args):
        return None

    async def delete(self, url, *, headers):
        self.calls.append((url, headers))
        request = httpx.Request("DELETE", url)
        return httpx.Response(self.response.status_code, request=request)


@pytest.mark.asyncio
async def test_delete_voice_profile_uses_configured_bearer_and_encoded_id(monkeypatch):
    client = FakeAsyncClient(httpx.Response(204))
    monkeypatch.setattr(settings, "voicestudio_base_url", "http://voice.local/")
    monkeypatch.setattr(settings, "voicestudio_api_key", "server-key")
    monkeypatch.setattr("app.services.voicestudio.httpx.AsyncClient", lambda **_: client)

    await delete_voice_profile("profile/id")

    assert client.calls == [
        ("http://voice.local/profiles/profile%2Fid", {"Authorization": "Bearer server-key"})
    ]


@pytest.mark.asyncio
async def test_delete_voice_profile_accepts_already_deleted_remote_profile(monkeypatch):
    client = FakeAsyncClient(httpx.Response(404))
    monkeypatch.setattr(settings, "voicestudio_base_url", "http://voice.local")
    monkeypatch.setattr(settings, "voicestudio_api_key", "")
    monkeypatch.setattr("app.services.voicestudio.httpx.AsyncClient", lambda **_: client)

    await delete_voice_profile("profile-1")


@pytest.mark.asyncio
async def test_delete_voice_profile_fails_closed_if_not_configured(monkeypatch):
    monkeypatch.setattr(settings, "voicestudio_base_url", "")

    with pytest.raises(VoiceStudioError):
        await delete_voice_profile("profile-1")
