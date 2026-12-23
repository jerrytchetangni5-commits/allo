"""Point d'entree `python -m allo_agent`.

    python -m allo_agent check     # verifie que la configuration est complete
    python -m allo_agent dev ...   # worker d'appel : traduit une salle LiveKit en direct
    python -m allo_agent note ...  # note vocale : un fichier entre, un fichier sort

Deux modes, un seul pipeline : l'appel decoupe un flux continu, la note traite un fichier
deja complet. Le traitement audio est le meme (voir `pipeline/flow.py`).
"""

from __future__ import annotations

import argparse
import asyncio
import json
import logging
import sys
import wave

from .pipeline.relay import RelayClient
from .pipeline.segmenter import Segmenter
from .pipeline.transcribe import DeepgramTranscriber
from .pipeline.translate import GeminiTranslator
from .pipeline.voice_note import VoiceNoteError, VoiceNoteTranslator
from .pipeline.voice_stream import VoiceStreamClient
from .pipeline.worker import ParticipantPlan, TranslationWorker, WorkerConfig
from .settings import settings

logger = logging.getLogger("allo_agent")


def check() -> int:
    """Verifie que la configuration est complete (aucun appel reseau)."""
    manquantes = settings.missing()
    print(f"allo-agent {__import__('allo_agent').__version__}")
    print(f"livekit  : {settings.livekit_url}")
    print(f"api      : {settings.api_base_url}")
    print(f"voice    : {settings.voicestudio_url}")
    print(f"gemini   : {settings.gemini_model or '(non configure)'}")
    if manquantes:
        print("cles manquantes : " + ", ".join(manquantes))
        return 1
    print("configuration complete")
    return 0


def _client_voix() -> VoiceStreamClient:
    """Construit le client de synthese a partir de la configuration."""
    return VoiceStreamClient(
        url=settings.voicestudio_ws_url,
        api_key=settings.voicestudio_api_key,
    )


def _lire_wav(chemin: str) -> tuple[bytes, int]:
    """Lit un WAV PCM16 et rend (pcm monocanal, frequence)."""
    with wave.open(chemin, "rb") as fichier:
        if fichier.getsampwidth() != 2:
            raise SystemExit("WAV attendu en 16 bits")
        canaux = fichier.getnchannels()
        frequence = fichier.getframerate()
        brut = fichier.readframes(fichier.getnframes())

    if canaux == 1:
        return brut, frequence

    # Melange des canaux : la chaine travaille en mono.
    pas = canaux * 2
    mono = bytearray()
    for i in range(0, len(brut) - pas + 1, pas):
        total = sum(
            int.from_bytes(brut[i + c * 2 : i + c * 2 + 2], "little", signed=True)
            for c in range(canaux)
        )
        mono += int(total / canaux).to_bytes(2, "little", signed=True)

    return bytes(mono), frequence


def _ecrire_wav(chemin: str, pcm: bytes, frequence: int) -> None:
    """Ecrit un WAV PCM16 monocanal."""
    with wave.open(chemin, "wb") as fichier:
        fichier.setnchannels(1)
        fichier.setsampwidth(2)
        fichier.setframerate(frequence)
        fichier.writeframes(pcm)


