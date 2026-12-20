"""Pipeline de traduction vocale : STT -> traduction -> synthese clonée.

Les etages sont indépendants du transport (LiveKit, fichiers, tests) : chacun prend une
entrée, rend une sortie, et ne connait ni l'appel ni l'utilisateur.
"""

from __future__ import annotations

from .segmenter import DEFAULT_ABBREVIATIONS, Segment, Segmenter, split_sentences
from .voice_stream import (
    AudioChunk,
    RoutingNotice,
    StreamCompleted,
    StreamStarted,
    VoiceStreamClient,
    VoiceStreamError,
    VoiceStreamEvent,
)

__all__ = [
    "DEFAULT_ABBREVIATIONS",
    "AudioChunk",
    "RoutingNotice",
    "Segment",
    "Segmenter",
    "StreamCompleted",
    "StreamStarted",
    "split_sentences",
    "VoiceStreamClient",
    "VoiceStreamError",
    "VoiceStreamEvent",
]
