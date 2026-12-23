"""Synthese en flux sur le WebSocket ``/ws/tts`` de VoiceStudio.

Pourquoi ce module existe : la route HTTP ``/v1/audio/speech`` ne sait pas streamer
(``stream=true`` n'y est pas pris en charge). Le flux continu passe par le WebSocket, qui
rend l'audio phrase par phrase. Sans lui, l'auditeur attend la fin de la synthese du
segment entier avant d'entendre quoi que ce soit.

Protocole, releve dans le code du moteur installe (``api/routers/tts_stream.py``) :

    -> client : {"text": "...", "voice": "<profile_id>", "language": "en",
                 "engine": "pockettts", "speed": 1.0}
    <- moteur : {"type": "routing", "status": ..., "reason": ...}      (optionnel)
    <- moteur : {"type": "start", "sample_rate": 24000, "channels": 1,
                 "format": "pcm16", "engine": "..."}
    <- moteur : octets PCM16 mono (morceaux de ~200 ms)
    <- moteur : {"type": "done", "duration_s": ..., "gen_time_s": ...,
                 "ttfa_ms": ..., "rtf": ...}
    <- moteur : {"type": "error", "detail": "..."}                      (en cas d'echec)

La connexion reste ouverte apres ``done`` : on enchaine les phrases sur le meme socket,
ce qui evite une poignee de main TLS/HTTP par segment.
"""

from __future__ import annotations

import asyncio
import json
from collections.abc import AsyncIterator
from dataclasses import dataclass
from typing import Any

from websockets.asyncio.client import ClientConnection, connect

__all__ = [
    "AudioChunk",
    "RoutingNotice",
    "StreamCompleted",
    "StreamStarted",
    "VoiceStreamClient",
    "VoiceStreamError",
    "VoiceStreamEvent",
]


class VoiceStreamError(RuntimeError):
    """Echec signale par le moteur (frame ``error``) ou par le transport."""


@dataclass(frozen=True, slots=True)
class RoutingNotice:
    """Indication du moteur sur le chemin de calcul choisi (informatif)."""

    status: str
    reason: str | None = None


@dataclass(frozen=True, slots=True)
class StreamStarted:
    """Premiere frame : le format de l'audio qui suit est desormais connu."""

    sample_rate: int
    channels: int
    audio_format: str
    engine: str


@dataclass(frozen=True, slots=True)
class AudioChunk:
    """Morceau d'audio brut, au format annonce par :class:`StreamStarted`."""

    pcm: bytes


@dataclass(frozen=True, slots=True)
class StreamCompleted:
    """Derniere frame : mesures fournies par le moteur pour ce segment.

    ``ttfa_ms`` (time to first audio) est la metrique qui compte pour la latence
    percue ; ``rtf`` est le facteur temps reel (1.0 = aussi long que l'audio produit).
    """

    duration_s: float
    gen_time_s: float
    ttfa_ms: float
    rtf: float


VoiceStreamEvent = RoutingNotice | StreamStarted | AudioChunk | StreamCompleted


