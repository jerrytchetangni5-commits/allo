"""Ligne de commande du banc d'essai (etape 0).

Exemples :
    python -m voicestudio_bench.cli probe
    python -m voicestudio_bench.cli run --audio bench/samples/fr_20s.wav \
        --ref-text "texte lu" --src fr --tgt en --profile-id <id> --runs 3 --streams 2
    python -m voicestudio_bench.cli run --audio ... --dry-run        (sans aucune cle)
    python -m voicestudio_bench.cli delete-check --ref-audio ... --ref-text "..."
"""

from __future__ import annotations

import argparse
import asyncio
import json
import re
import statistics
import sys
import time
from pathlib import Path

from . import stages
from .audio import Audio, pcm24k, peak_level, read_wav, to_mono, write_wav
from .config import BENCH_DIR, CONFIG
from .metrics import RunResult, Summary, gating

RESULTS_DIR = BENCH_DIR / "results"
SENTENCE_END = re.compile(r"(?<=[.!?])\s+")


def _rss_mb() -> float:
    try:
        import psutil

        return psutil.Process().memory_info().rss / (1024 * 1024)
    except Exception:  # psutil absent : la mesure n'est pas bloquante
        return 0.0


def split_segments(text: str) -> list[str]:
    """Decoupage en segments courts : proposition ou phrase (etape 4 du pipeline)."""
    parts = [part.strip() for part in SENTENCE_END.split(text) if part.strip()]
    return parts or [text.strip()]


async def _speech(text: str, profile_id: str, language: str, args) -> stages.SpeechResult:
    if args.dry_run:
        delay = args.dry_tts_first
        await asyncio.sleep(delay)
        frames = int(args.dry_out_seconds * 24000)
        return stages.SpeechResult(
            pcm=b"\x00\x00" * frames,
            t_first_byte=delay,
            t_total=delay + args.dry_out_seconds / 3,
            status=200,
            served_model="dry-run",
        )
    return await stages.synthesize(
        text, profile_id, language, model=args.model or None
    )


async def run_segment(
    audio_bytes: bytes,
    audio_seconds: float,
    src: str,
    tgt: str,
    profile_id: str,
    stream: int,
    index: int,
    args,
) -> RunResult:
    """Un passage complet du pipeline pour un segment de parole."""
    result = RunResult(stream=stream, run=index, audio_in_seconds=round(audio_seconds, 2))
    try:
        # 1-2. Transcription en flux (ici hors ligne : la latence du mode reel se mesure en appel)
        if args.dry_run:
            await asyncio.sleep(args.dry_stt)
            result.t_stt = args.dry_stt
            result.transcript = "Bonjour, je voudrais confirmer le rendez-vous de demain matin."
        else:
            stt = await stages.transcribe(audio_bytes, src)
            result.t_stt, result.transcript = stt.elapsed, stt.text
        if not result.transcript:
            raise stages.StageError("transcription vide")

        # 3. Traduction verrouillee
        if args.dry_run:
            await asyncio.sleep(args.dry_translate)
            result.t_translate = args.dry_translate
            result.translation = "Good morning, I would like to confirm tomorrow morning's appointment."
        else:
            tr = await stages.translate(result.transcript, src, tgt)
            result.t_translate, result.translation = tr.elapsed, tr.text

        # 4-5. Decoupage puis synthese : le 1er fragment donne la latence percue
        segments = split_segments(result.translation)
        first = await _speech(segments[0], profile_id, tgt, args)
        result.t_tts_first_byte = first.t_first_byte
        result.served_model = first.served_model
        chunks = [first.pcm]
        t_total = first.t_total
        for segment in segments[1:]:
            extra = await _speech(segment, profile_id, tgt, args)
            chunks.append(extra.pcm)
            t_total += extra.t_total

        pcm = b"".join(chunks)
        produced = pcm24k(pcm)
        result.t_tts_total = t_total
        result.audio_out_seconds = round(produced.duration, 2)
        result.rtf = round(t_total / produced.duration, 3) if produced.duration else 0.0
        result.latency_first_audio = round(
            result.t_stt + result.t_translate + result.t_tts_first_byte, 3
        )
        result.rss_mb = _rss_mb()
        result.ok = True

        if args.save_audio:
            target = RESULTS_DIR / "audio" / f"stream{stream}_run{index}_{tgt}.wav"
            write_wav(target, produced)
    except stages.StageError as exc:
        result.error = str(exc)
    except Exception as exc:  # noqa: BLE001 - le banc doit continuer apres un echec
        result.error = f"{type(exc).__name__}: {exc}"
    return result


