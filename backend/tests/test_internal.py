import hashlib
import hmac
import json
import time
from types import SimpleNamespace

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
        self._in = {}
        self._ilike = {}

    def select(self, *args):
        return self

    def eq(self, key, value):
        self._eq[key] = str(value)
        return self

    def in_(self, key, values):
        self._in[key] = {str(v) for v in values}
        return self

    def ilike(self, key, pattern):
        self._ilike[key] = str(pattern).strip("%").lower()
        return self

    def order(self, *args, **kwargs):
        return self

    def lt(self, key, value):
        self._eq[f"lt:{key}"] = str(value)
        return self

    def limit(self, n):
        return self

    def insert(self, payload):
        row = dict(payload)
        if "id" not in row:
            existing = self._data.get(self.table, [])
            row["id"] = f"00000000-0000-4000-8000-{len(existing) + 1:012d}"
        self._data.setdefault(self.table, []).append(row)
        return self

    def update(self, payload):
        self._payload = payload
        return self

    def delete(self):
        self._delete = True
        return self

    def execute(self):
        rows = list(self._data.get(self.table, []))

        if getattr(self, "_payload", None) is not None:
            matched = [row for row in rows if self._matches(row)]
            for row in matched:
                row.update(self._payload)
            return FakeResult(matched)

        if getattr(self, "_delete", False):
            kept = [r for r in rows if not self._matches(r)]
            self._data[self.table] = kept
            return FakeResult([])

        matched = [r for r in rows if self._matches(r)]
        return FakeResult(matched)

    def _matches(self, row):
        for key, value in self._eq.items():
            if key.startswith("lt:"):
                if str(row.get(key[3:])) >= value:
                    return False
            elif str(row.get(key)) != value:
                return False
        for key, values in self._in.items():
            if str(row.get(key)) not in values:
                return False
        for key, needle in self._ilike.items():
            if needle not in str(row.get(key) or "").lower():
                return False
        return True


class FakeStorageBucket:
    def __init__(self):
        self.calls = []
        self.files = {}

    def create_signed_url(self, path, expires_in):
        self.calls.append((path, expires_in))
        url = f"https://signed.local/voice-notes/{path}?exp={expires_in}"
        return {"signedURL": url, "signedUrl": url}

    def upload(self, path, data, options=None):
        self.calls.append(("upload", path, options))
        self.files[path] = bytes(data)
        return {"path": path}

    def download(self, path):
        self.calls.append(("download", path))
        if path not in self.files:
            raise ValueError("objet introuvable")
        return self.files[path]


class FakeStorage:
    def __init__(self):
        self.buckets = {}

    def from_(self, bucket):
        return self.buckets.setdefault(bucket, FakeStorageBucket())


class FakeRpc:
    def __init__(self, calls, name, params):
        self.calls = calls
        self.name = name
        self.params = params

    def execute(self):
        self.calls.append((self.name, self.params))
        return FakeResult([{}])


class FakeAuth:
    def __init__(self, users):
        self.users = users

    def get_user(self, token):
        user_id = self.users.get(token)
        if not user_id:
            raise ValueError("jeton invalide")
        return SimpleNamespace(user=SimpleNamespace(id=user_id))


class FakeSupabase:
    def __init__(self, data):
        self.data = data
        self.storage = FakeStorage()
        self.rpc_calls = []
        self.auth = FakeAuth({})

    def table(self, name):
        return FakeQuery(name, self.data)

    def rpc(self, name, params):
        return FakeRpc(self.rpc_calls, name, params)


def make_client(data=None):
    data = data or {}
    fake = FakeSupabase(data)

    def override():
        return fake

    app.dependency_overrides.clear()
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


def test_mission_not_requested(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
                "translation_requested": False,
                "translation_enabled": False,
                "translation_unavailable_reason": "not_requested",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "en"},
        ],
    }
    c, _ = make_client(data)
    r = c.get("/internal/calls/11111111-1111-4111-8111-111111111111/mission", headers=signed_headers())
    assert r.status_code == 200
    assert r.json()["reason"] == "not_requested"
    assert r.json()["translation_enabled"] is False


