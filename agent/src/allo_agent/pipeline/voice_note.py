"""Traduction d'une note vocale : un fichier audio entre, un fichier audio sort.

Differente de l'appel en direct, et c'est important :

| | appel live | note vocale |
|---|---|---|
| entree | flux continu, decoupe par silence | un fichier deja complet |
| sortie | publication immediate des morceaux | un fichier assemble |
| urgence | latence percue par l'auditeur | on peut prendre le temps de bien faire |
| echec | on degrade, l'appel continue | on peut refuser et le dire |

Le coeur du traitement est **le meme** que pour l'appel : c'est le meme
`TranslationPipeline`, alimente par un enonce unique. Ce module ne fait que l'envelopper
pour rendre un fichier au lieu d'un flux, ce qui evite de dupliquer la logique.

Ce que ce module ne fait pas : livrer la note au destinataire. Le stockage et la
distribution appartiennent au backend `relay`.
"""

from __future__ import annotations

import time
from collections.abc import AsyncIterator
from dataclasses import dataclass, field
from typing import Any

from .flow import AudioOut, SegmentFailure, SegmentOutcome, TranslationPipeline
from .segmenter import Segmenter
from .voice_stream import VoiceStreamEvent

__all__ = ["VoiceNoteError", "VoiceNoteResult", "VoiceNoteTranslator"]


class VoiceNoteError(RuntimeError):
    """La note n'a pas pu etre traduite (aucun segment n'a abouti)."""


@dataclass(frozen=True, slots=True)
class VoiceNoteResult:
    """Resultat d'une note traduite.

    Attributes:
        audio: PCM16 24 kHz monocanal, concatenation des segments reussis.
        segments: nombre de segments produits par le decoupage.
        segments_ok: nombre de segments effectivement traduits et prononces.
        failures: echecs par segment (etage et raison), pour le diagnostic.
        elapsed_ms: duree totale du traitement, mesuree cote client.
    """

    audio: bytes
    segments: int
    segments_ok: int
    failures: tuple[SegmentFailure, ...] = ()
    elapsed_ms: float = 0.0
    outcomes: tuple[SegmentOutcome, ...] = ()

    @property
    def duration_s(self) -> float:
        """Duree de l'audio produit, en secondes (24 kHz, 16 bits, mono)."""
        return len(self.audio) / 2 / 24_000

    @property
    def complete(self) -> bool:
        """Vrai si tous les segments ont abouti."""
        return bool(self.audio) and self.segments_ok == self.segments and not self.failures


class VoiceNoteTranslator:
    """Traduit une note vocale complete.

    Example:
        >>> trad = VoiceNoteTranslator(
        ...     transcriber=deepgram, translator=gemini, synthesizer=voice_client,
        ...     source_language="fr", target_language="en", voice="402d812e",
        ... )
        >>> resultat = await trad.translate(pcm_16k)
        >>> if resultat.complete:
        ...     envoyer(resultat.audio)      # PCM16 24 kHz
    """

    def __init__(
        self,
        *,
        transcriber: Any,
        translator: Any,
        synthesizer: Any,
        source_language: str,
        target_language: str,
        voice: str,
        sample_rate: int = 16_000,
        segmenter: Segmenter | None = None,
    ) -> None:
        self._pipeline = TranslationPipeline(
            transcriber=transcriber,
            translator=translator,
            synthesizer=synthesizer,
            source_language=source_language,
            target_language=target_language,
            voice=voice,
            sample_rate=sample_rate,
            segmenter=segmenter,
        )

    @property
    def languages(self) -> tuple[str, str]:
        """Couple (langue source, langue cible)."""
        return self._pipeline.languages

    async def translate(self, pcm: bytes) -> VoiceNoteResult:
        """Traduit la note et rend l'audio assemble.

        Args:
            pcm: audio de la note, PCM16 monocanal a `sample_rate`.

        Returns:
            Le resultat. Il peut etre partiel : `complete` dit si tout a abouti.

        Raises:
            VoiceNoteError: aucun segment n'a abouti (rien a envoyer au destinataire).
        """
        debut = time.perf_counter()

        if not pcm:
            raise VoiceNoteError("note vide")

        morceaux: list[bytes] = []
        outcomes: list[SegmentOutcome] = []
        failures: list[SegmentFailure] = []
        segments = 0

        async for evenement in self._pipeline.run(pcm):
            if isinstance(evenement, AudioOut):
                morceaux.append(evenement.pcm)
            elif isinstance(evenement, SegmentOutcome):
                outcomes.append(evenement)
                segments = max(segments, evenement.segment + 1)
            elif isinstance(evenement, SegmentFailure):
                failures.append(evenement)
                segments = max(segments, evenement.segment + 1)

        audio = b"".join(morceaux)
        if not audio:
            raison = failures[0].reason if failures else "aucun segment produit"
            raise VoiceNoteError(f"traduction impossible : {raison}")

        return VoiceNoteResult(
            audio=audio,
            segments=segments,
            segments_ok=len(outcomes),
            failures=tuple(failures),
            elapsed_ms=(time.perf_counter() - debut) * 1000,
            outcomes=tuple(outcomes),
        )
