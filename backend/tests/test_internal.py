import hashlib
import hmac
import time
from unittest.mock import MagicMock

from fastapi.testclient import TestClient

from app.config import settings
from app.main import app
from app.services import supabase_client


class FakeResult:
    def __init__(self, data):
        self.data = data


class FakeQuery:
    def __init__(self, table, data):
        self.table = table
        self._data = data
        self._eq = {}

    def select(self, *args):
        return self

    def eq(self, key, value):
        self._eq[key] = str(value)
        return self

    def limit(self, n):
        return self

    def insert(self, payload):
        row = dict(payload)
        if "id" not in row:
            row["id"] = "00000000-0000-4000-8000-000000000001"
        self._data.setdefault(self.table, []).append(row)
        return self

    def execute(self):
        if self.table == "calls":
            rows = self._data.get("calls", [])
            matched = [r for r in rows if all(str(r.get(k)) == v for k, v in self._eq.items())]
            return FakeResult(matched)
        if self.table == "profiles":
            rows = self._data.get("profiles", [])
            matched = [r for r in rows if all(str(r.get(k)) == v for k, v in self._eq.items())]
            return FakeResult(matched)
        if self.table == "voice_profiles":
            rows = self._data.get("voice_profiles", [])
            matched = [r for r in rows if all(str(r.get(k)) == v for k, v in self._eq.items())]
            return FakeResult(matched)
        if self.table == "translation_usage":
            rows = self._data.get("translation_usage", [])
            matched = [r for r in rows if all(str(r.get(k)) == v for k, v in self._eq.items())]
            return FakeResult(matched)
        return FakeResult([])


class FakeSupabase:
    def __init__(self, data):
        self.data = data

    def table(self, name):
        return FakeQuery(name, self.data)


def make_client(data=None):
    data = data or {}
    fake = FakeSupabase(data)

    def override():
        return fake

    app.dependency_overrides[supabase_client.get_supabase] = override
    return TestClient(app), fake


def signed_headers(body: bytes = b"", *, secret: str | None = None, ts: int | None = None):
    secret = secret if secret is not None else settings.internal_api_secret
    ts = ts or int(time.time())
    signature = hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return {"X-Timestamp": str(ts), "X-Signature": signature}


def test_mission_refuse_langues_identiques(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "fr"},
        ],
    }
    c, _ = make_client(data)
    call_id = data["calls"][0]["id"]
    r = c.get(f"/internal/calls/{call_id}/mission", headers=signed_headers())
    assert r.status_code == 200
    body = r.json()
    assert body["translation_enabled"] is False
    assert body["reason"] == "same_language"


def test_mission_active(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "en"},
        ],
        "voice_profiles": [
            {
                "user_id": "22222222-2222-4222-8222-222222222222",
                "voicestudio_profile_id": "voice-a",
                "consentement": True,
            },
            {
                "user_id": "33333333-3333-4333-8333-333333333333",
                "voicestudio_profile_id": "voice-b",
                "consentement": True,
            },
        ],
    }
    c, _ = make_client(data)
    call_id = data["calls"][0]["id"]
    r = c.get(f"/internal/calls/{call_id}/mission", headers=signed_headers())
    assert r.status_code == 200
    body = r.json()
    assert body["translation_enabled"] is True
    assert body["voice"] == "voice-a"
    assert body["source_language"] == "fr"
    assert body["target_language"] == "en"


def test_signature_invalide_refusee(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({})
    r = c.get("/internal/calls/11111111-1111-4111-8111-111111111111/mission", headers=signed_headers(secret="mauvais"))
    assert r.status_code == 401


def test_horodatage_expire_refuse(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({})
    r = c.get(
        "/internal/calls/11111111-1111-4111-8111-111111111111/mission",
        headers=signed_headers(ts=int(time.time()) - 120),
    )
    assert r.status_code == 401
