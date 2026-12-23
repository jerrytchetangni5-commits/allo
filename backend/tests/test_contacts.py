from tests.test_routes import USER, make_client

OTHER = "33333333-3333-4333-8333-333333333333"
THIRD = "44444444-4444-4444-8444-444444444444"

PROFILES = [
    {
        "id": USER["id"],
        "username": "lea",
        "prenom": "Lea",
        "nom": "Fontaine",
        "langue": "fr",
        "telephone": "+33600000001",
    },
    {
        "id": OTHER,
        "username": "nina",
        "prenom": "Nina",
        "nom": "Martin",
        "langue": "en",
        "telephone": "+33600000002",
    },
    {
        "id": THIRD,
        "username": "mateo",
        "prenom": "Mateo",
        "nom": "Alvarez",
        "langue": "es",
        "telephone": "+33600000003",
    },
]


def test_search_requires_two_characters():
    c, _ = make_client({"profiles": PROFILES})
    r = c.get("/api/users/search?q=n")
    assert r.status_code == 200
    assert r.json()["items"] == []


def test_search_returns_public_profiles_without_phone_or_self():
    c, _ = make_client({"profiles": PROFILES})
    r = c.get("/api/users/search?q=ni")
    assert r.status_code == 200
    items = r.json()["items"]
    assert [item["id"] for item in items] == [OTHER]
    assert items[0]["username"] == "nina"
    assert "telephone" not in items[0]
    assert items[0]["relation"] == "none"


def test_search_matches_by_name_and_reports_relation():
    data = {
        "profiles": PROFILES,
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": OTHER, "statut": "accepte"},
            {"user_id": OTHER, "contact_user_id": USER["id"], "statut": "accepte"},
            {"user_id": THIRD, "contact_user_id": USER["id"], "statut": "en_attente"},
        ],
    }
    c, _ = make_client(data)
    r = c.get("/api/users/search?q=martin")
    assert r.status_code == 200
    items = {item["id"]: item for item in r.json()["items"]}
    assert items[OTHER]["relation"] == "contact"

    r = c.get("/api/users/search?q=alvarez")
    items = {item["id"]: item for item in r.json()["items"]}
    assert items[THIRD]["relation"] == "pending_in"


def test_add_contact_creates_pending_then_reciprocal_accepts():
    c, fake = make_client({"profiles": PROFILES, "contacts": []})
    r = c.post("/api/contacts", json={"contact_user_id": OTHER})
    assert r.status_code == 201
    assert r.json()["statut"] == "en_attente"
    rows = fake.data["contacts"]
    assert any(
        row["user_id"] == USER["id"]
        and row["contact_user_id"] == OTHER
        and row["statut"] == "en_attente"
        for row in rows
    )


def test_reciprocal_add_accepts_both_directions():
    data = {
        "profiles": PROFILES,
        "contacts": [
            {"user_id": OTHER, "contact_user_id": USER["id"], "statut": "en_attente"}
        ],
    }
    c, fake = make_client(data)
    r = c.post("/api/contacts", json={"contact_user_id": OTHER})
    assert r.status_code == 201
    assert r.json()["statut"] == "accepte"
    pairs = {(row["user_id"], row["contact_user_id"]): row["statut"] for row in fake.data["contacts"]}
    assert pairs[(USER["id"], OTHER)] == "accepte"
    assert pairs[(OTHER, USER["id"])] == "accepte"


def test_accept_incoming_request_creates_reciprocal_link():
    data = {
        "profiles": PROFILES,
        "contacts": [
            {"user_id": OTHER, "contact_user_id": USER["id"], "statut": "en_attente"}
        ],
    }
    c, fake = make_client(data)
    r = c.post(f"/api/contacts/{OTHER}/accept")
    assert r.status_code == 200
    assert r.json()["statut"] == "accepte"
    assert r.json()["contact"]["id"] == OTHER
    pairs = {(row["user_id"], row["contact_user_id"]): row["statut"] for row in fake.data["contacts"]}
    assert pairs[(USER["id"], OTHER)] == "accepte"
    assert pairs[(OTHER, USER["id"])] == "accepte"


def test_list_contacts_returns_accepted_and_requests():
    data = {
        "profiles": PROFILES,
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": OTHER, "statut": "accepte"},
            {"user_id": OTHER, "contact_user_id": USER["id"], "statut": "accepte"},
            {"user_id": THIRD, "contact_user_id": USER["id"], "statut": "en_attente"},
        ],
    }
    c, _ = make_client(data)
    r = c.get("/api/contacts")
    assert r.status_code == 200
    body = r.json()
    assert [item["id"] for item in body["items"]] == [OTHER]
    assert [item["id"] for item in body["incoming"]] == [THIRD]
    assert body["outgoing"] == []


def test_add_contact_rejects_self_and_unknown_user():
    c, _ = make_client({"profiles": PROFILES})
    r = c.post("/api/contacts", json={"contact_user_id": USER["id"]})
    assert r.status_code == 400
    r = c.post("/api/contacts", json={"contact_user_id": "99999999-9999-4999-8999-999999999999"})
    assert r.status_code == 404


def test_delete_contact_removes_both_directions():
    data = {
        "profiles": PROFILES,
        "contacts": [
            {"user_id": USER["id"], "contact_user_id": OTHER, "statut": "accepte"},
            {"user_id": OTHER, "contact_user_id": USER["id"], "statut": "accepte"},
        ],
    }
    c, fake = make_client(data)
    r = c.delete(f"/api/contacts/{OTHER}")
    assert r.status_code == 204
    assert fake.data["contacts"] == []
