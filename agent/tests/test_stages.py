"""Tests des etages reseau (Deepgram, Gemini) avec des transports HTTP simules.

Aucune requete reelle : `httpx.MockTransport` intercepte les appels. On verifie donc ce
qui compte vraiment — la requete envoyee, et le traitement de la reponse — sans consommer
de quota ni dependre du reseau.
"""

from __future__ import annotations

import json

import httpx
import pytest

from allo_agent.pipeline.transcribe import DeepgramTranscriber, TranscriptionError
from allo_agent.pipeline.translate import (
    GeminiTranslator,
    TranslationError,
    build_prompt,
    language_name,
)


def transport(handler) -> httpx.MockTransport:
    return httpx.MockTransport(handler)


# --------------------------------------------------------------------- Deepgram


def reponse_deepgram(texte: str) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "results": {
                "channels": [
                    {"alternatives": [{"transcript": texte, "confidence": 0.99}]}
                ]
            }
        },
    )


async def test_transcription_nominale():
    vue: dict = {}

    def handler(requete: httpx.Request) -> httpx.Response:
        vue["url"] = requete.url
        vue["auth"] = requete.headers.get("Authorization")
        vue["content_type"] = requete.headers.get("Content-Type")
        vue["corps"] = requete.content
        return reponse_deepgram("Bonjour, je m'appelle Camille.")

    transcriber = DeepgramTranscriber("cle-de" + "-test", transport=transport(handler))

    texte = await transcriber.transcribe(b"\x00\x01" * 16000, sample_rate=16000, language="fr")
    await transcriber.aclose()

    assert texte == "Bonjour, je m'appelle Camille."
    assert vue["url"].params["model"] == "nova-3"
    assert vue["url"].params["language"] == "fr"
    # La ponctuation est indispensable au segmentateur.
    assert vue["url"].params["punctuate"] == "true"
    assert vue["url"].params["smart_format"] == "true"
    assert vue["auth"] == "Token " + "cle-de-test"
    assert vue["content_type"] == "audio/wav"
    # Le corps est bien un WAV, pas du PCM nu.
    assert vue["corps"][:4] == b"RIFF"


async def test_transcription_normalise_les_espaces():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return reponse_deepgram("  Bonjour   le   monde \n")

    transcriber = DeepgramTranscriber("cle", transport=transport(handler))
    assert await transcriber.transcribe(b"\x00\x00" * 100, sample_rate=16000, language="fr") == "Bonjour le monde"


async def test_transcription_vide_ne_fait_aucun_appel():
    appels = []

    def handler(requete: httpx.Request) -> httpx.Response:
        appels.append(requete)
        return reponse_deepgram("")

    transcriber = DeepgramTranscriber("cle", transport=transport(handler))

    assert await transcriber.transcribe(b"", sample_rate=16000, language="fr") == ""
    assert appels == []


async def test_erreur_http_deepgram():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(401, text="invalid credentials")

    transcriber = DeepgramTranscriber("cle", transport=transport(handler))

    with pytest.raises(TranscriptionError) as erreur:
        await transcriber.transcribe(b"\x00\x00" * 100, sample_rate=16000, language="fr")

    assert "401" in str(erreur.value)


async def test_reponse_deepgram_inexploitable():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"resultats": {}})

    transcriber = DeepgramTranscriber("cle", transport=transport(handler))

    with pytest.raises(TranscriptionError):
        await transcriber.transcribe(b"\x00\x00" * 100, sample_rate=16000, language="fr")


def test_cle_deepgram_obligatoire():
    with pytest.raises(ValueError):
        DeepgramTranscriber("   ")


# --------------------------------------------------------------------- Gemini


def reponse_gemini(texte: str) -> httpx.Response:
    return httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": texte}]}}]})


