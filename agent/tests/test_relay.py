"""Tests du lien avec le backend `relay`, avec un transport HTTP simule.

On verifie le contrat observable : signature HMAC des requetes, lecture de l'ordre de
mission (y compris les quatre raisons de refus), declaration de consommation, et
comportement quand le backend est muet ou en erreur.
"""

from __future__ import annotations

import hashlib
import hmac
import json

import httpx
import pytest

from allo_agent.pipeline.relay import (
    Mission,
    NoRelay,
    RelayClient,
    RelayError,
    signature,
)

SECRET = "secret" + "-de-test"


def transport(handler) -> httpx.MockTransport:
    return httpx.MockTransport(handler)


def mission_json(**surcharges) -> dict:
    base = {
        "call_id": "appel-1",
        "translation_enabled": True,
        "reason": None,
        "source_language": "fr",
        "target_language": "en",
        "voice": "profil-1",
        "remaining_seconds": 900.0,
    }
    base.update(surcharges)
    return base


# --------------------------------------------------------------------- signature


def test_signature_est_deterministe_et_hexadecimale():
    corps = b'{"a":1}'

    une = signature(SECRET, corps)
    deux = signature(SECRET, corps)

    assert une == deux
    assert len(une) == 64
    assert une == hmac.new(SECRET.encode(), corps, hashlib.sha256).hexdigest()
    assert signature(SECRET, b'{"a":2}') != une


# --------------------------------------------------------------------- mission


async def test_mission_active():
    vue: dict = {}

    def handler(requete: httpx.Request) -> httpx.Response:
        vue["url"] = str(requete.url)
        vue["signature"] = requete.headers.get("X-Signature")
        vue["horodatage"] = requete.headers.get("X-Timestamp")
        return httpx.Response(200, json=mission_json())

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        mission = await relay.mission("appel-1")

    assert mission.enabled is True
    assert mission.reason is None
    assert mission.voice == "profil-1"
    assert mission.target_language == "en"
    assert mission.remaining_seconds == 900.0

    assert vue["url"] == "http://backend/internal/calls/appel-1/mission"
    # La requete est signee et horodatee (plan, section 13).
    assert vue["signature"] == signature(SECRET, b"")
    assert vue["horodatage"].isdigit()


@pytest.mark.parametrize(
    "raison", ["not_requested", "same_language", "voice_missing", "quota_exhausted"]
)
async def test_les_quatre_raisons_de_refus_sont_lues(raison: str):
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json=mission_json(
                translation_enabled=False, reason=raison, voice="", remaining_seconds=0
            ),
        )

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        mission = await relay.mission("appel-1")

    assert mission.enabled is False
    assert mission.reason == raison


async def test_mission_active_sans_profil_vocal_est_une_erreur():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json=mission_json(voice=""))

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        with pytest.raises(RelayError) as erreur:
            await relay.mission("appel-1")

    assert "profil vocal" in str(erreur.value)


async def test_backend_en_erreur_leve_une_exception_explicite():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(503, text="indisponible")

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        with pytest.raises(RelayError) as erreur:
            await relay.mission("appel-1")

    assert "503" in str(erreur.value)


async def test_mission_illisible_leve_une_exception():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"call_id": "appel-1"})

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        with pytest.raises(RelayError):
            await relay.mission("appel-1")


# --------------------------------------------------------------------- consommation


async def test_declaration_de_consommation_est_signee_et_arrondie():
    vue: dict = {}

    def handler(requete: httpx.Request) -> httpx.Response:
        vue["url"] = str(requete.url)
        vue["corps"] = requete.content
        vue["signature"] = requete.headers.get("X-Signature")
        return httpx.Response(204)

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        await relay.report_usage("appel-1", 1.2)

    assert vue["url"] == "http://backend/internal/calls/appel-1/usage"
    charge = json.loads(vue["corps"])
    # 1.2 s traduite ne doit pas devenir 1 s : `seconds > 0` est une contrainte en base.
    assert charge["translated_seconds"] == 2
    assert vue["signature"] == signature(SECRET, vue["corps"])


async def test_consommation_minimale_d_une_seconde():
    charges: list[dict] = []

    def handler(requete: httpx.Request) -> httpx.Response:
        charges.append(json.loads(requete.content))
        return httpx.Response(204)

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        await relay.report_usage("appel-1", 0.1)

    assert charges[0]["translated_seconds"] == 1


async def test_erreur_de_consommation_est_signalee():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(422, text="seconds invalide")

    async with RelayClient("http://backend", SECRET, transport=transport(handler)) as relay:
        with pytest.raises(RelayError):
            await relay.report_usage("appel-1", 5)


# --------------------------------------------------------------------- garde-fous


def test_configuration_incomplete_refusee():
    with pytest.raises(ValueError):
        RelayClient("", SECRET)
    with pytest.raises(ValueError):
        RelayClient("http://backend", "   ")


def test_mission_incoherente_refusee():
    with pytest.raises(ValueError):
        Mission(
            call_id="a",
            enabled=True,
            reason="quota_exhausted",
            source_language="fr",
            target_language="en",
            voice="v",
            remaining_seconds=0,
        )

    with pytest.raises(ValueError):
        Mission(
            call_id="a",
            enabled=False,
            reason="raison_inventee",
            source_language="fr",
            target_language="en",
            voice="",
            remaining_seconds=0,
        )


# --------------------------------------------------------------------- mode local


async def test_mode_local_traduit_toujours_sans_quota():
    relay = NoRelay(source_language="fr", target_language="en", voice="cosette")

    mission = await relay.mission("peu-importe")

    assert mission.enabled is True
    assert mission.reason is None
    assert mission.voice == "cosette"
    assert mission.remaining_seconds == float("inf")

    # Declarer une consommation ne doit rien casser.
    await relay.report_usage("peu-importe", 12.5)