def _analyseur() -> argparse.ArgumentParser:
    analyseur = argparse.ArgumentParser(prog="python -m allo_agent")
    sous_analyseurs = analyseur.add_subparsers(dest="commande")

    sous_analyseurs.add_parser("check", help="verifie la configuration")

    dev = sous_analyseurs.add_parser("dev", help="lance le worker d'appel (LiveKit)")
    dev.add_argument("--room", required=True, help="nom de la salle LiveKit")
    dev.add_argument("--from", dest="source", default="fr", help="langue parlee")
    dev.add_argument("--to", dest="target", default="", help="langue traduite")
    dev.add_argument("--voice", default="", help="profil vocal ou timbre du catalogue")
    dev.add_argument(
        "--participants",
        default="",
        help=(
            "JSON des participants : "
            '[{"identity": "u1", "language": "fr", "voice": "<profil>", '
            '"target_language": "en"}]. Remplace --from/--to/--voice : chaque '
            "locuteur est traduit vers la langue de l'autre, avec sa voix clonee."
        ),
    )
    dev.add_argument(
        "--participants-file",
        default="",
        help="fichier JSON des participants (evite une ligne de commande geante)",
    )
    dev.add_argument("--identity", default="allo-translator", help="nom du participant")
    dev.add_argument(
        "--call-id", default=None, help="identifiant d'appel cote backend (sinon la salle)"
    )
    dev.add_argument(
        "--segment-chars",
        type=int,
        default=60,
        help="longueur maximale d'un segment traduit (60 par defaut pour les appels)",
    )
    dev.add_argument(
        "--sans-prechauffage",
        action="store_true",
        help="ne pas charger le moteur avant le premier segment",
    )
    dev.add_argument(
        "--sans-quota",
        action="store_true",
        help="essai local explicite : aucune verification de consentement ni de quota",
    )

    sous_analyseurs.add_parser(
        "worker",
        help="worker LiveKit : recoit automatiquement les salles et les traduit",
    )

    note = sous_analyseurs.add_parser("note", help="traduit une note vocale (WAV)")
    note.add_argument("--file", required=True, help="WAV d'entree (PCM16)")
    note.add_argument("--out", required=True, help="WAV de sortie (24 kHz)")
    note.add_argument("--from", dest="source", default="fr", help="langue parlee")
    note.add_argument("--to", dest="target", required=True, help="langue traduite")
    note.add_argument("--voice", required=True, help="profil vocal ou timbre du catalogue")
    note.add_argument(
        "--segment-chars", type=int, default=180, help="longueur maximale d'un segment"
    )

    notes = sous_analyseurs.add_parser(
        "notes",
        help="worker des notes vocales : consomme la file voice_messages du backend",
    )
    notes.add_argument(
        "--segment-chars", type=int, default=180, help="longueur maximale d'un segment"
    )
    notes.add_argument(
        "--poll-interval",
        type=float,
        default=2.0,
        help="attente entre deux interrogations de la file (secondes)",
    )
    notes.add_argument(
        "--once",
        action="store_true",
        help="traite la file disponible puis s'arrete",
    )

    return analyseur


async def _note(args: argparse.Namespace) -> int:
    """Traduit une note vocale complete et ecrit le fichier de sortie."""
    manquantes = settings.missing()
    if manquantes:
        print("cles manquantes : " + ", ".join(manquantes))
        return 1

    pcm, frequence = _lire_wav(args.file)
    print(f"note : {len(pcm) / 2 / frequence:.1f} s a {frequence} Hz")

    transcriber = DeepgramTranscriber(settings.deepgram_api_key)
    translator = GeminiTranslator(settings.gemini_api_key, settings.gemini_model)
    flux = _client_voix()

    traducteur = VoiceNoteTranslator(
        transcriber=transcriber,
        translator=translator,
        synthesizer=flux,
        source_language=args.source,
        target_language=args.target,
        voice=args.voice,
        sample_rate=frequence,
        segmenter=Segmenter(max_chars=args.segment_chars),
    )

    # Les trois etages ont un cycle de vie (clients HTTP et WebSocket) : on les ouvre
    # ensemble et on les ferme ensemble, meme en cas d'echec.
    async with transcriber, translator, flux:
        try:
            resultat = await traducteur.translate(pcm)
        except VoiceNoteError as exc:
            print(f"echec : {exc}")
            return 1

    _ecrire_wav(args.out, resultat.audio, 24_000)
    print(
        f"{resultat.segments_ok}/{resultat.segments} segments | "
        f"{resultat.duration_s:.2f} s d'audio | {resultat.elapsed_ms:.0f} ms -> {args.out}"
    )
    if not resultat.complete:
        print(f"partiel : {len(resultat.failures)} segment(s) en echec")

    return 0


