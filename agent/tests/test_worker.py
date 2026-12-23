"""Tests du comportement du worker avant toute connexion LiveKit.

Ce qui est verifie ici tient en une phrase : **si le backend refuse, le worker ne rejoint
pas la salle et ne publie rien**. C'est la degradation attendue — l'audio original
continue de passer parce qu'aucune piste traduite n'existe.

On remplace `rtc.Room` par une doublure qui echoue si elle est utilisee : si le test passe,
c'est la preuve que le refus est traite avant toute connexion.
"""

from __future__ import annotations

import pytest

from allo_agent.pipeline import worker as module_worker
from allo_agent.pipeline.relay import Mission, RelayError
from allo_agent.pipeline.worker import TranslationWorker, WorkerConfig


class FauxRelay:
    def __init__(self, *, mission: Mission | None = None, erreur: Exception | None = None) -> None:
        self._mission = mission
        self._erreur = erreur
        self.appels: list[str] = []
        self.consommations: list[tuple[str, float]] = []

    async def mission(self, call_id: str) -> Mission:
        self.appels.append(call_id)
        if self._erreur:
            raise self._erreur
        assert self._mission is not None
        return self._mission

    async def report_usage(self, call_id: str, seconds: float) -> None:
        self.consommations.append((call_id, seconds))


class RoomInterdit:
    """Doublure qui echoue : aucune connexion ne doit avoir lieu."""

    def __init__(self) -> None:
        raise AssertionError("le worker ne devait pas se connecter a LiveKit")


def config() -> WorkerConfig:
    return WorkerConfig(
        livekit_url="ws://127.0.0.1:7880",
        livekit_api_key="cle",
        livekit_api_secret="secret",
        room_name="salle-test",
        source_language="fr",
        target_language="en",
        voice="profil-1",
    )


def mission(*, enabled: bool, reason: str | None) -> Mission:
    return Mission(
        call_id="appel-1",
        enabled=enabled,
        reason=reason,
        source_language="fr",
        target_language="en",
        voice="profil-1" if enabled else "",
        remaining_seconds=600.0 if enabled else 0.0,
    )


async def test_refus_du_backend_empeche_toute_connexion(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(module_worker.rtc, "Room", RoomInterdit)
    relay = FauxRelay(mission=mission(enabled=False, reason="quota_exhausted"))

    worker = TranslationWorker(
        config(), transcriber=object(), translator=object(), synthesizer=object(), relay=relay
    )

    # Aucune exception : le worker s'arrete proprement, sans publier de piste.
    await worker.run()

    assert relay.appels == ["salle-test"]


async def test_backend_muet_est_traite_comme_un_refus(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(module_worker.rtc, "Room", RoomInterdit)
    relay = FauxRelay(erreur=RelayError("backend 503"))

    worker = TranslationWorker(
        config(), transcriber=object(), translator=object(), synthesizer=object(), relay=relay
    )

    await worker.run()

    assert relay.appels == ["salle-test"]


async def test_langues_et_voix_viennent_de_la_mission():
    """La mission fait foi : le worker ne redecide pas des langues de l'appel."""
    mission_backend = Mission(
        call_id="appel-1",
        enabled=True,
        reason=None,
        source_language="es",
        target_language="en",
        voice="profil-autre",
        remaining_seconds=120.0,
    )
    relay = FauxRelay(mission=mission_backend)
    worker = TranslationWorker(
        config(), transcriber=object(), translator=object(), synthesizer=object(), relay=relay
    )

    obtenue = await worker._mission()  # noqa: SLF001 - on teste la resolution de la mission

    assert (obtenue.source_language, obtenue.target_language) == ("es", "en")
    assert obtenue.voice == "profil-autre"


async def test_sans_backend_le_mode_local_est_utilise():
    worker = TranslationWorker(
        config(),
        transcriber=object(),
        translator=object(),
        synthesizer=object(),
        allow_without_quota=True,
    )

    obtenue = await worker._mission()  # noqa: SLF001

    assert obtenue.enabled is True
    assert obtenue.call_id == "salle-test"
    assert obtenue.voice == "profil-1"


def test_config_invalide_refusee():
    with pytest.raises(ValueError):
        WorkerConfig(
            livekit_url="ws://127.0.0.1:7880",
            livekit_api_key="cle",
            livekit_api_secret="secret",
            room_name="salle",
            source_language="fr",
            target_language="fr",
            voice="profil-1",
        )

    with pytest.raises(ValueError):
        WorkerConfig(
            livekit_url="ws://127.0.0.1:7880",
            livekit_api_key="cle",
            livekit_api_secret="secret",
            room_name="salle",
            source_language="fr",
            target_language="en",
            voice="   ",
        )


def test_sans_backend_ni_autorisation_refuse_de_demarrer():
    """Un oubli de configuration ne doit jamais produire un appel sans quota."""

    with pytest.raises(ValueError) as erreur:
        TranslationWorker(
            config(), transcriber=object(), translator=object(), synthesizer=object()
        )

    assert "quota" in str(erreur.value)
