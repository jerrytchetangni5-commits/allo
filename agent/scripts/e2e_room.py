"""Verification manuelle de bout en bout dans une vraie salle LiveKit.

Trois participants :

* `appelant`  : publie un WAV francais comme s'il parlait au micro ;
* le worker   : lance a cote (`python -m allo_agent dev`), il traduit et publie ;
* `auditeur`  : recoit la piste traduite et l'ecrit dans un WAV.

A lancer avec le worker deja demarre :

    python -m allo_agent dev --room demo-salle --from fr --to en --voice cosette
    python scripts/e2e_room.py demo-salle ../bench/samples/fr_ref_16k.wav sortie.wav

Ce script n'est pas un test automatise : il depend du reseau local et des services
(Deepgram, Gemini, VoiceStudio). Il sert a entendre le resultat et a chronometrer.
"""

from __future__ import annotations

import argparse
import asyncio
import io
import os
import sys
import time
import wave
from pathlib import Path

from livekit import api as lkapi
from livekit import rtc

RACINE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RACINE / "src"))

from allo_agent.settings import settings  # noqa: E402


def jeton(identite: str, salle: str) -> str:
    grants = lkapi.VideoGrants(room_join=True, room=salle, can_publish=True, can_subscribe=True)
    return (
        lkapi.AccessToken(settings.livekit_api_key, settings.livekit_api_secret)
        .with_identity(identite)
        .with_name(identite)
        .with_grants(grants)
        .to_jwt()
    )


async def appelant(salle: str, wav: Path, duree_s: float) -> None:
    """Publie le WAV en temps reel, comme un micro."""
    with wave.open(str(wav), "rb") as fichier:
        pcm = fichier.readframes(fichier.getnframes())
        frequence = fichier.getframerate()

    piece = int(frequence * 0.02) * 2  # 20 ms
    debut = time.perf_counter()

    salle_rtc = rtc.Room()
    await salle_rtc.connect(settings.livekit_url, jeton("appelant", salle))
    source = rtc.AudioSource(frequence, 1)
    piste = rtc.LocalAudioTrack.create_audio_track("micro", source)
    await salle_rtc.local_participant.publish_track(piste)
    print(f"[appelant] connecte, {len(pcm) / 2 / frequence:.1f} s d'audio a publier")

    publie = 0
    for i in range(0, len(pcm), piece):
        morceau = pcm[i : i + piece]
        samples = len(morceau) // 2
        frame = rtc.AudioFrame(
            data=morceau, sample_rate=frequence, num_channels=1, samples_per_channel=samples
        )
        await source.capture_frame(frame)
        publie += len(morceau)
        attendu = debut + publie / 2 / frequence
        reste = attendu - time.perf_counter()
        if reste > 0:
            await asyncio.sleep(reste)

    print("[appelant] audio publie, on garde la connexion ouverte")
    await asyncio.sleep(duree_s)
    await salle_rtc.disconnect()


async def auditeur(salle: str, sortie: Path, duree_s: float) -> None:
    """Enregistre la piste traduite publiee par le worker."""
    salle_rtc = rtc.Room()
    morceaux: list[bytes] = []
    frequence = 24000
    recu = asyncio.Event()

    async def lire(track: rtc.RemoteAudioTrack, _pub: object, participant: object) -> None:
        nonlocal frequence
        identite = getattr(participant, "identity", "?")
        print(f"[auditeur] piste de {identite} recue ({track.name})")

        # On n'enregistre que la piste du worker, pas le micro de l'appelant.
        if identite == "appelant":
            return

        flux = rtc.AudioStream(track)
        async for evenement in flux:
            image = evenement.frame
            frequence = image.sample_rate
            morceaux.append(bytes(image.data))
            recu.set()

    salle_rtc.on("track_subscribed", lambda t, p, pa: asyncio.create_task(lire(t, p, pa)))
    await salle_rtc.connect(settings.livekit_url, jeton("auditeur", salle))
    print("[auditeur] connecte, ecoute")
    await asyncio.sleep(duree_s)
    await salle_rtc.disconnect()

    pcm = b"".join(morceaux)
    with wave.open(str(sortie), "wb") as fichier:
        fichier.setnchannels(1)
        fichier.setsampwidth(2)
        fichier.setframerate(frequence)
        fichier.writeframes(pcm)

    print(
        f"[auditeur] {len(pcm) / 2 / frequence:.2f} s d'audio traduit ecrit dans {sortie}"
        if pcm
        else "[auditeur] aucun audio recu"
    )


async def principal(args: argparse.Namespace) -> int:
    wav = Path(args.wav).resolve()
    sortie = Path(args.sortie).resolve()

    await asyncio.gather(
        appelant(args.room, wav, args.duree),
        auditeur(args.room, sortie, args.duree),
    )
    return 0


if __name__ == "__main__":
    parseur = argparse.ArgumentParser(description="verification bout en bout dans une salle")
    parseur.add_argument("room", help="nom de la salle")
    parseur.add_argument("wav", help="fichier WAV a publier")
    parseur.add_argument("sortie", help="WAV de sortie (traduction)")
    parseur.add_argument("--duree", type=float, default=45.0, help="duree d'ecoute en secondes")
    raise SystemExit(asyncio.run(principal(parseur.parse_args())))
