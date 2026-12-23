from unittest.mock import MagicMock

from fastapi.testclient import TestClient

from app.config import settings
from app.deps import get_current_user
from app.main import app
from app.services import supabase_client
from tests.test_internal import FakeSupabase

USER = {
    "id": "22222222-2222-4222-8222-222222222222",
    "raw": MagicMock(),
}


def make_client(data=None):
    data = data or {}
    fake = FakeSupabase(data)

    def override_supabase():
        return fake

    def override_user():
        return USER

    app.dependency_overrides.clear()
    app.dependency_overrides[supabase_client.get_supabase] = override_supabase
    app.dependency_overrides[get_current_user] = override_user
    return TestClient(app), fake


def make_client_with_auth(data=None):
    data = data or {}
    fake = FakeSupabase(data)
    fake.auth.users["valid-token"] = USER["id"]

    def override_supabase():
        return fake

    app.dependency_overrides.clear()
    app.dependency_overrides[supabase_client.get_supabase] = override_supabase
    return TestClient(app), fake


def test_create_voice_profile_requires_consent():
    c, _ = make_client({})
    r = c.post(
        "/voice/profiles",
        json={"voicestudio_profile_id": "v1", "langue": "fr", "consentement": False},
    )
    assert r.status_code == 400


def test_create_voice_profile_ok():
    c, _ = make_client({})
    r = c.post(
        "/voice/profiles",
        json={"voicestudio_profile_id": "v1", "langue": "fr", "consentement": True},
    )
    assert r.status_code == 201
    assert r.json()["user_id"] == USER["id"]
    assert r.json()["consentement"] is True


def test_create_voice_profile_rejects_bad_language():
    c, _ = make_client({})
    r = c.post(
        "/voice/profiles",
        json={"voicestudio_profile_id": "v1", "langue": "de", "consentement": True},
    )
    assert r.status_code == 400


def test_delete_voice_profile_calls_remote_before_purging_metadata(monkeypatch):
    called = []

    async def remote_delete(profile_id):
        called.append(profile_id)

    monkeypatch.setattr("app.routers.voice.delete_voice_profile", remote_delete)
    data = {
        "voice_profiles": [
            {"user_id": USER["id"], "voicestudio_profile_id": "voice-a", "consentement": True}
        ]
    }
    c, fake = make_client(data)
    r = c.delete("/voice/profiles/me")
    assert r.status_code == 204
    assert called == ["voice-a"]
    assert fake.data["voice_profiles"] == []


def test_delete_voice_profile_keeps_metadata_if_remote_delete_fails(monkeypatch):
    async def remote_delete(_profile_id):
        from app.services.voicestudio import VoiceStudioError

        raise VoiceStudioError("VoiceStudio is unavailable")

    monkeypatch.setattr("app.routers.voice.delete_voice_profile", remote_delete)
    row = {"user_id": USER["id"], "voicestudio_profile_id": "voice-a", "consentement": True}
    c, fake = make_client({"voice_profiles": [row.copy()]})
    r = c.delete("/voice/profiles/me")
    assert r.status_code == 503
    assert fake.data["voice_profiles"] == [row]


def test_call_status_rejects_invalid_transition():
    call = {
        "id": "11111111-1111-4111-8111-111111111111",
        "caller_id": USER["id"],
        "receiver_id": "33333333-3333-4333-8333-333333333333",
        "room_name": "allo-test",
        "statut": "termine",
    }
    c, _ = make_client({"calls": [call]})
    r = c.patch(f"/calls/{call['id']}/status", json={"statut": "en_cours"})
    assert r.status_code == 409


def test_forbidden_for_non_member_conversation():
    c, _ = make_client({"conversation_members": []})
    r = c.get("/conversations/44444444-4444-4444-8444-444444444444/messages")
    assert r.status_code == 403


RECEIVER = "33333333-3333-4333-8333-333333333333"