class VoiceStreamClient:
    """Client du WebSocket de synthese, une connexion reutilisee par phrase.

    Usage :

        async with VoiceStreamClient("ws://127.0.0.1:3900/ws/tts") as client:
            async for event in client.stream("Bonjour.", voice="402d812e", language="en"):
                if isinstance(event, AudioChunk):
                    ...  # publier l'audio tout de suite
                elif isinstance(event, StreamCompleted):
                    ...  # enregistrer ttfa_ms, rtf

    Le client est volontairement mince : il ne connait ni le quota, ni l'appel, ni le
    locuteur. Il transporte du texte et rend de l'audio plus des mesures.
    """

    def __init__(
        self,
        url: str = "ws://127.0.0.1:3900/ws/tts",
        *,
        api_key: str | None = None,
        connect_timeout: float = 10.0,
        response_timeout: float = 120.0,
    ) -> None:
        """
        Args:
            url: adresse du WebSocket de synthese.
            api_key: cle exigee pour un client non local (le loopback passe sans cle).
            connect_timeout: delai maximal de poignee de main.
            response_timeout: delai maximal d'attente entre deux messages du moteur.
        """
        self._url = url
        self._api_key = (api_key or "").strip() or None
        self._connect_timeout = connect_timeout
        self._response_timeout = response_timeout
        self._socket: ClientConnection | None = None

    # ------------------------------------------------------------- cycle de vie

    async def __aenter__(self) -> VoiceStreamClient:
        await self.connect()
        return self

    async def __aexit__(self, *_exc_info: object) -> None:
        await self.close()

    async def connect(self) -> None:
        """Ouvre la connexion. Sans effet si elle est deja ouverte."""
        if self._socket is not None:
            return

        headers: dict[str, str] = {}
        if self._api_key is not None:
            headers["Authorization"] = "Bearer " + self._api_key

        try:
            self._socket = await connect(
                self._url,
                additional_headers=headers or None,
                open_timeout=self._connect_timeout,
                max_size=None,
            )
        except Exception as exc:  # noqa: BLE001 - on normalise toute erreur de transport
            raise VoiceStreamError(f"connexion impossible a {self._url} : {exc}") from exc

    async def close(self) -> None:
        """Ferme la connexion proprement (sans erreur si elle ne l'etait pas)."""
        socket, self._socket = self._socket, None
        if socket is None:
            return
        try:
            await socket.close()
        except Exception:  # noqa: BLE001 - une fermeture ratee ne doit pas masquer l'appel
            pass

    # ------------------------------------------------------------- synthese

    async def stream(
        self,
        text: str,
        *,
        voice: str,
        language: str | None = None,
        engine: str | None = None,
        speed: float = 1.0,
    ) -> AsyncIterator[VoiceStreamEvent]:
        """Demande la synthese d'un segment et rend les evenements au fil de l'eau.

        Args:
            text: texte a prononcer (deja traduit, deja decoupe).
            voice: identifiant du profil clone, ou nom d'un timbre du catalogue.
            language: code de langue cible (``fr``, ``en``, ``es``).
            engine: force un moteur pour cette requete (sinon le moteur actif).
            speed: vitesse relative de lecture.

        Yields:
            :class:`RoutingNotice`, puis :class:`StreamStarted`, des
            :class:`AudioChunk`, et enfin :class:`StreamCompleted`.

        Raises:
            VoiceStreamError: frame ``error`` du moteur, ou transport interrompu.
        """
        payload_text = text.strip()
        if not payload_text:
            return

        socket = self._require_socket()

        request: dict[str, Any] = {
            "text": payload_text,
            "voice": voice,
            "speed": speed,
        }
        if language:
            request["language"] = language
        if engine:
            request["engine"] = engine

        try:
            await socket.send(json.dumps(request))
        except Exception as exc:  # noqa: BLE001
            raise VoiceStreamError(f"envoi impossible : {exc}") from exc

        while True:
            message = await self._receive(socket)

            if isinstance(message, bytes):
                yield AudioChunk(message)
                continue

            frame = self._parse_frame(message)

            match frame.get("type"):
                case "routing":
                    yield RoutingNotice(
                        status=str(frame.get("status", "")),
                        reason=frame.get("reason"),
                    )
                case "start":
                    yield StreamStarted(
                        sample_rate=int(frame.get("sample_rate", 0)),
                        channels=int(frame.get("channels", 1)),
                        audio_format=str(frame.get("format", "pcm16")),
                        engine=str(frame.get("engine", "")),
                    )
                case "done":
                    yield StreamCompleted(
                        duration_s=float(frame.get("duration_s", 0.0)),
                        gen_time_s=float(frame.get("gen_time_s", 0.0)),
                        ttfa_ms=float(frame.get("ttfa_ms", 0.0)),
                        rtf=float(frame.get("rtf", 0.0)),
                    )
                    return
                case "error":
                    raise VoiceStreamError(str(frame.get("detail") or "erreur du moteur"))
                case autre:
                    # Le moteur peut ajouter des frames ; on les ignore plutot que de
                    # casser la lecture audio pour un message informatif inconnu.
                    _ = autre

    async def synthesize_all(
        self,
        text: str,
        *,
        voice: str,
        language: str | None = None,
        engine: str | None = None,
    ) -> tuple[bytes, StreamCompleted | None]:
        """Version simple : accumule tout l'audio et rend (pcm, mesures).

        A n'utiliser que hors temps reel (tests, previsualisation) : en appel, chaque
        :class:`AudioChunk` doit etre publie des qu'il arrive.
        """
        collected = bytearray()
        completed: StreamCompleted | None = None

        async for event in self.stream(
            text, voice=voice, language=language, engine=engine
        ):
            if isinstance(event, AudioChunk):
                collected.extend(event.pcm)
            elif isinstance(event, StreamCompleted):
                completed = event

        return bytes(collected), completed

    # ------------------------------------------------------------- interne

    def _require_socket(self) -> ClientConnection:
        if self._socket is None:
            raise VoiceStreamError("client non connecte : utiliser 'async with' ou connect()")
        return self._socket

    async def _receive(self, socket: ClientConnection) -> str | bytes:
        try:
            return await asyncio.wait_for(socket.recv(), timeout=self._response_timeout)
        except TimeoutError as exc:
            raise VoiceStreamError(
                f"aucune reponse du moteur apres {self._response_timeout} s"
            ) from exc
        except Exception as exc:  # noqa: BLE001
            raise VoiceStreamError(f"flux interrompu : {exc}") from exc

    @staticmethod
    def _parse_frame(message: str) -> dict[str, Any]:
        try:
            frame = json.loads(message)
        except json.JSONDecodeError as exc:
            raise VoiceStreamError(f"frame JSON invalide : {message[:120]}") from exc

        if not isinstance(frame, dict):
            raise VoiceStreamError(f"frame inattendue : {message[:120]}")

        return frame