async def cmd_run(args) -> int:
    source = read_wav(Path(args.audio))
    mono = to_mono(source)
    if not args.dry_run:
        missing = CONFIG.missing(["stt", "translate"])
        if missing:
            print("Cles manquantes : " + ", ".join(missing), file=sys.stderr)
            print("Relancer avec --dry-run pour valider la chaine sans cle.", file=sys.stderr)
            return 2
        if not args.profile_id:
            print("--profile-id obligatoire (voir la commande create-profile)", file=sys.stderr)
            return 2
    else:
        args.profile_id = args.profile_id or "dry-run-profile"

    peak = peak_level(mono)
    print(
        f"entree : {args.audio} | {mono.duration:.2f} s | mono {mono.rate} Hz | crete {peak:.2f}"
    )
    if peak >= 0.99:
        print("avertissement : signal probablement sature", file=sys.stderr)

    # Deepgram attend un WAV ; on renvoie le fichier d'origine tel quel.
    audio_bytes = Path(args.audio).read_bytes()

    summary = Summary()
    for index in range(1, args.runs + 1):
        batch = await asyncio.gather(
            *[
                run_segment(
                    audio_bytes,
                    mono.duration,
                    args.src,
                    args.tgt,
                    args.profile_id,
                    stream,
                    index,
                    args,
                )
                for stream in range(1, args.streams + 1)
            ]
        )
        summary.runs.extend(batch)

    print()
    print(summary.print_table())
    print()
    print(summary.print_summary())
    failed = gating(summary, args.threshold)
    print()
    if failed:
        print("Seuils NON tenus :")
        for item in failed:
            print(f"  - {item}")
    else:
        print(f"Seuils tenus (mediane <= {args.threshold} s, deux flux, aucun echec).")

    path = summary.save(RESULTS_DIR / f"run_{time.strftime('%Y%m%d_%H%M%S')}.json")
    print(f"\nresultats : {path}")
    return 0 if not failed else 1


async def cmd_probe(args) -> int:
    """Sonde VoiceStudio : moteurs installes, identifiant de modele, format /ws/tts."""
    try:
        voices = await stages.list_voices()
    except stages.StageError as exc:
        print(f"echec : {exc}", file=sys.stderr)
        return 1

    print("GET /v1/audio/voices :")
    print(json.dumps(voices, ensure_ascii=False, indent=2)[:4000])
    text = json.dumps(voices, ensure_ascii=False).lower()
    for engine in ("pocket", "pockettts", "pocket-tts", "omnivoice", "kittentts", "supertonic"):
        if engine in text:
            print(f"  -> moteur detecte : {engine}")

    print("\nformat du WebSocket /ws/tts (point 2.5.4) : non documente.")
    print("Sonder a la main : wscat -c ws://127.0.0.1:3900/ws/tts puis essayer")
    print('  {"type":"synthesize","voice":"<profile_id>","language":"en","text":"hello"}')
    return 0


