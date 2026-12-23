"""Outils audio bas niveau : PCM16, energie, format WAV.

Pas de dependance externe : le pipeline manipule du PCM 16 bits monocanal, qui est le
format a la fois de LiveKit (apres conversion), de Deepgram (WAV) et de VoiceStudio
(PCM16). Tout est en petits entiers, donc testable sans modele ni reseau.
"""

from __future__ import annotations

import io
import struct
import wave

__all__ = [
    "SAMPLE_RATE_TTS",
    "SAMPLE_RATE_VOICE",
    "duration_s",
    "frames_of",
    "pcm16_to_wav",
    "rms",
]

# Frequences utilisees dans la chaine. VoiceStudio et la sortie audio du produit
# travaillent en 24 kHz (verifie sur le moteur) ; la reconnaissance vocale aime le 16 kHz.
SAMPLE_RATE_VOICE = 24_000
SAMPLE_RATE_TTS = SAMPLE_RATE_VOICE

_BYTES_PER_SAMPLE = 2  # PCM16


def duration_s(pcm: bytes, sample_rate: int) -> float:
    """Duree en secondes d'un bloc PCM16 monocanal."""
    if sample_rate <= 0:
        raise ValueError("sample_rate doit etre strictement positif")
    return len(pcm) / _BYTES_PER_SAMPLE / sample_rate


def rms(pcm: bytes) -> float:
    """Energie efficace (RMS) d'un bloc PCM16, entre 0 et 32768.

    Sert a distinguer le silence de la parole. Un seuil suffit pour un prototype : on ne
    cherche pas a faire du VAD neuronal ici.
    """
    count = len(pcm) // _BYTES_PER_SAMPLE
    if count == 0:
        return 0.0

    total = 0
    for (sample,) in struct.iter_unpack("<h", pcm[: count * _BYTES_PER_SAMPLE]):
        total += sample * sample

    return (total / count) ** 0.5


def frames_of(pcm: bytes, frame_bytes: int) -> list[bytes]:
    """Decoupe un bloc PCM en tranches de `frame_bytes`, la derniere etant plus courte."""
    if frame_bytes <= 0:
        raise ValueError("frame_bytes doit etre strictement positif")
    return [pcm[i : i + frame_bytes] for i in range(0, len(pcm), frame_bytes)]


def pcm16_to_wav(pcm: bytes, sample_rate: int) -> bytes:
    """Encapsule du PCM16 monocanal dans un WAV en memoire.

    Deepgram accepte du WAV brut en `Content-Type: audio/wav` : cela evite de deviner le
    format cote service et rend l'appel lisible dans les journaux.
    """
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as fichier:
        fichier.setnchannels(1)
        fichier.setsampwidth(_BYTES_PER_SAMPLE)
        fichier.setframerate(sample_rate)
        fichier.writeframes(pcm)
    return buffer.getvalue()
