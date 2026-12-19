"""Tests de la traduction d'une note vocale.

Le coeur du pipeline est deja couvert par `test_flow.py` ; on verifie ici ce que la note
ajoute : l'audio assemble, le compte des segments, le refus quand rien n'aboutit, et le
fait qu'une note n'est pas un appel (pas de flux, pas de piste).
"""

from __future__ import annotations

import pytest

from allo_agent.pipeline.voice_note import VoiceNoteError, VoiceNoteTranslator
from tests.test_flow import FauxSynthetiseur, FauxTraducteur, FauxTranscriber


def construire(
    *,
    texte: str = "Bonjour, je m'appelle Camille. J'habite a Lyon.",
    transcriber: FauxTranscriber | None = None,
    translator: FauxTraducteur | None = None,
    synthesizer: FauxSynthetiseur | None = None,
    source: str = "fr",
    target: str = "en",
) -> tuple[VoiceNoteTranslator, FauxSynthetiseur]:
    synth = synthesizer or FauxSynthetiseur()
    trad = VoiceNoteTranslator(
        transcriber=transcriber or FauxTranscriber(texte),
        translator=translator or FauxTraducteur(),
        synthesizer=synth,
        source_language=source,
        target_language=target,
        voice="profil-1",
    )
    return trad, synth


async def test_une_note_produit_un_audio_assemble():
    trad, _synth = construire()

    resultat = await trad.translate(b"\x00\x01" * 8000)

    # Deux segments, deux morceaux de 4 octets chacun.
    assert resultat.audio == b"\x01\x02\x03\x04" * 2
    assert resultat.segments == 2
    assert resultat.segments_ok == 2
    assert resultat.failures == ()
    assert resultat.complete is True
    # 8 octets de PCM16 a 24 kHz mono, soit 4 echantillons
    assert resultat.duration_s == pytest.approx(4 / 24_000)


async def test_les_mesures_par_segment_sont_conservees():
    trad, _synth = construire()

    resultat = await trad.translate(b"\x00\x01" * 8000)

    assert [o.segment for o in resultat.outcomes] == [0, 1]
    assert all(o.chars_in > 0 for o in resultat.outcomes)
    assert resultat.elapsed_ms > 0


async def test_les_langues_sont_exposees():
    trad, _synth = construire(source="fr", target="es")
    assert trad.languages == ("fr", "es")


async def test_note_vide_refusee():
    trad, _synth = construire()

    with pytest.raises(VoiceNoteError) as erreur:
        await trad.translate(b"")

    assert "vide" in str(erreur.value)


async def test_echec_total_leve_une_erreur_explicite():
    """Si rien n'aboutit, mieux vaut refuser que livrer du silence au destinataire."""
    trad, _synth = construire(
        transcriber=FauxTranscriber(erreur=RuntimeError("deepgram 500"))
    )

    with pytest.raises(VoiceNoteError) as erreur:
        await trad.translate(b"\x00\x01" * 8000)

    assert "deepgram 500" in str(erreur.value)


async def test_echec_partiel_rend_quand_meme_l_audio():
    """Un segment en echec ne doit pas annuler les autres : la note reste livrable."""
    trad, _synth = construire(
        synthesizer=FauxSynthetiseur(erreur=RuntimeError("moteur muet"))
    )

    resultat = await trad.translate(b"\x00\x01" * 8000)

    assert resultat.audio
    assert resultat.complete is False
    assert len(resultat.failures) == 2
    assert resultat.segments_ok == 0


async def test_traduction_vide_signalee_comme_echec():
    trad, _synth = construire(translator=FauxTraducteur(vide=True))

    with pytest.raises(VoiceNoteError) as erreur:
        await trad.translate(b"\x00\x01" * 8000)

    assert "traduction vide" in str(erreur.value)
