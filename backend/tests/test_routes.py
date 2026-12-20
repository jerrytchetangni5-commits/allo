from unittest.mock import MagicMock

from fastapi.testclient import TestClient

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

    app.dependency_overrides[supabase_client.get_supabase] = override_supabase
    app.dependency_overrides[get_current_user] = override_user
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


def test_create_call_rejects_active_call():
    data = {
        "profiles": [{"id": RECEIVER}],
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": RECEIVER, "statut": "accepte"}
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
        "profiles": [{"id": RECEIVER}],
        "contacts": [
            {"user_id": RECEIVER, "contact_user_id": USER["id"], "statut": "accepte"}
        ],
    }
    c, _ = make_client(data)
    r = c.post("/calls", json={"receiver_id": RECEIVER})
    assert r.status_code == 201
    assert r.json()["call"]["statut"] == "en_attente"
    assert r.json()["livekit"]["token"] == "token-de-test"