async def _notes(args: argparse.Namespace) -> int:
    """Worker des notes vocales : file `voice_messages` du backend."""
    manquantes = settings.missing()
    if manquantes:
        print("cles manquantes : " + ", ".join(manquantes))
        return 1
    if not settings.relay_url.strip():
        print("RELAY_URL manquant : le worker des notes a besoin du backend")
        return 1

    from .voice_notes_worker import VoiceNotesWorker

    transcriber = DeepgramTranscriber(settings.deepgram_api_key)
    translator = GeminiTranslator(settings.gemini_api_key, settings.gemini_model)
    flux = _client_voix()
    relay = RelayClient(settings.relay_url, settings.internal_api_secret)

    worker = VoiceNotesWorker(
        relay=relay,
        transcriber=transcriber,
        translator=translator,
        synthesizer=flux,
        segment_chars=args.segment_chars,
        poll_interval=args.poll_interval,
    )

    try:
        if args.once:
            traitees = await worker.drain()
            print(f"{traitees} note(s) vocale(s) traitee(s)")
        else:
            print("worker des notes vocales demarre (Ctrl+C pour arreter)")
            await worker.run_forever()
    finally:
        await transcriber.aclose()
        await translator.aclose()
        await flux.close()
        await relay.aclose()
    return 0


async def _dev(args: argparse.Namespace) -> int:
    """Lance le worker d'appel sur une salle LiveKit."""
    manquantes = settings.missing()
    if manquantes:
        print("cles manquantes : " + ", ".join(manquantes))
        return 1

    brut = args.participants
    if not brut and args.participants_file:
        with open(args.participants_file, encoding="utf-8") as fichier:
            brut = fichier.read()
    plans: tuple[ParticipantPlan, ...] = ()
    if brut.strip():
        plans = tuple(
            ParticipantPlan(
                identity=str(item["identity"]),
                language=str(item["language"]),
                voice=str(item["voice"]),
                target_language=str(item["target_language"]),
            )
            for item in json.loads(brut)
        )
    elif not args.target or not args.voice:
        print("indiquer --to et --voice, ou --participants")
        return 2

    config = WorkerConfig(
        livekit_url=settings.livekit_url,
        livekit_api_key=settings.livekit_api_key,
        livekit_api_secret=settings.livekit_api_secret,
        room_name=args.room,
        source_language=args.source,
        target_language=args.target,
        voice=args.voice,
        identity=args.identity,
        participants=plans,
    )

    # Sans backend de quota, il faut le demander explicitement : voir --sans-quota.
    # Le drapeau explicite prime sur RELAY_URL : les routes /dev/* du backend ne creent
    # aucune ligne `calls`, donc une mission backend y repondrait 404 et bloquerait la
    # traduction au lieu de la laisser tourner en local.
    relay = None
    if args.sans_quota:
        print("mode local explicite (--sans-quota) : ni consentement, ni quota")
        relay = None
    elif settings.relay_url.strip():
        relay = RelayClient(settings.relay_url, settings.internal_api_secret)
    elif not args.sans_quota:
        print(
            "relay non configure : renseigner RELAY_URL, ou passer --sans-quota "
            "pour un essai local (aucun consentement, aucun quota)"
        )
        return 1

    transcriber = DeepgramTranscriber(settings.deepgram_api_key)
    translator = GeminiTranslator(settings.gemini_api_key, settings.gemini_model)
    flux = _client_voix()

    worker = TranslationWorker(
        config,
        relay=relay,
        call_id=args.call_id,
        allow_without_quota=args.sans_quota,
        max_segment_chars=args.segment_chars,
        preheat=not args.sans_prechauffage,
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

    return 0


def run(argv: list[str]) -> int:
    args = _analyseur().parse_args(argv)

    if args.commande in (None, "check"):
        return check()

    logging.basicConfig(
        level=logging.INFO if args.commande in ("dev", "worker", "notes") else logging.WARNING,
        format="%(asctime)s %(levelname)-7s %(name)s | %(message)s",
        datefmt="%H:%M:%S",
    )

    try:
        if args.commande == "note":
            return asyncio.run(_note(args))
        if args.commande == "notes":
            return asyncio.run(_notes(args))
        if args.commande == "dev":
            return asyncio.run(_dev(args))
        if args.commande == "worker":
            # Bloquant : s'enregistre aupres de LiveKit et traite les salles recues.
            from .relay_worker import run as run_worker

            run_worker()
            return 0
    except KeyboardInterrupt:
        print("\narrete.")
        return 0

    return 2


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))
