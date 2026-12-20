from tests.conftest import client


def test_health_ok():
    r = client().get("/health")
    assert r.status_code == 200
    assert r.json() == {"status": "ok"}
