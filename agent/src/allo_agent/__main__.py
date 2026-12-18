"""Point d'entree `python -m allo_agent`.

    python -m allo_agent check     # verifie que la configuration est complete
    python -m allo_agent dev ...   # lance le worker de traduction sur une salle LiveKit

Le worker est le seul mode d'execution reel : il rejoint une salle LiveKit et traduit en
continu les pistes audio des autres participants.
"""

from __future__ import annotations

import argparse
import asyncio
import logging
import sys

from .pipeline.relay import RelayClient
from .pipeline.transcribe import DeepgramTranscriber
from .pipeline.translate import GeminiTranslator
from .pipeline.voice_stream import VoiceStreamClient
from .pipeline.worker import TranslationWorker, WorkerConfig
from .settings import settings

logger = logging.getLogger("allo_agent")


def check() -> int:
    missing = settings.missing()
    print(f"allo-agent {__import__('allo_agent').__version__}")
    print(f"livekit  : {settings.livekit_url}")
    print(f"api      : {settings.api_base_url}")
    print(f"voice    : {settings.voicestudio_url}")
    print(f"gemini   : {settings.gemini_model or '(non configure)'}")
    if missing:
        print("cles manquantes : " + ", ".join(missing))
        return 1
    print("configuration complete")
    return 0


def _analyseur() -> argparse.ArgumentParser:
    analyseur = argparse.ArgumentParser(prog="python -m allo_agent")
    sous = analyseur.add_subparsers(dest="commande")

    sous.add_parser("check", help="verifie la configuration")

    dev = sous.add_parser("dev", help="lance le worker de traduction")
    dev.add_argument("--room", required=True, help="nom de la salle LiveKit")
    dev.add_argument("--from", dest="source", default="fr", help="langue parlee (fr, en, es)")
    dev.add_argument("--to", dest="target", required=True, help="langue traduite (fr, en, es)")
    dev.add_argument(
        "--voice",
        required=True,
        help="profil vocal clone (identifiant VoiceStudio) ou timbre du catalogue",
    )
    dev.add_argument("--identity", default="allo-translator", help="nom du participant")
    dev.add_argument(
        "--call-id",
        default=None,
        help="identifiant d'appel cote backend (sinon le nom de salle)",
    )

    return analyseur


async def _dev(args: argparse.Namespace) -> int:
    manquantes = settings.missing()
    if manquantes:
        print("cles manquantes : " + ", ".join(manquantes))
        return 1

    config = WorkerConfig(
        livekit_url=settings.livekit_url,
        livekit_api_key=settings.livekit_api_key,
        livekit_api_secret=settings.livekit_api_secret,
        room_name=args.room,
        source_language=args.source,
        target_language=args.target,
        voice=args.voice,
        identity=args.identity,
    )

    # Backend metier s'il est configure ; sinon mode local (aucun quota verifie).
    relay = None
    if settings.relay_url.strip():
        relay = RelayClient(settings.relay_url, settings.internal_api_secret)
    else:
        # logger et non print : la sortie standard est bufferisee et se perd quand le
        # processus est arrete, contrairement aux journaux.
        logger.warning("relay non configure (RELAY_URL vide) : mode local, aucun quota")

    worker = TranslationWorker(
        config,
        relay=relay,
        call_id=args.call_id,
        transcriber=DeepgramTranscriber(settings.deepgram_api_key),
        translator=GeminiTranslator(settings.gemini_api_key, settings.gemini_model),
        synthesizer=VoiceStreamClient(
            url=settings.voicestudio_ws_url,
            api_key=settings.voicestudio_api_key,
        ),
    )

    await worker.run()
    return 0


def run(argv: list[str]) -> int:
    args = _analyseur().parse_args(argv)

    if args.commande in (None, "check"):
        return check()

    if args.commande == "dev":
        logging.basicConfig(
            level=logging.INFO,
            format="%(asctime)s %(levelname)-7s %(name)s | %(message)s",
            datefmt="%H:%M:%S",
        )
        try:
            return asyncio.run(_dev(args))
        except KeyboardInterrupt:
            print("\nworker arrete.")
            return 0

    return 2


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))
