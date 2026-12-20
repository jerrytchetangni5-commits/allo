"""Traduction d'un segment via Gemini (API generateContent).

Le prompt est construit ici, en un seul endroit et de facon deterministe, pour deux
raisons : il est testable sans reseau, et il ne peut pas deriver d'un appel a l'autre.

Regles imposees au modele, chacune pour une raison precise :

* **rendre uniquement la traduction** : toute phrase de politesse serait prononcee par la
  synthese vocale et donc entendue par l'interlocuteur ;
* **conserver noms propres, nombres et ponctuation finale** : la ponctuation guide le
  decoupage et l'intonation ;
* **si le texte est deja dans la langue cible, le rendre inchange** : evite les
  reformulations parasites sur les mots courts ;
* **pas de note, pas de guillemets** : le texte part directement dans la synthese.
"""

from __future__ import annotations

import httpx

__all__ = ["GeminiTranslator", "TranslationError", "build_prompt", "language_name"]

# Noms en clair : le modele suit mieux « translate into English » que « translate into en ».
_LANGUAGE_NAMES = {
    "fr": "French",
    "en": "English",
    "es": "Spanish",
}

_SUPPORTED = frozenset(_LANGUAGE_NAMES)


class TranslationError(RuntimeError):
    """Echec de traduction (reseau, quota, reponse inexploitable ou vide)."""


def _normaliser(texte: str) -> str:
    """Forme comparable d'un texte : casse et espaces neutralises."""
    return " ".join(texte.split()).casefold()


def language_name(code: str) -> str:
    """Nom en clair d'une langue du perimetre, ou le code s'il est inconnu."""
    return _LANGUAGE_NAMES.get(code.lower(), code)


def build_prompt(text: str, *, source: str, target: str) -> str:
    """Construit l'instruction envoyee au modele.

    Fonction pure : le meme texte produit toujours la meme consigne.
    """
    return (
        "You are the translation stage of a live phone call. "
        f"Translate the user's message from {language_name(source)} to "
        f"{language_name(target)}.\n"
        "Rules:\n"
        "- Output only the translation, with no quotes, no labels, no explanations.\n"
        "- Keep proper nouns, numbers and unit symbols unchanged.\n"
        "- Keep the final punctuation, because it drives speech intonation.\n"
        "- If the text is already in the target language, return it unchanged.\n"
        "- Never answer the message, never add anything to it."
    )


class GeminiTranslator:
    """Client minimal de l'API generateContent de Google.

    Example:
        >>> trad = GeminiTranslator(cle, "gemini-3.1-flash-lite")
        >>> await trad.translate("Bonjour.", source="fr", target="en")
        'Hello.'
    """

    def __init__(
        self,
        cle: str,
        modele: str,
        *,
        base_url: str = "https://generativelanguage.googleapis.com/v1beta",
        timeout: float = 20.0,
        temperature: float = 0.2,
        refuse_identical_over: int | None = 24,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        if not cle.strip():
            raise ValueError("cle Gemini vide")
        if not modele.strip():
            raise ValueError("modele Gemini vide")
        if not modele.strip().startswith("gemini"):
            raise ValueError(
                f"modele inattendu « {modele} » : verifier GEMINI_MODEL (ex. gemini-3.1-flash-lite)"
            )

        self._cle = cle.strip()
        self._modele = modele.strip()
        self._base_url = base_url.rstrip("/")
        self._temperature = temperature
        # Au-dela de cette longueur, une traduction identique a la source n'est pas un
        # hasard : c'est un modele qui a recopie. `None` desactive la verification.
        self._refuse_identical_over = refuse_identical_over
        self._client = httpx.AsyncClient(timeout=timeout, transport=transport)

    async def aclose(self) -> None:
        """Ferme le client HTTP."""
        await self._client.aclose()

    async def __aenter__(self) -> GeminiTranslator:
        return self

    async def __aexit__(self, *_exc_info: object) -> None:
        await self.aclose()

    async def translate(self, text: str, *, source: str, target: str) -> str:
        """Traduit un segment.

        Args:
            text: segment a traduire (deja decoupe et ponctue).
            source: langue parlee par l'emetteur.
            target: langue de l'auditeur.

        Returns:
            La traduction, sans espace superflu.

        Raises:
            TranslationError: erreur du service, reponse vide, ou traduction identique a
                la source. Ces deux derniers cas ne doivent **jamais** etre prononces :
                le destinataire entendrait sa propre langue dans la voix du locuteur.
            ValueError: langue hors perimetre.
        """
        for code in (source, target):
            if code.lower() not in _SUPPORTED:
                raise ValueError(f"langue non prise en charge : {code} (attendu : fr, en, es)")

        contenu = text.strip()
        if not contenu:
            return ""

        corps = {
            "systemInstruction": {
                "parts": [{"text": build_prompt(contenu, source=source, target=target)}]
            },
            "contents": [{"role": "user", "parts": [{"text": contenu}]}],
            "generationConfig": {
                "temperature": self._temperature,
                # Une traduction n'a pas besoin de reflexion longue : on coupe court pour
                # que la latence reste celle du modele, pas celle d'un raisonnement.
                "thinkingConfig": {"thinkingBudget": 0},
            },
        }

        url = f"{self._base_url}/models/{self._modele}:generateContent"

        try:
            reponse = await self._client.post(url, params={"key": self._cle}, json=corps)
        except httpx.HTTPError as exc:
            raise TranslationError(
                f"Gemini injoignable ({type(exc).__name__}) : {exc or 'sans detail'}"
            ) from exc

        if reponse.status_code != 200:
            raise TranslationError(f"Gemini {reponse.status_code} : {reponse.text[:200]}")

        traduit = self._extract(reponse.json())

        if not traduit:
            raise TranslationError("traduction vide : le modele n'a rien rendu")

        if self._est_un_ecuh(contenu, traduit):
            raise TranslationError(
                "traduction inchangee : le modele a recopie le texte source"
            )

        return traduit

    def _est_un_ecuh(self, source: str, traduit: str) -> bool:
        """Vrai si le modele a rendu la source telle quelle (defaut de traduction).

        Un texte identique est legitime quand il n'est fait que de noms propres ou de
        sigles : on ne refuse donc que les textes assez longs pour exclure le hasard.
        """
        seuil = self._refuse_identical_over
        if seuil is None:
            return False

        return _normaliser(source) == _normaliser(traduit) and len(_normaliser(source)) >= seuil

    @staticmethod
    def _extract(donnees: object) -> str:
        """Recupere le texte de la reponse, ou leve une erreur explicite."""
        try:
            parts = donnees["candidates"][0]["content"]["parts"]  # type: ignore[index]
            texte = "".join(part.get("text", "") for part in parts)
        except (KeyError, IndexError, TypeError, AttributeError) as exc:
            raise TranslationError(f"reponse Gemini inattendue : {donnees!r}"[:300]) from exc

        return " ".join(texte.split()).strip()
