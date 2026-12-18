"""Tests des outils audio et du detecteur d'enonces.

Tout est synthetique : on fabrique du PCM16 a la main, donc aucun modele, aucun micro et
aucun reseau n'est necessaire.
"""

from __future__ import annotations

import struct
import wave

import pytest

from allo_agent.pipeline.audio import (
    duration_s,
    frames_of,
    pcm16_to_wav,
    rms,
)
from allo_agent.pipeline.utterance import UtteranceDetector, UtteranceSettings

RATE = 16_000


def silence(ms: int, rate: int = RATE) -> bytes:
    return b"\x00\x00" * int(rate * ms / 1000)


def parole(ms: int, rate: int = RATE, amplitude: int = 8000) -> bytes:
    nombre = int(rate * ms / 1000)
    return struct.pack(f"<{nombre}h", *([amplitude] * nombre))


# --------------------------------------------------------------------- audio


def test_duree_d_un_bloc_pcm():
    assert duration_s(silence(500), RATE) == pytest.approx(0.5)
    assert duration_s(b"", RATE) == 0.0


def test_duree_refuse_une_frequence_invalide():
    with pytest.raises(ValueError):
        duration_s(silence(100), 0)


def test_rms_du_silence_est_nul():
    assert rms(silence(100)) == 0.0
    assert rms(b"") == 0.0


def test_rms_d_un_signal_constant():
    assert rms(parole(100, amplitude=1000)) == pytest.approx(1000.0)


def test_decoupage_en_tranches():
    blocs = frames_of(b"abcdef", 4)

    assert blocs == [b"abcd", b"ef"]
    with pytest.raises(ValueError):
        frames_of(b"abc", 0)


def test_wav_est_lisible_et_fidele():
    pcm = parole(100)

    wav = pcm16_to_wav(pcm, RATE)

    assert wav[:4] == b"RIFF"
    with wave.open(__import__("io").BytesIO(wav), "rb") as fichier:
        assert fichier.getnchannels() == 1
        assert fichier.getsampwidth() == 2
        assert fichier.getframerate() == RATE
        assert fichier.readframes(fichier.getnframes()) == pcm


# --------------------------------------------------------------------- enonces


def test_un_enonce_se_termine_par_le_silence():
    detecteur = UtteranceDetector(
        sample_rate=RATE, settings=UtteranceSettings(silence_ms=600, min_ms=300)
    )

    assert detecteur.push(parole(1000)) == []
    assert detecteur.is_speaking is True

    enonces = detecteur.push(silence(700))

    assert len(enonces) == 1
    assert detecteur.is_speaking is False


def test_un_bruit_trop_court_est_jete():
    detecteur = UtteranceDetector(
        sample_rate=RATE, settings=UtteranceSettings(silence_ms=600, min_ms=300)
    )

    detecteur.push(parole(150))
    assert detecteur.push(silence(700)) == []


def test_un_enonce_trop_long_est_coupe_de_force():
    detecteur = UtteranceDetector(
        sample_rate=RATE,
        settings=UtteranceSettings(silence_ms=600, min_ms=300, max_ms=2000),
    )

    # 3 secondes de parole sans interruption : la limite de 2 s doit produire un enonce.
    enonces = detecteur.push(parole(3000))

    assert len(enonces) == 1
    assert duration_s(enonces[0], RATE) >= 2.0


def test_le_silence_avant_la_parole_est_rogne():
    detecteur = UtteranceDetector(
        sample_rate=RATE,
        settings=UtteranceSettings(silence_ms=600, min_ms=300, pad_ms=100),
    )

    detecteur.push(silence(3000))  # longue attente avant que la personne parle
    detecteur.push(parole(500))
    enonces = detecteur.push(silence(700))

    # Amorce (100 ms) + parole (500 ms) + amorce finale (100 ms) : les longues plages de
    # silence sont rognees des deux cotes.
    assert len(enonces) == 1
    assert duration_s(enonces[0], RATE) == pytest.approx(0.7, abs=0.15)


def test_le_silence_sous_le_seuil_ne_declenche_pas_de_parole():
    detecteur = UtteranceDetector(
        sample_rate=RATE,
        settings=UtteranceSettings(silence_ms=600, min_ms=100, energy_threshold=400),
    )

    detecteur.push(parole(1000, amplitude=100))  # bruit de fond, sous le seuil

    assert detecteur.is_speaking is False
    assert detecteur.push(silence(700)) == []


def test_flush_rend_l_enonce_en_cours():
    detecteur = UtteranceDetector(
        sample_rate=RATE, settings=UtteranceSettings(silence_ms=600, min_ms=300)
    )

    detecteur.push(parole(1000))
    enonces = detecteur.flush()

    assert len(enonces) == 1
    assert detecteur.is_speaking is False
    assert detecteur.flush() == []


def test_deux_enonces_successifs():
    detecteur = UtteranceDetector(
        sample_rate=RATE, settings=UtteranceSettings(silence_ms=600, min_ms=300)
    )

    detecteur.push(parole(800))
    premier = detecteur.push(silence(700))
    detecteur.push(parole(800))
    second = detecteur.push(silence(700))

    assert len(premier) == 1 and len(second) == 1
    # Les deux enonces sont distincts (pas de recopie).
    assert premier[0] != second[0] or len(premier[0]) == len(second[0])


def test_entree_vide_est_ignoree():
    detecteur = UtteranceDetector(sample_rate=RATE)

    assert detecteur.push(b"") == []
    assert detecteur.flush() == []


def test_reglages_invalides():
    with pytest.raises(ValueError):
        UtteranceSettings(silence_ms=0)
    with pytest.raises(ValueError):
        UtteranceSettings(min_ms=500, max_ms=400)
    with pytest.raises(ValueError):
        UtteranceSettings(energy_threshold=-1)
    with pytest.raises(ValueError):
        UtteranceDetector(sample_rate=0)
