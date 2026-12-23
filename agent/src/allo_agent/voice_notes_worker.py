"""Worker des notes vocales : consomme `voice_messages.en_attente` et livre la traduction.

Contrairement au worker LiveKit (appels en direct), ce worker interroge le backend
FastAPI par polling : il reserve une note, telecharge l'audio original, le decode,
le traduit avec `VoiceNoteTranslator`, encode l'audio traduit en `.m4a` et le renvoie
au backend qui le stocke dans le bucket prive `voice-notes`.

Le traitement ne conserve aucun audio ni transcription sur disque ; seul le backend
stocke les octets dans Supabase Storage.
"""

from __future__ import annotations

import asyncio
import logging
from typing import Any

from .pipeline.audio_codec import (
    AudioCodecError,
    decode_audio_to_pcm16,
    encode_pcm16_to_m4a,
)
from .pipeline.relay import RelayClient, RelayError, VoiceNoteJob
from .pipeline.segmenter import Segmenter
from .pipeline.voice_note import VoiceNoteError, VoiceNoteTranslator

logger = logging.getLogger("allo_agent.voice_notes")

__all__ = ["VoiceNotesWorker"]


class VoiceNotesWorker:
    """Traite les notes vocales une par une jusqu'a ce que la file soit vide."""

    def __init__(
        self,
        *,
        relay: Any,
        transcriber: Any,
        translator: Any,
        synthesizer: Any,
        segment_chars: int = 180,
        input_sample_rate: int = 16_000,
        output_sample_rate: int = 24_000,
        poll_interval: float = 2.0,
    ) -> None:
        self._relay = relay
        self._transcriber = transcriber
        self._translator = translator
        self._synthesizer = synthesizer
        self._segment_chars = segment_chars
        self._input_sample_rate = input_sample_rate
        self._output_sample_rate = output_sample_rate
        self._poll_interval = poll_interval

    async def process_one(self) -> bool:
        """Reserve et traite une note. Rend `False` si la file est vide."""
        job = await self._relay.claim_voice_message()
        if job is None:
            return False
        await self._process_job(job)
        return True

    async def drain(self) -> int:
        """Traite toute la file disponible ; rend le nombre de notes traitees."""
        count = 0
        while await self.process_one():
            count += 1
        return count

    async def run_forever(self, *, stop: asyncio.Event | None = None) -> None:
        """Boucle de service : draine la file puis attend `poll_interval`."""
        while stop is None or not stop.is_set():
            try:
                traite = await self.process_one()
            except RelayError as exc:
                logger.error("backend injoignable : %s", exc)
                traite = False
            if traite:
                continue
            if stop is None:
                await asyncio.sleep(self._poll_interval)
            else:
                try:
                    await asyncio.wait_for(stop.wait(), timeout=self._poll_interval)
                except TimeoutError:
                    pass

    # ------------------------------------------------------------------ interne

    async def _process_job(self, job: VoiceNoteJob) -> None:
        try:
            if job.source_language == job.target_language:
                # Rien a traduire : la note originale est deja lisible par le destinataire.
                await self._relay.update_voice_message(
                    job.voice_message_id, statut="termine"
                )
                return

            if not job.voice.strip():
                raise VoiceNoteError(
                    "profil vocal absent ou consentement non accorde pour l'expediteur"
                )

            original = await self._relay.voice_message_audio(job.voice_message_id)
            if not original:
                raise VoiceNoteError("audio original vide")
            pcm = decode_audio_to_pcm16(original, sample_rate=self._input_sample_rate)

            traducteur = VoiceNoteTranslator(
                transcriber=self._transcriber,
                translator=self._translator,
                synthesizer=self._synthesizer,
                source_language=job.source_language,
                target_language=job.target_language,
                voice=job.voice,
                sample_rate=self._input_sample_rate,
                segmenter=Segmenter(max_chars=self._segment_chars),
            )
            resultat = await traducteur.translate(pcm)
            traduit = encode_pcm16_to_m4a(
                resultat.audio, sample_rate=self._output_sample_rate
            )
            await self._relay.upload_voice_message_audio(
                job.voice_message_id, traduit, content_type="audio/mp4"
            )
            transcription = " ".join(o.original for o in resultat.outcomes).strip()
            traduction = " ".join(o.traduit for o in resultat.outcomes).strip()
            await self._relay.update_voice_message(
                job.voice_message_id,
                statut="termine",
                transcription=transcription or None,
                traduction=traduction or None,
            )
            logger.info(
                "note %s traduite (%s -> %s, %d segment(s))",
                job.voice_message_id,
                job.source_language,
                job.target_language,
                resultat.segments_ok,
            )
        except (VoiceNoteError, AudioCodecError) as exc:
            logger.warning("note %s en echec : %s", job.voice_message_id, exc)
            await self._mark_error(job)
        except Exception as exc:  # noqa: BLE001 - une note en echec ne bloque pas la file
            logger.exception("note %s : erreur inattendue (%s)", job.voice_message_id, exc)
            await self._mark_error(job)

    async def _mark_error(self, job: VoiceNoteJob) -> None:
        try:
            await self._relay.update_voice_message(job.voice_message_id, statut="erreur")
        except Exception as exc:  # noqa: BLE001
            logger.error(
                "note %s : impossible de marquer l'echec (%s)",
                job.voice_message_id,
                exc,
            )
