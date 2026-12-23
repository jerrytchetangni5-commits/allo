"""Lien avec le backend metier `relay` : ordre de mission et consommation du quota.

Le backend du groupe possede la verite metier : cet appel doit-il etre traduit ? les deux
interlocuteurs ont-ils un profil vocal pret ? reste-t-il du quota ? Le worker ne decide
rien de tout cela, il demande et il obeit.

Etat reel au 18/12/2026 : **ces routes n'existent pas encore** dans `relay` (il n'expose
que les routes client `/calls`, `/calls/{id}/accept`, `/token`...). Ce module implemente le
cote agent contre un contrat minimal, decrit dans `docs/relay-api-interne.md`, pour que le
backend n'ait plus qu'a le brancher de son cote.

Consequences assumees :

* **mode sans backend** (`NoRelay`) : le worker peut tourner en local, sans quota, en le
  signalant clairement. Cela evite de bloquer le developpement sur le binome.
* **une panne de `relay` ne coupe pas l'appel** : si l'ordre de mission est illisible, on
  refuse de traduire (prudent) ; si l'envoi de consommation echoue, on continue et on
  journalise.
"""

from __future__ import annotations

import hashlib
import hmac
import time
from dataclasses import dataclass

import httpx

__all__ = [
    "Mission",
    "NoRelay",
    "RelayClient",
    "RelayError",
    "VoiceNoteJob",
    "signature",
]


# Valeurs alignees sur l'enumeration `TranslationUnavailableReason` du backend.
REASONS = frozenset({"not_requested", "same_language", "voice_missing", "quota_exhausted"})


class RelayError(RuntimeError):
    """Le backend est injoignable ou repond quelque chose d'inexploitable."""


@dataclass(frozen=True, slots=True)
class Mission:
    """Ordre de mission d'un appel.

    Attributes:
        call_id: identifiant de l'appel cote backend.
        enabled: vrai si la traduction doit etre faite.
        reason: si non, pourquoi (`not_requested`, `same_language`, `voice_missing`,
            `quota_exhausted`) ; `None` quand la traduction est active.
        source_language: langue de l'emetteur.
        target_language: langue de l'auditeur.
        voice: profil vocal a utiliser.
        remaining_seconds: quota restant pour la periode courante.
    """

    call_id: str
    enabled: bool
    reason: str | None
    source_language: str
    target_language: str
    voice: str
    remaining_seconds: float

    def __post_init__(self) -> None:
        if self.reason is not None and self.reason not in REASONS:
            raise ValueError(f"raison inconnue : {self.reason}")
        if self.enabled and self.reason is not None:
            raise ValueError("une mission active ne peut pas avoir de raison de refus")


@dataclass(frozen=True, slots=True)
class VoiceNoteJob:
    """Note vocale en attente, telle que le backend la decrit au worker."""

    voice_message_id: str
    message_id: str
    sender_id: str
    source_language: str
    target_language: str
    voice: str
    audio_path: str


def signature(secret: str, body: bytes) -> str:
    """Signature HMAC-SHA256 du corps, en hexadecimal minuscule.

    Conformement au plan (section 13) : l'en-tete `X-Signature` couvre le corps, et
    `X-Timestamp` permet au backend de refuser une requete vieille de plus de 60 s.
    """
    return hmac.new(secret.encode("utf-8"), body, hashlib.sha256).hexdigest()


