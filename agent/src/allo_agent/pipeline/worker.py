"""Worker de traduction : un participant LiveKit qui traduit la voix en direct.

Repartition des responsabilites :

* **ce module** : le transport. Connexion a la salle, lecture des pistes audio distantes,
  decoupage en enonces, publication de la piste traduite.
* **`flow.py`** : le pipeline lui-meme, teste sans LiveKit.
* **`segmenter.py`, `utterance.py`, `transcribe.py`, `translate.py`, `voice_stream.py`** :
  les etages, injectes dans le worker.

Un worker traduit **un** sens (A -> B). Pour un appel traduit dans les deux sens, on en
lance deux avec des couples de langues inverses : plus simple a raisonner qu'un agent
bidirectionnel, et cela colle au quota du backend (un appel traduit actif a la fois).

Ce que le worker ne fait pas : comptes, quotas, consentements. Ces decisions appartiennent
au backend `relay` ; le worker recoit un ordre de mission deja valide.
"""

from __future__ import annotations

import asyncio
import contextlib
import json
import logging
import time
from collections.abc import AsyncIterator
from dataclasses import dataclass
from typing import Any

from livekit import api as livekit_api
from livekit import rtc

from .audio import duration_s
from .flow import AudioOut, SegmentFailure, SegmentOutcome, TranslationPipeline
from .segmenter import Segmenter
from .relay import Mission, NoRelay, RelayClient, RelayError
from .utterance import UtteranceDetector, UtteranceSettings

__all__ = ["TranslationWorker", "WorkerConfig"]

logger = logging.getLogger("allo_agent.worker")

# VoiceStudio et LiveKit travaillent en 24 kHz mono pour la sortie audio.
_PUBLISH_SAMPLE_RATE = 24_000


@dataclass(frozen=True, slots=True)
class ParticipantPlan:
    """Ce que l'agent doit faire des mots d'un participant.

    `language` est la langue qu'il parle, `target_language` celle de l'autre
    participant, et `voice` le profil vocal clone qui doit prononcer la
    traduction : chacun reste reconnaissable dans son propre timbre.
    """

    identity: str
    language: str
    voice: str
    target_language: str


@dataclass(frozen=True, slots=True)
class WorkerConfig:
    """Parametres d'une mission de traduction.

    Attributes:
        room_name: salle LiveKit concernee.
        source_language: langue parlee par l'emetteur.
        target_language: langue de l'auditeur.
        voice: profil vocal clone a utiliser pour la synthese.
        identity: nom du participant technique dans la salle.
        input_sample_rate: frequence de lecture des pistes distantes.
    """

    livekit_url: str
    livekit_api_key: str
    livekit_api_secret: str
    room_name: str
    source_language: str
    target_language: str
    voice: str
    identity: str = "allo-translator"
    input_sample_rate: int = 16_000
    participants: tuple[ParticipantPlan, ...] = ()

    def __post_init__(self) -> None:
        if not self.livekit_url.strip():
            raise ValueError("LIVEKIT_URL manquant")
        if not self.livekit_api_key.strip() or not self.livekit_api_secret.strip():
            raise ValueError("identifiants LiveKit manquants")
        if not self.room_name.strip():
            raise ValueError("nom de salle manquant")
        if self.participants:
            for plan in self.participants:
                if not plan.identity.strip() or not plan.voice.strip():
                    raise ValueError("plan de participant incomplet")
                if plan.language == plan.target_language:
                    raise ValueError(f"langues identiques pour {plan.identity}")
        else:
            if self.source_language == self.target_language:
                raise ValueError("langues identiques : rien a traduire")
            if not self.voice.strip():
                raise ValueError("profil vocal manquant")
        if self.input_sample_rate <= 0:
            raise ValueError("input_sample_rate doit etre strictement positif")

    def token(self) -> str:
        """Jeton de connexion, limite a cette salle et a ce participant."""
        grants = livekit_api.VideoGrants(
            room_join=True,
            room=self.room_name,
            can_publish=True,
            can_subscribe=True,
            # Sans cette permission, le serveur jette en silence les messages de
            # transcription : l'appel fonctionne, mais rien ne s'affiche.
            can_publish_data=True,
        )
        return (
            livekit_api.AccessToken(self.livekit_api_key, self.livekit_api_secret)
            .with_identity(self.identity)
            .with_name("Allo — traduction")
            .with_grants(grants)
            .to_jwt()
        )


