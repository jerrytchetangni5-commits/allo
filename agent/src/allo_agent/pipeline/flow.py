"""Coeur du pipeline : un enonce audio -> de l'audio traduit.

Ce module ne connait **ni LiveKit, ni le reseau**. Il recoit trois collaborateurs
(transcription, traduction, synthese) derriere des protocoles, ce qui permet de le tester
entierement avec des doublures, et de changer un service sans le toucher.

Enchainement, un enonce a la fois :

    audio PCM16 -> transcription -> decoupage -> [traduction -> synthese] x N

Principes tenus ici :

* **une panne n'arrete pas l'appel** : un etage qui echoue produit un evenement d'echec,
  l'audio original continue de passer (degradation, pas rupture) ;
* **rien n'est conserve** : aucun texte n'est ecrit, seules des mesures sortent ;
* **on publie des le premier morceau** : l'audio d'un segment part des qu'il arrive, on
  n'attend pas la fin de la phrase suivante.
"""

from __future__ import annotations

import time
from collections.abc import AsyncIterator
from dataclasses import dataclass
from typing import Protocol

from .segmenter import Segmenter
from .voice_stream import AudioChunk, StreamCompleted, VoiceStreamEvent

__all__ = [
    "AudioOut",
    "PipelineEvent",
    "SegmentFailure",
    "SegmentOutcome",
    "Synthesizer",
    "Transcriber",
    "TranslationPipeline",
    "Translator",
]


class Transcriber(Protocol):
    """Etage de reconnaissance vocale."""

    async def transcribe(self, pcm: bytes, *, sample_rate: int, language: str) -> str: ...


class Translator(Protocol):
    """Etage de traduction de texte."""

    async def translate(self, text: str, *, source: str, target: str) -> str: ...


class Synthesizer(Protocol):
    """Etage de synthese vocale en flux."""

    def stream(
        self, text: str, *, voice: str, language: str | None = None
    ) -> AsyncIterator[VoiceStreamEvent]: ...


@dataclass(frozen=True, slots=True)
class AudioOut:
    """Morceau d'audio traduit, a publier immediatement."""

    segment: int
    pcm: bytes


@dataclass(frozen=True, slots=True)
class SegmentOutcome:
    """Resultat d'un segment : mesures, plus le texte pour la transcription en direct.

    Le texte (`original`, `traduit`) ne sert qu'a l'affichage **dans l'appel** :
    il est transmis aux participants puis oublie, jamais journalise ni ecrit
    sur disque.
    """

    segment: int
    chars_in: int
    chars_out: int
    stt_ms: float
    mt_ms: float
    tts_first_chunk_ms: float
    e2e_ms: float
    audio_bytes: int
    forced_segment: bool = False
    original: str = ""
    traduit: str = ""


@dataclass(frozen=True, slots=True)
class SegmentFailure:
    """Un etage a echoue sur ce segment : l'appel continue sans traduction."""

    segment: int
    stage: str
    reason: str


PipelineEvent = AudioOut | SegmentOutcome | SegmentFailure


class TranslationPipeline:
    """Traduit un enonce complet et rend l'audio au fil de l'eau.

    Example:
        >>> pipeline = TranslationPipeline(
        ...     transcriber=deepgram,
        ...     translator=gemini,
        ...     synthesizer=voice_client,
        ...     source_language="fr",
        ...     target_language="en",
        ...     voice="402d812e",
        ... )
        >>> async for evenement in pipeline.run(enonce_pcm):
        ...     if isinstance(evenement, AudioOut):
        ...         publier(evenement.pcm)
    """

    def __init__(
        self,
        *,
        transcriber: Transcriber,
        translator: Translator,
        synthesizer: Synthesizer,
        source_language: str,
        target_language: str,
        voice: str,
        sample_rate: int = 16_000,
        segmenter: Segmenter | None = None,
    ) -> None:
        if source_language == target_language:
            raise ValueError("les deux langues sont identiques : aucune traduction a faire")
        if not voice.strip():
            raise ValueError("profil vocal manquant")

        self._transcriber = transcriber
        self._translator = translator
        self._synthesizer = synthesizer
        self._source = source_language
        self._target = target_language
        self._voice = voice
        self._sample_rate = sample_rate
        self._segmenter = segmenter or Segmenter()

    @property
    def languages(self) -> tuple[str, str]:
        """Couple (langue source, langue cible)."""
        return (self._source, self._target)

    async def run(self, pcm: bytes) -> AsyncIterator[PipelineEvent]:
        """Traite un enonce et rend les morceaux d'audio, puis les mesures.

        Args:
            pcm: audio de l'enonce, PCM16 monocanal.

        Yields:
            :class:`AudioOut` pendant la synthese, puis un :class:`SegmentOutcome` par
            segment. Un :class:`SegmentFailure` remplace la suite si un etage casse.
        """
        if not pcm:
            return

        debut = time.perf_counter()

        try:
            texte = await self._transcriber.transcribe(
                pcm, sample_rate=self._sample_rate, language=self._source
            )
        except Exception as exc:  # noqa: BLE001 - on degrade au lieu de couper l'appel
            yield SegmentFailure(segment=0, stage="stt", reason=str(exc)[:200])
            return

        stt_ms = (time.perf_counter() - debut) * 1000

        if not texte.strip():
            return

        for segment in self._segmenter.push(texte, final=True):
            async for evenement in self._traduire_et_prononcer(segment, stt_ms=stt_ms):
                yield evenement

    async def _traduire_et_prononcer(
        self, segment: object, *, stt_ms: float
    ) -> AsyncIterator[PipelineEvent]:
        """Traduit puis prononce un segment, en publiant l'audio des qu'il arrive."""
        texte = segment.text  # type: ignore[attr-defined]
        index = segment.index  # type: ignore[attr-defined]
        forced = segment.forced  # type: ignore[attr-defined]

        debut_mt = time.perf_counter()
        try:
            traduit = await self._translator.translate(
                texte, source=self._source, target=self._target
            )
        except Exception as exc:  # noqa: BLE001
            yield SegmentFailure(segment=index, stage="mt", reason=str(exc)[:200])
            return

        mt_ms = (time.perf_counter() - debut_mt) * 1000

        if not traduit.strip():
            yield SegmentFailure(segment=index, stage="mt", reason="traduction vide")
            return

        premier_morceau_ms = -1.0
        octets = 0
        debut_tts = time.perf_counter()

        try:
            async for evenement in self._synthesizer.stream(
                traduit, voice=self._voice, language=self._target
            ):
                if isinstance(evenement, AudioChunk):
                    if premier_morceau_ms < 0:
                        premier_morceau_ms = (time.perf_counter() - debut_tts) * 1000
                    octets += len(evenement.pcm)
                    yield AudioOut(segment=index, pcm=evenement.pcm)
                elif isinstance(evenement, StreamCompleted) and premier_morceau_ms < 0:
                    # Le moteur a repondu sans fournir d'audio : on garde sa mesure.
                    premier_morceau_ms = evenement.ttfa_ms
        except Exception as exc:  # noqa: BLE001
            yield SegmentFailure(segment=index, stage="tts", reason=str(exc)[:200])
            return

        yield SegmentOutcome(
            segment=index,
            chars_in=len(texte),
            chars_out=len(traduit),
            stt_ms=stt_ms,
            mt_ms=mt_ms,
            tts_first_chunk_ms=max(premier_morceau_ms, 0.0),
            e2e_ms=(time.perf_counter() - debut_tts) * 1000 + stt_ms + mt_ms,
            audio_bytes=octets,
            forced_segment=forced,
            original=texte,
            traduit=traduit,
        )