def test_mission_uses_stored_quota_reason(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
                "translation_requested": True,
                "translation_enabled": False,
                "translation_unavailable_reason": "quota_exhausted",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "en"},
        ],
    }
    c, _ = make_client(data)
    r = c.get("/internal/calls/11111111-1111-4111-8111-111111111111/mission", headers=signed_headers())
    assert r.status_code == 200
    assert r.json()["reason"] == "quota_exhausted"


def test_mission_uses_call_language_snapshot(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
                "translation_requested": True,
                "translation_enabled": True,
                "caller_language": "en",
                "callee_language": "fr",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "fr"},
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
    r = c.get("/internal/calls/11111111-1111-4111-8111-111111111111/mission", headers=signed_headers())
    assert r.status_code == 200
    assert r.json()["source_language"] == "en"
    assert r.json()["target_language"] == "fr"
    assert r.json()["translation_enabled"] is True


def test_usage_uses_quota_rpc(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    monkeypatch.setattr(settings, "monthly_translation_quota_seconds", 900)
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
            }
        ]
    }
    c, fake = make_client(data)
    payload = {"call_id": "11111111-1111-4111-8111-111111111111", "translated_seconds": 2}
    body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    r = c.post(
        "/internal/calls/11111111-1111-4111-8111-111111111111/usage",
        content=body,
        headers={**signed_headers(body), "Content-Type": "application/json"},
    )
    assert r.status_code == 204
    assert fake.rpc_calls == [
        (
            "consume_translation_quota",
            {
                "user_id": "22222222-2222-4222-8222-222222222222",
                "call_id": "11111111-1111-4111-8111-111111111111",
                "seconds": 2,
                "monthly_limit": 900,
            },
        )
    ]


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


VOICE_MESSAGE_ID = "66666666-6666-4666-8666-666666666666"


def test_update_voice_message_signed(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "voice_messages": [
            {"id": VOICE_MESSAGE_ID, "message_id": "55555555-5555-4555-8555-555555555555", "statut": "en_traitement"}
        ]
    }
    c, fake = make_client(data)
    payload = {
        "statut": "termine",
        "transcription": "bonjour",
        "traduction": "hello",
        "audio_traduit_url": "22222222-2222-4222-8222-222222222222/55555555-5555-4555-8555-555555555555.traduit.m4a",
    }
    body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    r = c.patch(
        f"/internal/voice-messages/{VOICE_MESSAGE_ID}",
        content=body,
        headers={**signed_headers(body), "Content-Type": "application/json"},
    )
    assert r.status_code == 200
    assert r.json()["voice_message"]["statut"] == "termine"
    assert r.json()["voice_message"]["traduction"] == "hello"
    assert fake.data["voice_messages"][0]["statut"] == "termine"


def test_update_voice_message_rejects_unknown_status(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "voice_messages": [
            {"id": VOICE_MESSAGE_ID, "message_id": "55555555-5555-4555-8555-555555555555", "statut": "en_attente"}
        ]
    }
    c, _ = make_client(data)
    payload = {"statut": "terminee"}
    body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    r = c.patch(
        f"/internal/voice-messages/{VOICE_MESSAGE_ID}",
        content=body,
        headers={**signed_headers(body), "Content-Type": "application/json"},
    )
    assert r.status_code == 422


def test_update_voice_message_requires_signature(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({})
    r = c.patch(f"/internal/voice-messages/{VOICE_MESSAGE_ID}", json={"statut": "termine"})
    assert r.status_code == 401


def test_timestamp_non_numerique_refuse(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({})
    r = c.get(
        "/internal/calls/11111111-1111-4111-8111-111111111111/mission",
        headers={"X-Timestamp": "abc", "X-Signature": "x"},
    )
    assert r.status_code == 401


def test_usage_fallback_sans_rpc(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    monkeypatch.setattr(settings, "monthly_translation_quota_seconds", 900)
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
            }
        ]
    }
    c, fake = make_client(data)

    def broken_rpc(name, params):
        raise RuntimeError("rpc absent")

    fake.rpc = broken_rpc
    payload = {"call_id": "11111111-1111-4111-8111-111111111111", "translated_seconds": 1}
    body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    r = c.post(
        "/internal/calls/11111111-1111-4111-8111-111111111111/usage",
        content=body,
        headers={**signed_headers(body), "Content-Type": "application/json"},
    )
    assert r.status_code == 204
    inserted = fake.data["translation_usage"][0]
    assert inserted["seconds"] == 1
    assert inserted["user_id"] == "22222222-2222-4222-8222-222222222222"


