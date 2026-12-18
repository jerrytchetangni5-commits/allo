"""Tests du coeur du pipeline, avec des doublures pour chaque etage.

Aucun reseau, aucun modele : les trois etages sont simules. On verifie l'enchainement, les
mesures, et surtout la degradation (une panne d'etage ne doit pas couper l'appel).
"""

from __future__ import annotations

import pytest

from allo_agent.pipeline.flow import (
    AudioOut,
    SegmentFailure,
    SegmentOutcome,
    TranslationPipeline,
)
from allo_agent.pipeline.voice_stream import AudioChunk, StreamCompleted


class FauxTranscriber:
    def __init__(self, texte: str = "", erreur: Exception | None = None) -> None:
        self.texte = texte
        self.erreur = erreur
        self.appels: list[dict] = []

    async def transcribe(self, pcm: bytes, *, sample_rate: int, language: str) -> str:
        self.appels.append({"octets": len(pcm), "sample_rate": sample_rate, "language": language})
        if self.erreur:
            raise self.erreur
        return self.texte


class FauxTraducteur:
    def __init__(self, erreur: Exception | None = None, vide: bool = False) -> None:
        self.erreur = erreur
        self.vide = vide
        self.appels: list[dict] = []

    async def translate(self, text: str, *, source: str, target: str) -> str:
        self.appels.append({"texte": text, "source": source, "target": target})
        if self.erreur:
            raise self.erreur
        if self.vide:
            return ""
        return f"[{target}] {text}"


class FauxSynthetiseur:
    def __init__(self, morceaux: tuple[bytes, ...] = (b"\x01\x02", b"\x03\x04"), erreur: Exception | None = None) -> None:
        self.morceaux = morceaux
        self.erreur = erreur
        self.appels: list[dict] = []

    async def stream(self, text: str, *, voice: str, language: str | None = None):
        self.appels.append({"texte": text, "voice": voice, "language": language})
        for morceau in self.morceaux:
            yield AudioChunk(morceau)
        if self.erreur:
            raise self.erreur
        yield StreamCompleted(duration_s=0.5, gen_time_s=0.2, ttfa_ms=120.0, rtf=0.4)


def construire(
    *,
    texte: str = "Bonjour, je m'appelle Camille. J'habite a Lyon.",
    transcriber: FauxTranscriber | None = None,
    translator: FauxTraducteur | None = None,
    synthesizer: FauxSynthetiseur | None = None,
) -> tuple[TranslationPipeline, FauxTranscriber, FauxTraducteur, FauxSynthetiseur]:
    t = transcriber or FauxTranscriber(texte)
    tr = translator or FauxTraducteur()
    s = synthesizer or FauxSynthetiseur()
    pipeline = TranslationPipeline(
        transcriber=t,
        translator=tr,
        synthesizer=s,
        source_language="fr",
        target_language="en",
        voice="profil-1",
    )
    return pipeline, t, tr, s


async def collecter(pipeline: TranslationPipeline, pcm: bytes = b"\x00\x01" * 8000):
    return [evenement async for evenement in pipeline.run(pcm)]


# --------------------------------------------------------------------- nominal


async def test_deux_phrases_donnent_deux_segments_traduits_puis_prononces():
    pipeline, transcriber, traducteur, synthetiseur = construire()

    evenements = await collecter(pipeline)

    audio = [e for e in evenements if isinstance(e, AudioOut)]
    mesures = [e for e in evenements if isinstance(e, SegmentOutcome)]

    assert [m.segment for m in mesures] == [0, 1]
    assert len(audio) == 4  # 2 morceaux par segment
    assert [a.segment for a in audio] == [0, 0, 1, 1]

    # Les langues sont propagees aux bons etages.
    assert transcriber.appels[0]["language"] == "fr"
    assert [appel["target"] for appel in traducteur.appels] == ["en", "en"]
    assert [appel["language"] for appel in synthetiseur.appels] == ["en", "en"]
    assert synthetiseur.appels[0]["voice"] == "profil-1"

    # Les mesures portent des longueurs, jamais le texte.
    assert mesures[0].chars_in == len("Bonjour, je m'appelle Camille.")
    assert mesures[0].chars_out == len("[en] Bonjour, je m'appelle Camille.")
    assert mesures[0].audio_bytes == 4
    assert mesures[0].e2e_ms >= mesures[0].stt_ms + mesures[0].mt_ms