async def cmd_create_profile(args) -> int:
    source = read_wav(Path(args.ref_audio))
    raw = Path(args.ref_audio).read_bytes()
    peak = peak_level(to_mono(source))
    if source.duration < args.min_seconds:
        print(
            f"refus : echantillon de {source.duration:.1f} s, minimum {args.min_seconds} s "
            "(cahier des charges 3.2 : 10 a 20 s)",
            file=sys.stderr,
        )
        return 2
    if peak >= 0.99:
        print("refus : signal sature", file=sys.stderr)
        return 2
    try:
        profile_id = await stages.create_profile(raw, args.name, args.ref_text, args.language)
        print(f"profile_id : {profile_id}")
    except stages.StageError as exc:
        print(f"echec : {exc}", file=sys.stderr)
        return 1
    if args.consent_audio and args.consent_text:
        consent = Path(args.consent_audio).read_bytes()
        try:
            await stages.add_consent(profile_id, consent, args.consent_text)
            print("consentement enregistre")
        except stages.StageError as exc:
            print(f"consentement en echec : {exc}", file=sys.stderr)
    return 0


async def cmd_delete_check(args) -> int:
    """Cree un profil jetable, le supprime, et verifie qu'il a bien disparu (2.5.6)."""
    raw = Path(args.ref_audio).read_bytes()
    try:
        profile_id = await stages.create_profile(raw, args.name, args.ref_text, args.language)
    except stages.StageError as exc:
        print(f"creation en echec : {exc}", file=sys.stderr)
        return 1
    print(f"profil cree : {profile_id}")

    status = await stages.delete_profile(profile_id)
    print(f"DELETE /profiles/{profile_id} -> HTTP {status}")

    voices = await stages.list_voices()
    remaining = profile_id in json.dumps(voices, ensure_ascii=False)
    print(f"profil encore liste apres suppression : {'OUI' if remaining else 'non'}")
    print(
        "a verifier a la main : volume de donnees VoiceStudio "
        "(docker exec ... find /data -name '*{}*')".format(profile_id)
    )
    return 0 if status < 400 and not remaining else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="voicestudio_bench", description="Banc d'essai du pipeline de traduction vocale"
    )
    sub = parser.add_subparsers(dest="command", required=True)

    run = sub.add_parser("run", help="mesure la chaine complete")
    run.add_argument("--audio", required=True, help="WAV mono 16 bits, 10 a 20 s de parole FR")
    run.add_argument("--src", default="fr", choices=["fr", "en", "es"])
    run.add_argument("--tgt", default="en", choices=["fr", "en", "es"])
    run.add_argument("--profile-id", default="", help="profile_id VoiceStudio clone")
    run.add_argument("--model", default="", help="identifiant de moteur VoiceStudio")
    run.add_argument("--runs", type=int, default=3)
    run.add_argument("--streams", type=int, default=1, help="flux simultanes (2 = tenue)")
    run.add_argument("--threshold", type=float, default=1.2, help="seuil median 1er fragment")
    run.add_argument("--save-audio", action="store_true")
    run.add_argument("--dry-run", action="store_true", help="aucune cle, latences simulees")
    run.add_argument("--dry-stt", type=float, default=0.35)
    run.add_argument("--dry-translate", type=float, default=0.45)
    run.add_argument("--dry-tts-first", type=float, default=0.55)
    run.add_argument("--dry-out-seconds", type=float, default=3.0)

    probe = sub.add_parser("probe", help="sonde VoiceStudio (moteurs, modele, /ws/tts)")
    probe.set_defaults(func=cmd_probe)

    create = sub.add_parser("create-profile", help="cree un profil clone")
    create.add_argument("--ref-audio", required=True)
    create.add_argument("--ref-text", required=True, help="transcription exacte du texte lu")
    create.add_argument("--name", default="bench")
    create.add_argument("--language", default="fr", choices=["fr", "en", "es"])
    create.add_argument("--min-seconds", type=float, default=10.0)
    create.add_argument("--consent-audio", default="")
    create.add_argument("--consent-text", default="")

    delete = sub.add_parser("delete-check", help="verifie la purge apres DELETE /profiles")
    delete.add_argument("--ref-audio", required=True)
    delete.add_argument("--ref-text", required=True)
    delete.add_argument("--name", default="bench-delete")
    delete.add_argument("--language", default="fr", choices=["fr", "en", "es"])

    run.set_defaults(func=cmd_run)
    create.set_defaults(func=cmd_create_profile)
    delete.set_defaults(func=cmd_delete_check)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return asyncio.run(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