def test_create_call_requires_accepted_contact():
    c, _ = make_client({"profiles": [{"id": RECEIVER}], "contacts": []})
    r = c.post("/calls", json={"receiver_id": RECEIVER})
    assert r.status_code == 403
    assert "contact accepté" in r.json()["detail"]


def test_create_call_requires_reciprocal_contact_acceptance():
    data = {
        "profiles": [{"id": RECEIVER}],
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": RECEIVER, "statut": "accepte"}
        ],
    }
    c, _ = make_client(data)
    r = c.post("/calls", json={"receiver_id": RECEIVER})
    assert r.status_code == 403
    assert "réciproquement" in r.json()["detail"]


def test_create_call_rejects_active_call():
    data = {
        "profiles": [{"id": RECEIVER}],
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": RECEIVER, "statut": "accepte"},
            {"user_id": RECEIVER, "contact_user_id": USER["id"], "statut": "accepte"},
        ],
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": USER["id"],
                "receiver_id": RECEIVER,
                "statut": "en_cours",
            }
        ],
    }
    c, _ = make_client(data)
    r = c.post("/calls", json={"receiver_id": RECEIVER})
    assert r.status_code == 409
    assert "déjà en cours" in r.json()["detail"]


def test_create_call_with_accepted_contact(monkeypatch):
    monkeypatch.setattr("app.routers.calls.issue_access_token", lambda **_: "token-de-test")
    data = {
        "profiles": [{"id": RECEIVER, "langue": "en"}],
        "contacts": [
            {"user_id": RECEIVER, "contact_user_id": USER["id"], "statut": "accepte"},
            {"user_id": USER["id"], "contact_user_id": RECEIVER, "statut": "accepte"},
        ],
    }
    c, fake = make_client(data)
    r = c.post("/calls", json={"receiver_id": RECEIVER, "translation_requested": True})
    assert r.status_code == 201
    assert r.json()["call"]["statut"] == "en_attente"
    assert r.json()["livekit"]["token"] == "token-de-test"
    inserted = fake.data["calls"][0]
    assert inserted["translation_requested"] is True
    assert inserted["translation_enabled"] is True
    assert inserted["translation_unavailable_reason"] is None
    assert inserted["caller_language"] == "fr"
    assert inserted["callee_language"] == "en"


def test_create_call_persists_not_requested(monkeypatch):
    monkeypatch.setattr("app.routers.calls.issue_access_token", lambda **_: "token-de-test")
    data = {
        "profiles": [{"id": RECEIVER, "langue": "en"}],
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": RECEIVER, "statut": "accepte"},
            {"user_id": RECEIVER, "contact_user_id": USER["id"], "statut": "accepte"},
        ],
    }
    c, fake = make_client(data)
    r = c.post("/calls", json={"receiver_id": RECEIVER})
    assert r.status_code == 201
    inserted = fake.data["calls"][0]
    assert inserted["translation_requested"] is False
    assert inserted["translation_unavailable_reason"] == "not_requested"



CONVERSATION = "44444444-4444-4444-8444-444444444444"
MESSAGE = "55555555-5555-4555-8555-555555555555"


def _voice_note_data():
    return {
        "conversation_members": [
            {"conversation_id": CONVERSATION, "user_id": USER["id"]}
        ],
        "messages": [
            {
                "id": MESSAGE,
                "conversation_id": CONVERSATION,
                "sender_id": USER["id"],
                "contenu": "salut",
                "langue_originale": "fr",
            }
        ],
        "voice_messages": [
            {
                "id": "66666666-6666-4666-8666-666666666666",
                "message_id": MESSAGE,
                "audio_original_url": None,
                "audio_traduit_url": "https://example.test/voice-notes/custom.m4a",
                "statut": "termine",
            }
        ],
    }