async def test_les_morceaux_d_audio_sortent_avant_les_mesures():
    pipeline, _t, _tr, _s = construire()

    evenements = await collecter(pipeline)

    types = [type(e).__name__ for e in evenements]
    assert types == [
        "AudioOut",
        "AudioOut",
        "SegmentOutcome",
        "AudioOut",
        "AudioOut",
        "SegmentOutcome",
    ]


async def test_un_texte_sans_ponctuation_donne_un_seul_segment_force():
    pipeline, _t, _tr, _s = construire(texte="x" * 300)

    evenements = await collecter(pipeline)
    mesures = [e for e in evenements if isinstance(e, SegmentOutcome)]

    assert len(mesures) >= 2
    assert mesures[0].forced_segment is True


# --------------------------------------------------------------------- cas limites


async def test_transcription_vide_ne_produit_rien():
    pipeline, _t, _tr, synthetiseur = construire(texte="   ")

    assert await collecter(pipeline) == []
    assert synthetiseur.appels == []


async def test_audio_vide_ne_produit_rien():
    pipeline, transcriber, _tr, _s = construire()

    assert await collecter(pipeline, b"") == []
    assert transcriber.appels == []


# --------------------------------------------------------------------- degradation


async def test_echec_de_transcription_est_signale_sans_lever():
    pipeline, _t, _tr, _s = construire(
        transcriber=FauxTranscriber(erreur=RuntimeError("deepgram 500"))
    )

    evenements = await collecter(pipeline)

    assert len(evenements) == 1
    assert isinstance(evenements[0], SegmentFailure)
    assert evenements[0].stage == "stt"
    assert "deepgram 500" in evenements[0].reason


async def test_echec_de_traduction_est_signale_et_rien_n_est_prononce():
    pipeline, _t, _tr, synthetiseur = construire(
        translator=FauxTraducteur(erreur=RuntimeError("gemini 429"))
    )

    evenements = await collecter(pipeline)

    assert [e.stage for e in evenements if isinstance(e, SegmentFailure)] == ["mt", "mt"]
    assert synthetiseur.appels == []


async def test_echec_de_synthese_laisse_partir_l_audio_deja_produit():
    pipeline, _t, _tr, _s = construire(
        synthesizer=FauxSynthetiseur(erreur=RuntimeError("moteur muet"))
    )

    evenements = await collecter(pipeline)

    # Le premier segment a deja livre ses deux morceaux avant l'erreur : on ne les
    # annule pas, l'auditeur les a entendus.
    assert [type(e).__name__ for e in evenements[:2]] == ["AudioOut", "AudioOut"]
    assert isinstance(evenements[2], SegmentFailure)
    assert evenements[2].stage == "tts"

    # Et le segment suivant est quand meme tente : un echec local ne condamne pas la
    # suite de l'enonce.
    echecs = [e for e in evenements if isinstance(e, SegmentFailure)]
    assert [e.segment for e in echecs] == [0, 1]
    assert all(e.stage == "tts" for e in echecs)


async def test_une_traduction_vide_est_signalee():
    pipeline, _t, _tr, synthetiseur = construire(translator=FauxTraducteur(vide=True))

    evenements = await collecter(pipeline)

    assert all(isinstance(e, SegmentFailure) for e in evenements)
    assert evenements[0].reason == "traduction vide"
    assert synthetiseur.appels == []


# --------------------------------------------------------------------- garde-fous


def test_langues_identiques_refusees():
    with pytest.raises(ValueError):
        TranslationPipeline(
            transcriber=FauxTranscriber(),
            translator=FauxTraducteur(),
            synthesizer=FauxSynthetiseur(),
            source_language="fr",
            target_language="fr",
            voice="profil-1",
        )


def test_profil_vocal_obligatoire():
    with pytest.raises(ValueError):
        TranslationPipeline(
            transcriber=FauxTranscriber(),
            translator=FauxTraducteur(),
            synthesizer=FauxSynthetiseur(),
            source_language="fr",
            target_language="en",
            voice="   ",
        )


def test_langues_exposees():
    pipeline, _t, _tr, _s = construire()
    assert pipeline.languages == ("fr", "en")
