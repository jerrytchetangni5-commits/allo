"""Lecture et ecriture audio (WAV PCM 16 bits uniquement, sans dependance externe)."""

from __future__ import annotations

import wave
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Audio:
    pcm: bytes  # PCM 16 bits signe, little-endian
    rate: int
    channels: int

    @property
    def duration(self) -> float:
        frame = 2 * self.channels
        if frame == 0 or self.rate == 0:
            return 0.0
        return len(self.pcm) / frame / self.rate


def read_wav(path: Path) -> Audio:
    with wave.open(str(path), "rb") as handle:
        if handle.getsampwidth() != 2:
            raise ValueError(f"{path} : seul le PCM 16 bits est accepte")
        return Audio(
            pcm=handle.readframes(handle.getnframes()),
            rate=handle.getframerate(),
            channels=handle.getnchannels(),
        )


def write_wav(path: Path, audio: Audio) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(audio.channels)
        handle.setsampwidth(2)
        handle.setframerate(audio.rate)
        handle.writeframes(audio.pcm)


def to_mono(audio: Audio) -> Audio:
    """Mixage des canaux vers un seul (Deepgram et VoiceStudio attendent du mono)."""
    if audio.channels == 1:
        return audio
    width = 2
    frames = len(audio.pcm) // (width * audio.channels)
    out = bytearray(frames * width)
    for i in range(frames):
        base = i * width * audio.channels
        total = 0
        for ch in range(audio.channels):
            offset = base + ch * width
            total += int.from_bytes(audio.pcm[offset : offset + width], "little", signed=True)
        mixed = int(total / audio.channels)
        out[i * width : i * width + width] = mixed.to_bytes(width, "little", signed=True)
    return Audio(pcm=bytes(out), rate=audio.rate, channels=1)


def peak_level(audio: Audio) -> float:
    """Niveau crete normalise (0.0 a 1.0), pour detecter la saturation."""
    peak = 0
    for i in range(0, len(audio.pcm) - 1, 2):
        value = int.from_bytes(audio.pcm[i : i + 2], "little", signed=True)
        peak = max(peak, abs(value))
    return peak / 32768


def pcm24k(pcm: bytes) -> Audio:
    """Sortie VoiceStudio : PCM 24 kHz, 16 bits, mono."""
    return Audio(pcm=pcm, rate=24000, channels=1)