def test_usage_fallback_additionne_plusieurs_rapports(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    monkeypatch.setattr(settings, "monthly_translation_quota_seconds", 900)
    call_id = "11111111-1111-4111-8111-111111111111"
    data = {
        "calls": [
            {
                "id": call_id,
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
            }
        ]
    }
    c, fake = make_client(data)

    def broken_rpc(name, params):
        raise RuntimeError("rpc absent")

    fake.rpc = broken_rpc

    def report(seconds):
        payload = {"call_id": call_id, "translated_seconds": seconds}
        body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
        return c.post(
            f"/internal/calls/{call_id}/usage",
            content=body,
            headers={**signed_headers(body), "Content-Type": "application/json"},
        )

    assert report(2).status_code == 204
    assert report(3).status_code == 204

    rows = fake.data["translation_usage"]
    assert len(rows) == 1
    assert rows[0]["seconds"] == 5
    assert fake.rpc_calls == []


def test_room_mission_retrouve_l_appel_par_nom_de_salle(monkeypatch):
    """Un worker dispatche ne connait que le nom de la salle : le backend doit retrouver
    l'appel, la decision de traduction et un plan (langue + voix) par locuteur."""
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": "22222222-2222-4222-8222-222222222222",
                "receiver_id": "33333333-3333-4333-8333-333333333333",
                "statut": "en_cours",
                "room_name": "allo-abc123def456",
                "translation_requested": True,
                "translation_enabled": True,
                "caller_language": "fr",
                "callee_language": "en",
            }
        ],
        "profiles": [
            {"id": "22222222-2222-4222-8222-222222222222", "langue": "fr"},
            {"id": "33333333-3333-4333-8333-333333333333", "langue": "en"},
        ],
        "voice_profiles": [
            {
                "user_id": "22222222-2222-4222-8222-222222222222",
                "voicestudio_profile_id": "voix-appelant",
                "consentement": True,
            },
            {
                "user_id": "33333333-3333-4333-8333-333333333333",
                "voicestudio_profile_id": "voix-destinataire",
                "consentement": True,
            },
        ],
    }
    c, _ = make_client(data)
    r = c.get("/internal/calls/by-room/allo-abc123def456/mission", headers=signed_headers())

    assert r.status_code == 200
    body = r.json()
    assert body["call_id"] == "11111111-1111-4111-8111-111111111111"
    assert body["translation_enabled"] is True
    plans = {p["identity"]: p for p in body["participants"]}
    assert len(plans) == 2
    appelant = plans["22222222-2222-4222-8222-222222222222"]
    destinataire = plans["33333333-3333-4333-8333-333333333333"]
    # Chacun parle dans la langue de l'autre, avec SA voix clonee.
    assert (appelant["language"], appelant["target_language"]) == ("fr", "en")
    assert (destinataire["language"], destinataire["target_language"]) == ("en", "fr")
    assert appelant["voice"] == "voix-appelant"
    assert destinataire["voice"] == "voix-destinataire"