@contextlib.asynccontextmanager
async def _ouverts(objets: dict[str, Any]) -> AsyncIterator[None]:
    """Ouvre les etages qui ont un cycle de vie (client HTTP, WebSocket), puis les ferme.

    Un etage sans `__aenter__` est ignore : le worker n'impose pas de contrat de fermeture
    a des collaborateurs qui n'en ont pas besoin.
    """
    pile = contextlib.AsyncExitStack()
    async with pile:
        for objet in objets.values():
            if hasattr(objet, "__aenter__"):
                await pile.enter_async_context(objet)
        yield


class TranslationWorker:
    """Traduit en continu les pistes audio des autres participants.

    Example:
        >>> worker = TranslationWorker(
        ...     config,
        ...     transcriber=deepgram,
        ...     translator=gemini,
        ...     synthesizer=voice_stream_client,
        ... )
        >>> await worker.run()          # jusqu'a annulation de la tache
    """

    def __init__(
        self,
        config: WorkerConfig,
        *,
        transcriber: Any,
        translator: Any,
        synthesizer: Any,
        utterance_settings: UtteranceSettings | None = None,
        max_segment_chars: int = 180,
        preheat: bool = True,
        relay: RelayClient | NoRelay | None = None,
        call_id: str | None = None,
        allow_without_quota: bool = False,
        room: Any | None = None,
    ) -> None:
        self._config = config
        self._transcriber = transcriber
        self._translator = translator
        self._synthesizer = synthesizer
        self._settings = utterance_settings or UtteranceSettings()
        self._max_segment_chars = max_segment_chars
        self._preheat = preheat

        # Ferme par defaut : sans backend de quota, on refuse de demarrer. Un appel
        # traduit sans verification de consentement ni de quota ne doit pas pouvoir
        # arriver par oubli de configuration ; il faut le demander explicitement.
        if relay is None:
            if not allow_without_quota:
                raise ValueError(
                    "aucun backend de quota : fournir relay=... ou allow_without_quota=True "
                    "(essai local explicite, sans consentement ni quota)"
                )
            relay = NoRelay(
                source_language=config.source_language,
                target_language=config.target_language,
                voice=config.voice,
            )

        self._relay = relay
        self._call_id = call_id or config.room_name
        # Salle deja connectee par l'appelant (worker LiveKit dispatche). Dans ce cas le
        # worker ne cree ni ne ferme la connexion : il publie dans la salle qu'on lui donne.
        self._external_room = room

    async def run(self) -> None:
        """Se connecte a la salle et traduit jusqu'a annulation de la tache.

        En mode sans backend, un avertissement est journalise a chaque demarrage : un
        essai local ne doit jamais passer pour un appel en production.

        Puis :

        L'ordre de mission est demande **avant** toute connexion : si le backend refuse
        (pas de consentement, quota epuise, langues identiques), le worker ne rejoint pas
        la salle et ne publie aucune piste. L'audio original continue donc de passer :
        c'est la degradation attendue, pas une erreur.
        """
        config = self._config

        if isinstance(self._relay, NoRelay):
            logger.warning(
                "AUCUN QUOTA VERIFIE : mode local (ni consentement, ni quota). Essai uniquement."
            )

        mission = await self._mission()

        if not mission.enabled:
            logger.info(
                "traduction non demarree (%s) pour l'appel %s", mission.reason, mission.call_id
            )
            return

        plans = config.participants or (
            ParticipantPlan(
                identity="*",
                language=mission.source_language,
                voice=mission.voice,
                target_language=mission.target_language,
            ),
        )

        room = self._external_room if self._external_room is not None else rtc.Room()
        if self._external_room is None:
            await room.connect(config.livekit_url, config.token())
        logger.info("connecte a la salle %s en tant que %s", config.room_name, config.identity)

        # Une piste par locuteur : « traduit-<identite> » porte ses mots dans la
        # langue de l'autre, avec SA voix clonee. Chaque cote n'ecoute donc que
        # la piste de l'autre participant, jamais la voix d'origine.
        sources: dict[str, rtc.AudioSource] = {}
        files: dict[str, asyncio.Queue[bytes]] = {}
        pipelines: dict[str, TranslationPipeline] = {}
        for plan in plans:
            nom = self._nom_piste(plan)
            source = rtc.AudioSource(_PUBLISH_SAMPLE_RATE, 1)
            piste = rtc.LocalAudioTrack.create_audio_track(nom, source)
            await room.local_participant.publish_track(piste, self._options_publication())
            sources[plan.identity] = source
            files[plan.identity] = asyncio.Queue()
            pipelines[plan.identity] = TranslationPipeline(
                transcriber=self._transcriber,
                translator=self._translator,
                synthesizer=self._synthesizer,
                source_language=plan.language,
                target_language=plan.target_language,
                voice=plan.voice,
                sample_rate=config.input_sample_rate,
                segmenter=Segmenter(max_chars=self._max_segment_chars),
            )
            logger.info(
                "piste %s publiee (%s -> %s, voix %s)",
                nom,
                plan.language,
                plan.target_language,
                plan.voice,
            )

        taches: set[asyncio.Task[None]] = set()

        def suivre(track: rtc.Track, _publication: object, participant: object) -> None:
            if not isinstance(track, rtc.RemoteAudioTrack):
                return
            identite = getattr(participant, "identity", "?")
            file = files.get(identite) or files.get("*")
            if file is None:
                logger.info("piste audio ignoree pour %s (aucun plan pour ce participant)", identite)
                return
            logger.info("piste audio detectee pour %s", identite)
            tache = asyncio.create_task(self._lire_piste(track, file))
            taches.add(tache)
            tache.add_done_callback(taches.discard)

        room.on("track_subscribed", suivre)

        # Les pistes deja presentes avant notre arrivee ne declenchent pas l'evenement.
        for participant in room.remote_participants.values():
            for publication in participant.track_publications.values():
                if publication.track is not None:
                    suivre(publication.track, publication, participant)

        etages = {
            "transcriber": self._transcriber,
            "translator": self._translator,
            "synthesizer": self._synthesizer,
        }

        try:
            async with _ouverts(etages):
                if self._preheat:
                    for plan in plans:
                        await self._prechauffer(plan.voice, plan.target_language)

                await asyncio.gather(
                    *(
                        self._boucle(
                            files[plan.identity],
                            pipelines[plan.identity],
                            sources[plan.identity],
                            plan,
                            room,
                        )
                        for plan in plans
                    )
                )
        finally:
            for tache in taches:
                tache.cancel()
            if self._external_room is None:
                await room.disconnect()
            logger.info("deconnecte de la salle %s", config.room_name)

    # ------------------------------------------------------------------ interne

    async def _prechauffer(self, voice: str, language: str) -> None:
        """Charge le moteur de synthese avant le premier vrai segment.

        Mesure du 18/12 : le premier appel apres demarrage du moteur coute ~41 s
        (chargement des poids). Sans prechauffage, l'auditeur du premier appel de la
        journee subit ce silence. On synthetise donc une phrase vide de sens et on jette
        l'audio ; ce qui reste a mesurer est le cout utile.
        """
        debut = time.perf_counter()
        try:
            async for _ in self._synthesizer.stream(
                "Bonjour.", voice=voice, language=language
            ):
                pass
        except Exception as exc:  # noqa: BLE001 - un prechauffage rate n'empeche rien
            logger.warning("prechauffage impossible : %s", exc)
            return

        logger.info(
            "moteur de synthese prechauffe en %.0f ms", (time.perf_counter() - debut) * 1000
        )

    async def _mission(self) -> Mission:
        """Obtient l'ordre de mission ; en cas de backend muet, on refuse de traduire."""
        if isinstance(self._relay, NoRelay):
            return await self._relay.mission(self._call_id)

        try:
            return await self._relay.mission(self._call_id)
        except RelayError as exc:
            # Prudent : sans ordre valide, on ne traduit pas (consentement, quota).
            logger.error("ordre de mission illisible : %s", exc)
            return Mission(
                call_id=self._call_id,
                enabled=False,
                reason="voice_missing",
                source_language=self._config.source_language,
                target_language=self._config.target_language,
                voice="",
                remaining_seconds=0.0,
            )

    async def _declarer(self, secondes: float) -> None:
        """Declare la consommation ; un echec ne doit pas couper l'appel."""
        try:
            await self._relay.report_usage(self._call_id, secondes)
        except (RelayError, Exception) as exc:  # noqa: BLE001 - la mesure ne casse jamais l'appel
            logger.warning("consommation non transmise (%.1f s) : %s", secondes, exc)

    @staticmethod
    def _nom_piste(plan: ParticipantPlan) -> str:
        """Nom de la piste qui porte les mots traduits d'un participant."""
        return "traduit" if plan.identity == "*" else f"traduit-{plan.identity}"

    @staticmethod
    def _options_publication() -> rtc.TrackPublishOptions:
        """Declare la piste comme micro : les clients la lisent comme une voix."""
        options = rtc.TrackPublishOptions()
        options.source = rtc.TrackSource.SOURCE_MICROPHONE
        return options

    async def _lire_piste(self, track: rtc.RemoteAudioTrack, file: asyncio.Queue[bytes]) -> None:
        """Lit une piste distante et depose les enonces termines dans la file."""
        detecteur = UtteranceDetector(
            sample_rate=self._config.input_sample_rate, settings=self._settings
        )
        flux = rtc.AudioStream(track, sample_rate=self._config.input_sample_rate)

        # AudioStream rend des AudioFrameEvent : l'image elle-meme est dans `.frame`.
        async for evenement in flux:
            for enonce in detecteur.push(bytes(evenement.frame.data)):
                await file.put(enonce)

        for enonce in detecteur.flush():
            await file.put(enonce)

    async def _boucle(
        self,
        file: asyncio.Queue[bytes],
        pipeline: TranslationPipeline,
        source: rtc.AudioSource,
        plan: ParticipantPlan,
        room: rtc.Room,
    ) -> None:
        """Traite les enonces d'un participant, un par un, dans l'ordre d'arrivee."""
        while True:
            enonce = await file.get()
            secondes = duration_s(enonce, self._config.input_sample_rate)

            async for evenement in pipeline.run(enonce):
                if isinstance(evenement, AudioOut):
                    await self._publier(source, evenement.pcm)
                elif isinstance(evenement, SegmentOutcome):
                    # Mesures dans les journaux ; le texte, lui, part uniquement
                    # vers les participants de l'appel (transcription en direct).
                    logger.info(
                        "segment %d | stt %.0f ms | mt %.0f ms | tts 1er morceau %.0f ms | "
                        "%d car. -> %d car. | %d octets audio",
                        evenement.segment,
                        evenement.stt_ms,
                        evenement.mt_ms,
                        evenement.tts_first_chunk_ms,
                        evenement.chars_in,
                        evenement.chars_out,
                        evenement.audio_bytes,
                    )
                    await self._publier_transcription(room, plan, evenement)
                elif isinstance(evenement, SegmentFailure):
                    logger.warning(
                        "segment %d abandonne a l'etage %s : %s",
                        evenement.segment,
                        evenement.stage,
                        evenement.reason,
                    )

            await self._declarer(secondes)

    async def _publier_transcription(
        self,
        room: rtc.Room,
        plan: ParticipantPlan,
        evenement: SegmentOutcome,
    ) -> None:
        """Envoie le texte (origine + traduction) aux participants de l'appel.

        Rien n'est journalise ni conserve : c'est la transcription affichee
        pendant l'appel, puis oubliee.
        """
        if not evenement.original.strip() and not evenement.traduit.strip():
            return
        charge = json.dumps(
            {
                "type": "transcript",
                "de": plan.identity,
                "langue": plan.language,
                "cible": plan.target_language,
                "original": evenement.original,
                "traduction": evenement.traduit,
                "segment": evenement.segment,
            },
            ensure_ascii=False,
        ).encode("utf-8")
        try:
            await room.local_participant.publish_data(
                charge, reliable=True, topic="allo-transcript"
            )
            logger.info("transcription transmise (%d octets)", len(charge))
        except Exception as exc:  # noqa: BLE001 - l'affichage ne casse pas l'appel
            logger.warning("transcription non transmise : %s", exc)

    async def _publier(self, source: rtc.AudioSource, pcm: bytes) -> None:
        """Pousse un morceau PCM16 24 kHz dans la piste traduite."""
        if not pcm:
            return

        frame = rtc.AudioFrame(
            data=pcm,
            sample_rate=_PUBLISH_SAMPLE_RATE,
            num_channels=1,
            samples_per_channel=len(pcm) // 2,
        )
        await source.capture_frame(frame)