class RelayClient:
    """Client HTTP des routes internes du backend.

    Example:
        >>> async with RelayClient("http://127.0.0.1:8001", secret) as relay:
        ...     mission = await relay.mission(call_id)
        ...     if not mission.enabled:
        ...         return  # audio original : on ne publie rien
    """

    def __init__(
        self,
        base_url: str,
        secret: str,
        *,
        timeout: float = 10.0,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        if not base_url.strip():
            raise ValueError("URL du backend manquante")
        if not secret.strip():
            raise ValueError("secret interne manquant")

        self._base_url = base_url.rstrip("/")
        self._secret = secret.strip()
        self._client = httpx.AsyncClient(timeout=timeout, transport=transport)

    async def aclose(self) -> None:
        """Ferme le client HTTP."""
        await self._client.aclose()

    async def __aenter__(self) -> RelayClient:
        return self

    async def __aexit__(self, *_exc_info: object) -> None:
        await self.aclose()

    # ------------------------------------------------------------------ API

    async def mission(self, call_id: str) -> Mission:
        """Demande a quoi sert cet appel : traduire ou non, dans quelles langues.

        Raises:
            RelayError: backend injoignable, refus d'authentification, reponse illisible.
        """
        donnees = await self._get(f"/internal/calls/{call_id}/mission")

        try:
            mission = Mission(
                call_id=str(donnees["call_id"]),
                enabled=bool(donnees["translation_enabled"]),
                reason=donnees.get("reason"),
                source_language=str(donnees["source_language"]),
                target_language=str(donnees["target_language"]),
                voice=str(donnees.get("voice") or ""),
                remaining_seconds=float(donnees.get("remaining_seconds", 0.0)),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise RelayError(f"mission illisible : {donnees!r}"[:300]) from exc

        if mission.enabled and not mission.voice:
            raise RelayError("mission active sans profil vocal")

        return mission

    async def room_mission(self, room_name: str) -> dict:
        """Ordre de mission d'une salle, pour un worker dispatche par LiveKit.

        Un worker auto-dispatche ne connait que le nom de la salle : c'est le backend
        qui retrouve l'appel, les langues, les voix clonees et le quota restant.

        Returns:
            Le corps JSON brut : `call_id`, `translation_enabled`, `reason`,
            `participants` (identite, langue, langue cible, voix), `remaining_seconds`.
        """
        from urllib.parse import quote

        return await self._get(f"/internal/calls/by-room/{quote(room_name, safe='')}/mission")

    async def report_usage(self, call_id: str, seconds: float) -> None:
        """Declare les secondes traduites pour cet appel.

        Le backend les ecrit dans `translation_usage(seconds, period)`. On arrondit a
        l'entier superieur : `seconds > 0` est une contrainte en base, et une fraction de
        seconde traduite ne doit pas disparaitre.
        """
        import math

        valeur = max(1, math.ceil(seconds))
        await self._post(
            f"/internal/calls/{call_id}/usage",
            {"call_id": call_id, "translated_seconds": valeur},
        )

    # ------------------------------------------------------------- notes vocales

    async def claim_voice_message(self) -> VoiceNoteJob | None:
        """Reserve la prochaine note vocale `en_attente` aupres du backend.

        Returns:
            Le travail a traiter, ou `None` si la file est vide.
        """
        donnees = await self._post_json("/internal/voice-messages/claim", {})
        brut = donnees.get("job")
        if brut is None:
            return None
        if not isinstance(brut, dict):
            raise RelayError(f"travail de note vocale illisible : {brut!r}"[:300])
        try:
            return VoiceNoteJob(
                voice_message_id=str(brut["voice_message_id"]),
                message_id=str(brut["message_id"]),
                sender_id=str(brut["sender_id"]),
                source_language=str(brut["source_language"]),
                target_language=str(brut["target_language"]),
                voice=str(brut.get("voice") or ""),
                audio_path=str(brut.get("audio_path") or ""),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise RelayError(f"travail de note vocale illisible : {brut!r}"[:300]) from exc

    async def voice_message_audio(self, voice_message_id: str) -> bytes:
        """Telecharge l'audio original d'une note vocale (octets bruts)."""
        return await self._get_bytes(f"/internal/voice-messages/{voice_message_id}/audio")

    async def upload_voice_message_audio(
        self,
        voice_message_id: str,
        audio: bytes,
        *,
        content_type: str = "audio/mp4",
    ) -> dict:
        """Envoie l'audio traduit au backend (stockage Storage prive)."""
        return await self._post_raw(
            f"/internal/voice-messages/{voice_message_id}/audio",
            audio,
            content_type=content_type,
        )

    async def update_voice_message(
        self, voice_message_id: str, **champs: object
    ) -> dict:
        """Met a jour une note vocale (statut, transcription, traduction...)."""
        donnees = await self._patch(
            f"/internal/voice-messages/{voice_message_id}", dict(champs)
        )
        return donnees

    # ------------------------------------------------------------------ interne

    async def _get(self, chemin: str) -> dict:
        try:
            reponse = await self._client.get(f"{self._base_url}{chemin}", headers=self._entetes(b""))
        except httpx.HTTPError as exc:
            raise RelayError(f"backend injoignable ({type(exc).__name__}) : {exc or 'sans detail'}") from exc

        return self._verifier(reponse)

    async def _get_bytes(self, chemin: str) -> bytes:
        try:
            reponse = await self._client.get(f"{self._base_url}{chemin}", headers=self._entetes(b""))
        except httpx.HTTPError as exc:
            raise RelayError(f"backend injoignable ({type(exc).__name__}) : {exc or 'sans detail'}") from exc
        if reponse.status_code >= 400:
            raise RelayError(f"backend {reponse.status_code} : {reponse.text[:200]}")
        return bytes(reponse.content)

    async def _post(self, chemin: str, charge: dict) -> None:
        await self._post_json(chemin, charge)

    async def _post_json(self, chemin: str, charge: dict) -> dict:
        corps = _encoder(charge)
        try:
            reponse = await self._client.post(
                f"{self._base_url}{chemin}",
                content=corps,
                headers={**self._entetes(corps), "Content-Type": "application/json"},
            )
        except httpx.HTTPError as exc:
            raise RelayError(f"backend injoignable ({type(exc).__name__}) : {exc or 'sans detail'}") from exc

        return self._verifier(reponse)

    async def _post_raw(self, chemin: str, corps: bytes, *, content_type: str) -> dict:
        try:
            reponse = await self._client.post(
                f"{self._base_url}{chemin}",
                content=corps,
                headers={**self._entetes(corps), "Content-Type": content_type},
            )
        except httpx.HTTPError as exc:
            raise RelayError(f"backend injoignable ({type(exc).__name__}) : {exc or 'sans detail'}") from exc
        return self._verifier(reponse)

    async def _patch(self, chemin: str, charge: dict) -> dict:
        corps = _encoder(charge)
        try:
            reponse = await self._client.patch(
                f"{self._base_url}{chemin}",
                content=corps,
                headers={**self._entetes(corps), "Content-Type": "application/json"},
            )
        except httpx.HTTPError as exc:
            raise RelayError(f"backend injoignable ({type(exc).__name__}) : {exc or 'sans detail'}") from exc
        return self._verifier(reponse)

    def _entetes(self, corps: bytes) -> dict[str, str]:
        return {
            "X-Timestamp": str(int(time.time())),
            "X-Signature": signature(self._secret, corps),
        }

    @staticmethod
    def _verifier(reponse: httpx.Response) -> dict:
        if reponse.status_code >= 400:
            raise RelayError(f"backend {reponse.status_code} : {reponse.text[:200]}")

        if not reponse.content:
            return {}

        try:
            donnees = reponse.json()
        except ValueError as exc:
            raise RelayError(f"reponse non JSON : {reponse.text[:200]}") from exc

        if not isinstance(donnees, dict):
            raise RelayError("reponse inattendue : objet JSON attendu")

        return donnees


def _encoder(charge: dict) -> bytes:
    """Encodage JSON stable : la signature doit etre reproductible."""
    import json

    return json.dumps(charge, sort_keys=True, separators=(",", ":")).encode("utf-8")


class NoRelay:
    """Mode sans backend : mission construite localement, aucun quota.

    Sert au developpement et aux essais, jamais en production : sans backend, personne ne
    verifie le consentement ni le quota.
    """

    def __init__(self, *, source_language: str, target_language: str, voice: str) -> None:
        self._mission = Mission(
            call_id="local",
            enabled=True,
            reason=None,
            source_language=source_language,
            target_language=target_language,
            voice=voice,
            remaining_seconds=float("inf"),
        )

    async def mission(self, call_id: str) -> Mission:
        """Rend toujours une mission active, au nom de l'appel demande."""
        from dataclasses import replace

        return replace(self._mission, call_id=call_id)

    async def report_usage(self, call_id: str, seconds: float) -> None:  # noqa: ARG002
        """Ne fait rien : il n'y a personne a qui declarer la consommation."""
        return None