def test_room_mission_salle_inconnue(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({"calls": []})
    r = c.get("/internal/calls/by-room/allo-inconnue/mission", headers=signed_headers())
    assert r.status_code == 404


def test_room_mission_exige_la_signature_interne(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({"calls": []})
    r = c.get("/internal/calls/by-room/allo-inconnue/mission")
    assert r.status_code == 401


SENDER = "22222222-2222-4222-8222-222222222222"
RECEIVER = "33333333-3333-4333-8333-333333333333"
VOICE_ROW_ID = "88888888-8888-4888-8888-888888888888"
MESSAGE_ROW_ID = "55555555-5555-4555-8555-555555555555"


def _voice_job_data(statut="en_attente"):
    return {
        "profiles": [
            {"id": SENDER, "langue": "fr"},
            {"id": RECEIVER, "langue": "en"},
        ],
        "conversation_members": [
            {"conversation_id": "44444444-4444-4444-8444-444444444444", "user_id": SENDER},
            {"conversation_id": "44444444-4444-4444-8444-444444444444", "user_id": RECEIVER},
        ],
        "messages": [
            {
                "id": MESSAGE_ROW_ID,
                "conversation_id": "44444444-4444-4444-8444-444444444444",
                "sender_id": SENDER,
                "langue_originale": "fr",
                "contenu": "",
            }
        ],
        "voice_messages": [
            {
                "id": VOICE_ROW_ID,
                "message_id": MESSAGE_ROW_ID,
                "audio_original_url": f"voice-notes/{SENDER}/{MESSAGE_ROW_ID}.m4a",
                "langue_originale": "fr",
                "langue_destination": "en",
                "statut": statut,
            }
        ],
        "voice_profiles": [
            {
                "user_id": SENDER,
                "voicestudio_profile_id": "voice-clone",
                "consentement": True,
            }
        ],
    }


def test_claim_voice_message_reserves_and_returns_job(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, fake = make_client(_voice_job_data())
    r = c.post("/internal/voice-messages/claim", headers=signed_headers())
    assert r.status_code == 200
    job = r.json()["job"]
    assert job == {
        "voice_message_id": VOICE_ROW_ID,
        "message_id": MESSAGE_ROW_ID,
        "sender_id": SENDER,
        "source_language": "fr",
        "target_language": "en",
        "voice": "voice-clone",
        "audio_path": f"{SENDER}/{MESSAGE_ROW_ID}.m4a",
    }
    assert fake.data["voice_messages"][0]["statut"] == "en_traitement"

    # Plus rien en attente : le worker ne recoit pas deux fois la meme note.
    r = c.post("/internal/voice-messages/claim", headers=signed_headers())
    assert r.status_code == 200
    assert r.json()["job"] is None


def test_claim_voice_message_without_pending_returns_null(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client({"voice_messages": []})
    r = c.post("/internal/voice-messages/claim", headers=signed_headers())
    assert r.status_code == 200
    assert r.json()["job"] is None


def test_download_voice_message_audio_returns_original_bytes(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, fake = make_client(_voice_job_data())
    fake.storage.buckets["voice-notes"] = fake.storage.from_("voice-notes")
    fake.storage.buckets["voice-notes"].files[f"{SENDER}/{MESSAGE_ROW_ID}.m4a"] = b"audio-original"
    r = c.get(
        f"/internal/voice-messages/{VOICE_ROW_ID}/audio", headers=signed_headers()
    )
    assert r.status_code == 200
    assert r.content == b"audio-original"
    assert r.headers["content-type"].startswith("audio/mp4")


def test_upload_voice_message_audio_stores_and_updates_path(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, fake = make_client(_voice_job_data("en_traitement"))
    payload = b"audio-traduit"
    r = c.post(
        f"/internal/voice-messages/{VOICE_ROW_ID}/audio",
        content=payload,
        headers={**signed_headers(payload), "Content-Type": "audio/mp4"},
    )
    assert r.status_code == 200
    expected_path = f"{SENDER}/{MESSAGE_ROW_ID}.traduit.m4a"
    assert r.json()["path"] == expected_path
    assert r.json()["audio_traduit_url"] == f"voice-notes/{expected_path}"
    assert fake.data["voice_messages"][0]["audio_traduit_url"] == f"voice-notes/{expected_path}"
    bucket = fake.storage.buckets["voice-notes"]
    assert bucket.files[expected_path] == payload


def test_upload_voice_message_audio_rejects_empty_body(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client(_voice_job_data("en_traitement"))
    r = c.post(
        f"/internal/voice-messages/{VOICE_ROW_ID}/audio",
        content=b"",
        headers={**signed_headers(b""), "Content-Type": "audio/mp4"},
    )
    assert r.status_code == 400


def test_voice_note_internal_routes_require_signature(monkeypatch):
    monkeypatch.setattr(settings, "internal_api_secret", "secret-de-test")
    c, _ = make_client(_voice_job_data())
    assert c.post("/internal/voice-messages/claim").status_code == 401
    assert c.get(f"/internal/voice-messages/{VOICE_ROW_ID}/audio").status_code == 401
    assert c.post(f"/internal/voice-messages/{VOICE_ROW_ID}/audio", content=b"x").status_code == 401
