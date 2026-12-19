"""Transcription d'un enonce via Deepgram (API REST).

Choix : appel **par enonce complet** plutot que flux temps reel. Le detecteur
(`utterance.py`) fournit deja des blocs finis ; on evite ainsi de gerer un second etat
d'ouverture de flux, au prix d'une latence d'un aller-retour par enonce.

`punctuate` et `smart_format` sont demandes explicitement : sans ponctuation, le
segmentateur (`segmenter.py`) ne peut pas decouper proprement pour la synthese.
"""

from __future__ import annotations

import httpx

from .audio import pcm16_to_wav

__all__ = ["DeepgramTranscriber", "TranscriptionError"]


class TranscriptionError(RuntimeError):
    """Echec de transcription (reseau, quota, reponse inexploitable)."""


class DeepgramTranscriber:
    """Client minimal de l'API d'ecoute de Deepgram.

    Example:
        >>> t = DeepgramTranscriber("cle")
        >>> await t.transcribe(pcm, sample_rate=16000, language="fr")
        'Bonjour, je m'appelle Camille.'
    """

    def __init__(
        self,
        api_key: str,
        *,
        model: str = "nova-3",
        url: str = "https://api.deepgram.com/v1/listen",
        timeout: float = 20.0,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        if not api_key.strip():
            raise ValueError("cle Deepgram vide")

        self._api_key = api_key.strip()
        self._model = model
        self._url = url
        self._timeout = timeout
        self._client = httpx.AsyncClient(timeout=timeout, transport=transport)

    async def aclose(self) -> None:
        """Ferme le client HTTP (a appeler en fin d'appel)."""
        await self._client.aclose()

    async def __aenter__(self) -> DeepgramTranscriber:
        return self

    async def __aexit__(self, *_exc_info: object) -> None:
        await self.aclose()

    async def transcribe(self, pcm: bytes, *, sample_rate: int, language: str) -> str:
        """Transcrit un bloc PCM16 monocanal.

        Args:
            pcm: audio de l'enonce, PCM16 monocanal.
            sample_rate: frequence du bloc (16000 recommande par Deepgram).
            language: code de langue parle (`fr`, `en`, `es`).

        Returns:
            Le texte transcrit, espaces normalises. Chaine vide si aucun mot reconnu.

        Raises:
            TranscriptionError: reponse non exploitable ou erreur du service.
        """
        if not pcm:
            return ""

        params = {
            "model": self._model,
            "language": language,
            "smart_format": "true",
            "punctuate": "true",
        }

        try:
            reponse = await self._client.post(
                self._url,
                params=params,
                headers={
                    "Authorization": "Token " + self._api_key,
                    "Content-Type": "audio/wav",
                },
                content=pcm16_to_wav(pcm, sample_rate),
            )
        except httpx.HTTPError as exc:
            raise TranscriptionError(
                f"Deepgram injoignable ({type(exc).__name__}) : {exc or 'sans detail'}"
            ) from exc

        if reponse.status_code != 200:
            raise TranscriptionError(
                f"Deepgram {reponse.status_code} : {reponse.text[:200]}"
            )

        return self._extract(reponse.json())

    @staticmethod
    def _extract(donnees: object) -> str:
        """Recupere la transcription dans la reponse Deepgram, ou leve une erreur claire."""
        try:
            alternatives = donnees["results"]["channels"][0]["alternatives"]  # type: ignore[index]
            texte = alternatives[0].get("transcript", "")
        except (KeyError, IndexError, TypeError, AttributeError) as exc:
            raise TranscriptionError(f"reponse Deepgram inattendue : {donnees!r}"[:300]) from exc

        return " ".join(str(texte).split())