def test_signed_voice_url_default_path():
    c, fake = make_client(_voice_note_data())
    r = c.get(f"/conversations/{CONVERSATION}/messages/{MESSAGE}/voice/url?kind=original")
    assert r.status_code == 200
    assert r.json()["path"] == f"{USER['id']}/{MESSAGE}.m4a"
    assert r.json()["expires_in"] == settings.signed_url_ttl_seconds
    assert fake.storage.buckets["voice-notes"].calls == [
        (f"{USER['id']}/{MESSAGE}.m4a", settings.signed_url_ttl_seconds)
    ]


def test_signed_voice_url_uses_stored_relative_path():
    data = _voice_note_data()
    data["voice_messages"][0]["audio_traduit_url"] = "voice-notes/custom/traduit.m4a"
    c, fake = make_client(data)
    r = c.get(f"/conversations/{CONVERSATION}/messages/{MESSAGE}/voice/url")
    assert r.status_code == 200
    assert r.json()["path"] == "custom/traduit.m4a"
    assert fake.storage.buckets["voice-notes"].calls == [
        ("custom/traduit.m4a", settings.signed_url_ttl_seconds)
    ]


def test_signed_voice_url_forbidden_for_non_member():
    data = _voice_note_data()
    data["conversation_members"] = []
    c, _ = make_client(data)
    r = c.get(f"/conversations/{CONVERSATION}/messages/{MESSAGE}/voice/url")
    assert r.status_code == 403


def test_signed_voice_url_falls_back_for_absolute_url():
    data = _voice_note_data()
    data["voice_messages"][0]["audio_traduit_url"] = "https://example.test/autre.m4a"
    c, _ = make_client(data)
    r = c.get(f"/conversations/{CONVERSATION}/messages/{MESSAGE}/voice/url")
    assert r.status_code == 200
    assert r.json()["path"] == f"{USER['id']}/{MESSAGE}.traduit.m4a"


def test_bearer_missing_rejected():
    c, _ = make_client_with_auth({})
    r = c.get("/voice/profiles/me")
    assert r.status_code == 401


def test_bearer_invalid_rejected():
    c, _ = make_client_with_auth({})
    r = c.get("/voice/profiles/me", headers={"Authorization": "Bearer invalide"})
    assert r.status_code == 401


def test_bearer_valid_accepted():
    data = {
        "voice_profiles": [
            {
                "id": "66666666-6666-4666-8666-666666666666",
                "user_id": USER["id"],
                "voicestudio_profile_id": "voice-a",
                "langue": "fr",
                "consentement": True,
            }
        ]
    }
    c, _ = make_client_with_auth(data)
    r = c.get("/voice/profiles/me", headers={"Authorization": "Bearer valid-token"})
    assert r.status_code == 200
    assert r.json()["voicestudio_profile_id"] == "voice-a"


def test_caller_cannot_accept_own_call():
    call_id = "11111111-1111-4111-8111-111111111111"
    data = {
        "calls": [
            {
                "id": call_id,
                "caller_id": USER["id"],
                "receiver_id": RECEIVER,
                "room_name": "allo-test",
                "statut": "en_attente",
            }
        ]
    }
    c, _ = make_client(data)
    r = c.post(f"/calls/{call_id}/accept")
    assert r.status_code == 403


def test_list_calls_exposes_translation_fields_for_history():
    data = {
        "calls": [
            {
                "id": "11111111-1111-4111-8111-111111111111",
                "caller_id": USER["id"],
                "receiver_id": RECEIVER,
                "room_name": "allo-test",
                "statut": "termine",
                "duree": 42,
                "translation_requested": True,
                "translation_enabled": True,
                "translation_unavailable_reason": None,
                "caller_language": "fr",
                "callee_language": "en",
            }
        ]
    }
    c, _ = make_client(data)
    r = c.get("/calls")
    assert r.status_code == 200
    call = r.json()["items"][0]
    assert call["translation_requested"] is True
    assert call["translation_enabled"] is True
    assert call["caller_language"] == "fr"
    assert call["callee_language"] == "en"
    assert call["duree"] == 42