async def test_traduction_nominale():
    vue: dict = {}

    def handler(requete: httpx.Request) -> httpx.Response:
        vue["url"] = requete.url
        vue["corps"] = json.loads(requete.content)
        return reponse_gemini("Hello, my name is Camille.")

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    resultat = await trad.translate("Bonjour, je m'appelle Camille.", source="fr", target="en")
    await trad.aclose()

    assert resultat == "Hello, my name is Camille."
    assert vue["url"].params["key"] == "cle"
    assert "gemini-3.1-flash-lite" in str(vue["url"])

    corps = vue["corps"]
    consigne = corps["systemInstruction"]["parts"][0]["text"]
    assert "French" in consigne and "English" in consigne
    assert corps["contents"][0]["parts"][0]["text"] == "Bonjour, je m'appelle Camille."
    # Pas de reflexion longue : la latence doit rester celle du modele.
    assert corps["generationConfig"]["thinkingConfig"]["thinkingBudget"] == 0


async def test_traduction_vide_ne_fait_aucun_appel():
    def handler(_requete: httpx.Request) -> httpx.Response:
        raise AssertionError("aucun appel ne devait partir")

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    assert await trad.translate("   ", source="fr", target="en") == ""


async def test_traduction_refuse_une_langue_hors_perimetre():
    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(lambda r: reponse_gemini("x")))

    with pytest.raises(ValueError):
        await trad.translate("Bonjour.", source="fr", target="de")


async def test_reponse_gemini_vide_leve_une_erreur():
    """Une reponse vide ne doit JAMAIS faire prononcer le texte source.

    Le destinataire entendrait alors du francais dans sa propre langue, avec une voix
    clonee : c'est pire qu'un silence, parce que cela parait fonctionner.
    """

    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"candidates": [{"content": {"parts": []}}]})

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    with pytest.raises(TranslationError) as erreur:
        await trad.translate("Bonjour, je m'appelle Camille.", source="fr", target="en")

    assert "vide" in str(erreur.value)


async def test_reponse_gemini_identique_a_la_source_est_refusee():
    """Un modele qui recopie la source produit le meme defaut qu'une reponse vide."""

    def handler(_requete: httpx.Request) -> httpx.Response:
        return reponse_gemini("Bonjour, je m'appelle Camille.")

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    with pytest.raises(TranslationError) as erreur:
        await trad.translate("Bonjour, je m'appelle Camille.", source="fr", target="en")

    assert "inchangee" in str(erreur.value)


async def test_un_texte_court_identique_reste_accepte():
    """Un mot propre identique d'une langue a l'autre est legitime (nom, sigle)."""

    def handler(_requete: httpx.Request) -> httpx.Response:
        return reponse_gemini("Paris")

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    assert await trad.translate("Paris", source="fr", target="en") == "Paris"


async def test_erreur_http_gemini():
    def handler(_requete: httpx.Request) -> httpx.Response:
        return httpx.Response(429, text="quota exceeded")

    trad = GeminiTranslator("cle", "gemini-3.1-flash-lite", transport=transport(handler))

    with pytest.raises(TranslationError) as erreur:
        await trad.translate("Bonjour.", source="fr", target="en")

    assert "429" in str(erreur.value)


def test_modele_gemini_verifie_a_la_construction():
    with pytest.raises(ValueError):
        GeminiTranslator("cle", "")
    with pytest.raises(ValueError):
        GeminiTranslator("cle", "gpt-4")
    with pytest.raises(ValueError):
        GeminiTranslator("  ", "gemini-3.1-flash-lite")


# --------------------------------------------------------------------- prompt


def test_le_prompt_est_deterministe_et_contient_les_langues():
    prompt = build_prompt("Bonjour.", source="fr", target="es")

    assert prompt == build_prompt("Bonjour.", source="fr", target="es")
    assert "French" in prompt
    assert "Spanish" in prompt
    assert "Output only the translation" in prompt


@pytest.mark.parametrize(
    ("code", "attendu"),
    [("fr", "French"), ("en", "English"), ("es", "Spanish"), ("de", "de")],
)
def test_nom_de_langue(code: str, attendu: str):
    assert language_name(code) == attendu
