"""Tests du client de synthese en flux.

On ne depend pas de VoiceStudio : un faux moteur local parle le meme protocole
(``start`` / octets / ``done`` / ``error``). Les tests verifient donc le contrat observable
— ordre des evenements, contenu de la requete, en-tete d'authentification, erreurs — sans
reseau externe ni modele.
"""

from __future__ import annotations

import asyncio
import json
from contextlib import asynccontextmanager
from typing import Any

import pytest
from websockets.asyncio.server import serve

from allo_agent.pipeline.voice_stream import (
    AudioChunk,
    RoutingNotice,
    StreamCompleted,
    StreamStarted,
    VoiceStreamClient,
    VoiceStreamError,
)


@asynccontextmanager
async def faux_moteur(handler):
    """Demarre un serveur WebSocket local et rend son URL, plus la liste des requetes."""
    recues: list[dict[str, Any]] = []
    headers: list[Any] = []

    async def enveloppe(websocket):
        headers.append(websocket.request.headers)
        await handler(websocket, recues)

    async with serve(enveloppe, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        yield f"ws://127.0.0.1:{port}/ws/tts", recues, headers


async def flux_nominal(websocket, recues):
    """Un segment complet : routing, start, deux morceaux audio, done."""
    recues.append(json.loads(await websocket.recv()))

    await websocket.send(json.dumps({"type": "routing", "status": "ok", "reason": None}))
    await websocket.send(
        json.dumps(
            {
                "type": "start",
                "sample_rate": 24000,
                "channels": 1,
                "format": "pcm16",
                "engine": "pockettts",
            }
        )
    )
    await websocket.send(b"\x01\x02" * 10)
    await websocket.send(b"\x03\x04" * 5)
    await websocket.send(
        json.dumps(
            {
                "type": "done",
                "duration_s": 1.5,
                "gen_time_s": 0.4,
                "ttfa_ms": 180.0,
                "rtf": 0.27,
            }
        )
    )


# --------------------------------------------------------------------- cas nominal


async def test_le_flux_produit_les_evenements_dans_l_ordre():
    async with faux_moteur(flux_nominal) as (url, recues, _headers):
        async with VoiceStreamClient(url) as client:
            evenements = [
                evenement
                async for evenement in client.stream(
                    "Bonjour le monde.", voice="profil-1", language="en", engine="pockettts"
                )
            ]

    types = [type(evenement) for evenement in evenements]
    assert types == [
        RoutingNotice,
        StreamStarted,
        AudioChunk,
        AudioChunk,
        StreamCompleted,
    ]

    demarrage = evenements[1]
    assert demarrage.sample_rate == 24000
    assert demarrage.audio_format == "pcm16"
    assert demarrage.engine == "pockettts"

    # L'audio n'est pas altere et arrive dans l'ordre.
    assert evenements[2].pcm == b"\x01\x02" * 10
    assert evenements[3].pcm == b"\x03\x04" * 5

    fin = evenements[4]
    assert fin.duration_s == pytest.approx(1.5)
    assert fin.gen_time_s == pytest.approx(0.4)
    assert fin.ttfa_ms == pytest.approx(180.0)
    assert fin.rtf == pytest.approx(0.27)

    # La requete envoyee contient exactement ce qu'attend le moteur.
    assert recues == [
        {"text": "Bonjour le monde.", "voice": "profil-1", "speed": 1.0,
         "language": "en", "engine": "pockettts"}
    ]


async def test_le_texte_est_nettoye_avant_envoi():
    async with faux_moteur(flux_nominal) as (url, recues, _headers):
        async with VoiceStreamClient(url) as client:
            async for _ in client.stream("  Bonjour.  ", voice="p1"):
                pass

    assert recues[0]["text"] == "Bonjour."
    # Les champs facultatifs absents ne sont pas envoyes.
    assert "language" not in recues[0]
    assert "engine" not in recues[0]


async def test_synthesize_all_accumule_l_audio():
    async with faux_moteur(flux_nominal) as (url, _recues, _headers):
        async with VoiceStreamClient(url) as client:
            pcm, mesures = await client.synthesize_all("Bonjour.", voice="p1")

    assert pcm == b"\x01\x02" * 10 + b"\x03\x04" * 5
    assert mesures is not None
    assert mesures.ttfa_ms == pytest.approx(180.0)


# --------------------------------------------------------------------- conversation


async def test_deux_segments_sur_la_meme_connexion():
    async def deux_reponses(websocket, recues):
        for _ in range(2):
            recues.append(json.loads(await websocket.recv()))
            await websocket.send(
                json.dumps({"type": "start", "sample_rate": 24000, "channels": 1,
                            "format": "pcm16", "engine": "pockettts"})
            )
            await websocket.send(b"\x00\x01")
            await websocket.send(
                json.dumps({"type": "done", "duration_s": 0.1, "gen_time_s": 0.05,
                            "ttfa_ms": 20.0, "rtf": 0.5})
            )

    async with faux_moteur(deux_reponses) as (url, recues, headers):
        async with VoiceStreamClient(url) as client:
            premier, _ = await client.synthesize_all("Premier.", voice="p1")
            second, _ = await client.synthesize_all("Second.", voice="p1")

    assert premier == b"\x00\x01"
    assert second == b"\x00\x01"
    assert [requete["text"] for requete in recues] == ["Premier.", "Second."]
    # Une seule poignee de main pour les deux segments.
    assert len(headers) == 1


# --------------------------------------------------------------------- erreurs


async def test_une_frame_error_leve_une_exception_explicite():
    async def moteur_en_erreur(websocket, _recues):
        await websocket.recv()
        await websocket.send(
            json.dumps({"type": "error", "detail": "profil vocal inconnu"})
        )

    async with faux_moteur(moteur_en_erreur) as (url, _recues, _headers):
        async with VoiceStreamClient(url) as client:
            with pytest.raises(VoiceStreamError) as erreur:
                async for _ in client.stream("Bonjour.", voice="inconnu"):
                    pass

    assert "profil vocal inconnu" in str(erreur.value)


async def test_une_frame_json_invalide_leve_une_exception():
    async def moteur_bavard(websocket, _recues):
        await websocket.recv()
        await websocket.send("ceci n'est pas du json")

    async with faux_moteur(moteur_bavard) as (url, _recues, _headers):
        async with VoiceStreamClient(url) as client:
            with pytest.raises(VoiceStreamError):
                async for _ in client.stream("Bonjour.", voice="p1"):
                    pass


async def test_un_moteur_muet_declenche_le_delai_maximal():
    async def moteur_muet(websocket, _recues):
        await websocket.recv()
        await asyncio.sleep(5)

    async with faux_moteur(moteur_muet) as (url, _recues, _headers):
        async with VoiceStreamClient(url, response_timeout=0.2) as client:
            with pytest.raises(VoiceStreamError) as erreur:
                async for _ in client.stream("Bonjour.", voice="p1"):
                    pass

    assert "aucune reponse" in str(erreur.value)


async def test_client_non_connecte_refuse_de_streamer():
    client = VoiceStreamClient("ws://127.0.0.1:1/ws/tts")

    with pytest.raises(VoiceStreamError) as erreur:
        async for _ in client.stream("Bonjour.", voice="p1"):
            pass

    assert "non connecte" in str(erreur.value)


async def test_un_texte_vide_n_envoie_rien():
    async with faux_moteur(flux_nominal) as (url, recues, _headers):
        async with VoiceStreamClient(url) as client:
            assert [evenement async for evenement in client.stream("   ", voice="p1")] == []

    assert recues == []


# --------------------------------------------------------------------- authentification


async def test_la_cle_est_envoyee_en_bearer_et_nettoyee():
    async with faux_moteur(flux_nominal) as (url, _recues, entetes):
        async with VoiceStreamClient(url, api_key="  secret-de-test  ") as client:
            assert client._api_key == "secret-de-test"
            async for _ in client.stream("Bonjour.", voice="p1"):
                pass

    assert entetes[0]["Authorization"] == "Bearer secret-de-test"


async def test_sans_cle_aucun_en_tete_authorization():
    async with faux_moteur(flux_nominal) as (url, _recues, entetes):
        async with VoiceStreamClient(url) as client:
            async for _ in client.stream("Bonjour.", voice="p1"):
                pass

    assert "Authorization" not in entetes[0]
