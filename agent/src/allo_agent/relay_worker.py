"""Worker LiveKit auto-dispatche : traduit les appels sans lancement manuel.

Difference avec `python -m allo_agent dev` : ici l'agent s'enregistre aupres de LiveKit
et **recoit** les salles au lieu qu'on lui passe `--room` a la main. C'est le mode
utilisable en production, ou personne n'est la pour taper une commande par appel.

Sequence pour chaque salle recue :

1. LiveKit dispatche un job pour la nouvelle salle (`auto dispatch`, aucun `agent_name`) ;
2. on demande l'ordre de mission au backend avec le **nom de la salle**
   (`GET /internal/calls/by-room/{room}/mission`) : decision de traduction, langues,
   profils vocaux des deux locuteurs, quota restant ;
3. si la traduction est refusee, on quitte la salle sans publier de piste (l'audio
   original continue de passer : c'est la degradation attendue) ;
4. sinon on publie une piste `traduit-<identite>` par locuteur, comme en mode `dev`.
"""

from __future__ import annotations

import logging
from typing import Any

from livekit.agents import JobContext, WorkerOptions, cli

from .pipeline.relay import RelayClient, RelayError
from .pipeline.transcribe import DeepgramTranscriber
from .pipeline.translate import GeminiTranslator
from .pipeline.voice_stream import VoiceStreamClient
from .pipeline.worker import ParticipantPlan, TranslationWorker, WorkerConfig
from .settings import settings

logger = logging.getLogger("allo_agent.worker")

# Doit rester aligne sur le contrat attendu par l'application mobile :
# `livekit_call_service.dart` ne considere une piste comme "traduite" que si son
# emetteur a une identite contenant "translator".
IDENTITE_AGENT = "allo-translator"


def _plans(participants: list[dict[str, Any]]) -> tuple[ParticipantPlan, ...]:
    """Traduit la liste envoyee par le backend en plans de traduction."""
    plans: list[ParticipantPlan] = []
    for item in participants:
        identite = str(item.get("identity") or "").strip()
        langue = str(item.get("language") or "").strip()
        cible = str(item.get("target_language") or "").strip()
        voix = str(item.get("voice") or "").strip()
        # Un plan incomplet ferait publier une piste muette : on l'ignore franchement.
        if not identite or not langue or not cible or not voix:
            logger.warning("plan ignore (incomplet) : %s", item)
            continue
        if langue == cible:
            logger.info("plan ignore (%s : %s -> %s, rien a traduire)", identite, langue, cible)
            continue
        plans.append(
            ParticipantPlan(
                identity=identite,
                language=langue,
                voice=voix,
                target_language=cible,
            )
        )
    return tuple(plans)


async def entrypoint(ctx: JobContext) -> None:
    """Traite une salle : mission, connexion, publication des pistes traduites."""
    salle = ctx.room.name
    logger.info("salle recue : %s", salle)

    if not settings.relay_url.strip():
        logger.error(
            "RELAY_URL manquant : impossible de demander l'ordre de mission. "
            "Aucune traduction ne sera publiee."
        )
        return

    # 1) Ordre de mission, avant toute connexion.
    relay = RelayClient(settings.relay_url, settings.internal_api_secret)
    try:
        mission = await relay.room_mission(salle)
    except RelayError as exc:
        logger.error("mission indisponible pour la salle %s : %s", salle, exc)
        await relay.aclose()
        return

    if not mission.get("translation_enabled"):
        logger.info(
            "traduction non demandee pour l'appel %s (%s)",
            mission.get("call_id"),
            mission.get("reason"),
        )
        await relay.aclose()
        return

    plans = _plans(list(mission.get("participants") or []))
    if not plans:
        logger.warning(
            "mission active mais aucun plan exploitable (appel %s) : rien a publier",
            mission.get("call_id"),
        )
        await relay.aclose()
        return

    # 2) Connexion a la salle (le framework a deja cree le participant agent).
    await ctx.connect()

    premiere = plans[0]
    config = WorkerConfig(
        livekit_url=settings.livekit_url,
        livekit_api_key=settings.livekit_api_key,
        livekit_api_secret=settings.livekit_api_secret,
        room_name=salle,
        source_language=premiere.language,
        target_language=premiere.target_language,
        voice=premiere.voice,
        identity=IDENTITE_AGENT,
        participants=plans,
    )

    transcriber = DeepgramTranscriber(settings.deepgram_api_key)
    translator = GeminiTranslator(settings.gemini_api_key, settings.gemini_model)
    flux = VoiceStreamClient(
        url=settings.voicestudio_ws_url,
        api_key=settings.voicestudio_api_key,
    )

    worker = TranslationWorker(
        config,
        relay=relay,
        call_id=str(mission.get("call_id") or salle),
        transcriber=transcriber,
        translator=translator,
        synthesizer=flux,
    )

    try:
        await worker.run()
    finally:
        await transcriber.aclose()
        await translator.aclose()
        await flux.close()
        await relay.aclose()
        logger.info("salle %s terminee", salle)


def worker_options() -> WorkerOptions:
    """Options d'enregistrement du worker.

    `agent_name` reste vide : LiveKit dispatche alors automatiquement une instance par
    nouvelle salle. Un nom explicite imposerait un dispatch manuel cote backend, donc une
    dependance a l'appelant pour chaque appel.
    """
    return WorkerOptions(
        entrypoint_fnc=entrypoint,
        ws_url=settings.livekit_url,
        api_key=settings.livekit_api_key,
        api_secret=settings.livekit_api_secret,
    )


def run() -> None:
    """Demarre le worker (bloquant jusqu'a arret)."""
    manquantes = settings.missing()
    if manquantes:
        raise SystemExit("cles manquantes : " + ", ".join(manquantes))
    if not settings.relay_url.strip():
        raise SystemExit(
            "RELAY_URL manquant : le worker dispatche a besoin du backend pour savoir "
            "quoi traduire. Renseigner RELAY_URL (ex: http://127.0.0.1:8000)."
        )
    # `cli.run_app` lit `sys.argv` et attend les sous-commandes du framework
    # (`start`, `dev`, `download-files`). On entre donc en mode production sans
    # laisser `worker` (notre sous-commande) lui etre transmis.
    import sys

    sys.argv = [sys.argv[0] if sys.argv else "allo_agent", "start"]
    cli.run_app(worker_options())


__all__ = ["entrypoint", "run", "worker_options"]
