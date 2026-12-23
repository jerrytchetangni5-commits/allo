"""Conversion audio pour les notes vocales (PyAV, sans ffmpeg en ligne de commande).

Le telephone enregistre les notes en AAC-LC mono 16 kHz dans un conteneur MP4
(`.m4a`). Le pipeline de traduction attend du PCM16 mono a 16 kHz en entree et
produit du PCM16 mono a 24 kHz en sortie. Ce module fait la jonction dans les deux
sens, en memoire uniquement (aucun fichier temporaire).
"""

from __future__ import annotations

import io

import av
from av.audio.resampler import AudioResampler

__all__ = ["decode_audio_to_pcm16", "encode_pcm16_to_m4a"]


class AudioCodecError(RuntimeError):
    """Audio illisible ou encodage impossible."""


def _frame_bytes(frame: av.AudioFrame) -> bytes:
    """Octets PCM16 monocanal utiles d'une frame (sans le remplissage)."""
    taille = frame.samples * 2
    return bytes(frame.planes[0])[:taille]


def decode_audio_to_pcm16(data: bytes, *, sample_rate: int = 16_000) -> bytes:
    """Decode un fichier audio (m4a/AAC, WAV...) en PCM16 mono a `sample_rate`."""
    if not data:
        raise AudioCodecError("audio vide")
    if sample_rate <= 0:
        raise AudioCodecError("frequence d'echantillonnage invalide")

    try:
        conteneur = av.open(io.BytesIO(data))
    except Exception as exc:  # noqa: BLE001
        raise AudioCodecError(f"conteneur audio illisible : {exc}") from exc

    morceaux: list[bytes] = []
    try:
        if not conteneur.streams.audio:
            raise AudioCodecError("aucune piste audio dans le fichier")
        resampler = AudioResampler(format="s16", layout="mono", rate=sample_rate)
        for frame in conteneur.decode(audio=0):
            sorties = resampler.resample(frame)
            if sorties:
                for sortie in sorties:
                    morceaux.append(_frame_bytes(sortie))
        restes = resampler.resample(None)
        if restes:
            for sortie in restes:
                morceaux.append(_frame_bytes(sortie))
    except AudioCodecError:
        raise
    except Exception as exc:  # noqa: BLE001
        raise AudioCodecError(f"decodage audio impossible : {exc}") from exc
    finally:
        conteneur.close()

    pcm = b"".join(morceaux)
    if not pcm:
        raise AudioCodecError("audio decode vide")
    return pcm


def encode_pcm16_to_m4a(pcm: bytes, *, sample_rate: int = 24_000) -> bytes:
    """Encode du PCM16 mono en AAC-LC dans un conteneur MP4 (`.m4a`) en memoire."""
    if not pcm:
        raise AudioCodecError("audio vide")
    if sample_rate <= 0:
        raise AudioCodecError("frequence d'echantillonnage invalide")

    # Un echantillon PCM16 = 2 octets ; on ignore un eventuel octet orphelin.
    pcm = pcm[: len(pcm) - (len(pcm) % 2)]
    taille_frame = 4800  # 200 ms a 24 kHz, multiple confortable pour AAC
    tampon = io.BytesIO()
    try:
        conteneur = av.open(tampon, mode="w", format="mp4")
        piste = conteneur.add_stream("aac", rate=sample_rate)
        piste.codec_context.layout = "mono"
        piste.codec_context.bit_rate = 64_000
        try:
            for debut in range(0, len(pcm), taille_frame * 2):
                morceau = pcm[debut : debut + taille_frame * 2]
                echantillons = len(morceau) // 2
                if echantillons == 0:
                    continue
                frame = av.AudioFrame(format="s16", layout="mono", samples=echantillons)
                frame.sample_rate = sample_rate
                frame.planes[0].update(morceau)
                for paquet in piste.encode(frame):
                    conteneur.mux(paquet)
            for paquet in piste.encode(None):
                conteneur.mux(paquet)
        finally:
            conteneur.close()
    except Exception as exc:  # noqa: BLE001
        raise AudioCodecError(f"encodage audio impossible : {exc}") from exc

    resultat = tampon.getvalue()
    if not resultat:
        raise AudioCodecError("encodage audio vide")
    return resultat
