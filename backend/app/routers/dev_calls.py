"""Signalisation d'appel reelle, en memoire vive (mode developpement).

But : permettre a deux personnes de **s'appeler vraiment** : chacune ouvre
l'application, saisit son nom, voit qui est en ligne, appelle, et l'autre
telephone **sonne** puis repond. Avec un serveur LiveKit joignable depuis
Internet, les deux personnes ne sont pas obligees d'etre sur le meme reseau.

Ce module tient la couche « qui appelle qui » :

* comptes ephemères : un nom, un identifiant, une cle de session ;
* presence : qui est connecte (WebSocket ouverte) ;
* sonnerie : la creation d'un appel pousse un evenement au destinataire ;
* acceptation / refus / fin : les deux cotes sont notifies ;
* acces LiveKit : delivres a l'appelant et au destinataire au bon moment
  (le destinataire ne recoit son acces qu'en acceptant).

Rien n'est persiste : un redemarrage du backend vide tout. La version de
production remplace cette couche par Supabase Auth + les tables `calls` et
`contacts` (voir `backend/app/routers/calls.py` et `backend/supabase/`).

A ne pas exposer tel quel sur Internet : la cle de session tient lieu
d'authentification, sans mot de passe.
"""

from __future__ import annotations

import os
import pathlib
import secrets
import subprocess
import sys
import time
from dataclasses import dataclass, field

import httpx
from fastapi import (
    APIRouter,
    File,
    Form,
    HTTPException,
    Request,
    UploadFile,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from pydantic import BaseModel, Field

from app.config import settings
from app.services.livekit_tokens import build_room_name, issue_access_token

router = APIRouter(prefix="/dev", tags=["dev-signaling"])

LANGUAGES = {"fr", "en", "es"}


@dataclass
class DevUser:
    """Compte ephemere : le nom sert d'identite visible dans la liste."""

    id: str
    nom: str
    cle: str
    langue: str = "fr"
    profil: str = ""  # identifiant du profil vocal clone (VoiceStudio)
    en_ligne: bool = False
    sockets: list = field(default_factory=list)


@dataclass
class DevCall:
    id: str
    room: str
    appelant: str
    destinataire: str
    statut: str  # en_attente | en_cours | refuse | termine
    traduction: bool
    langue_source: str
    langue_cible: str
    cree_le: float


import json as _json

# Processus de traduction lances pour les appels en cours (salle -> processus).
_AGENTS = {}

RACINE_DEPOT = pathlib.Path(__file__).resolve().parents[3]


def _python_agent() -> str:
    """Interpreteur de l'agent : celui du venv du depot par defaut."""
    if settings.agent_python:
        return settings.agent_python
    dossier = pathlib.Path(settings.agent_dir) if settings.agent_dir else RACINE_DEPOT / "agent"
    for candidat in (dossier / ".venv" / "Scripts" / "python.exe", dossier / ".venv" / "bin" / "python"):
        if candidat.exists():
            return str(candidat)
    return sys.executable


def _demarrer_agent(salle: str, plans: list[dict]) -> None:
    """Lance l'agent de traduction sur la salle de l'appel (une salle = un agent).

    `plans` decrit chaque participant : sa langue, la langue de l'autre et le
    profil vocal clone qui doit prononcer la traduction.
    """
    if not settings.agent_autostart or salle in _AGENTS:
        return
    if not plans:
        print(f"aucune traduction possible pour {salle} (meme langue des deux cotes)")
        return
    dossier = pathlib.Path(settings.agent_dir) if settings.agent_dir else RACINE_DEPOT / "agent"
    commande = [
        _python_agent(), "-m", "allo_agent", "dev",
        "--room", salle,
        "--participants", _json.dumps(plans, ensure_ascii=False),
        "--sans-quota",
    ]
    try:
        options = {}
        if os.name == "nt":
            options["creationflags"] = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        # Les journaux de l'agent sont conserves : sans eux, aucune chance de
        # comprendre pourquoi une phrase n'arrive pas.
        journal = RACINE_DEPOT / "var" / f"agent-{salle}.log"
        journal.parent.mkdir(parents=True, exist_ok=True)
        sortie = open(journal, "ab")
        processus = subprocess.Popen(
            commande,
            cwd=str(dossier),
            stdout=sortie,
            stderr=subprocess.STDOUT,
            **options,
        )
        _AGENTS[salle] = processus
        paires = ", ".join(
            f"{plan.get('language')} -> {plan.get('target_language')}" for plan in plans
        )
        print(f"agent de traduction demarre pour la salle {salle} ({paires})")
    except Exception as exc:  # noqa: BLE001 - un agent absent ne doit pas casser l'appel
        print(f"agent de traduction non demarre ({exc})")


def arreter_tous_agents() -> None:
    """Arrete les agents encore en cours (arret du backend)."""
    for salle in list(_AGENTS):
        _arreter_agent(salle)


def _arreter_agent(salle: str) -> None:
    processus = _AGENTS.pop(salle, None)
    if processus is None:
        return
    try:
        processus.terminate()
        processus.wait(timeout=10)
    except Exception:  # noqa: BLE001
        try:
            processus.kill()
        except Exception:  # noqa: BLE001
            pass


_USERS = {}
_PAR_CLE = {}
_CALLS = {}
_NOMS = {}


# --- Modeles ---------------------------------------------------------------


class RegisterIn(BaseModel):
    nom: str = Field(min_length=1, max_length=40)
    langue: str = "fr"
    profil: str = ""


class CallIn(BaseModel):
    destinataire: str = Field(min_length=1)
    traduction: bool = True
    langue_source: str = "fr"
    langue_cible: str = "en"


# --- Helpers ---------------------------------------------------------------


def _charger_comptes() -> None:
    """Relit les comptes enregistres au demarrage precedent."""
    try:
        chemin = RACINE_DEPOT / "var" / "dev-comptes.json"
        if not chemin.exists():
            return
        for brut in _json.loads(chemin.read_text(encoding="utf-8")):
            user = DevUser(
                id=brut["id"],
                nom=brut["nom"],
                cle=brut["cle"],
                langue=brut.get("langue", "fr"),
                profil=brut.get("profil", ""),
            )
            _USERS[user.id] = user
            _PAR_CLE[user.cle] = user.id
            _NOMS[user.nom.casefold()] = user.id
    except Exception as exc:  # noqa: BLE001 - un fichier illisible ne bloque pas le demarrage
        print(f"comptes d'essai non relus ({exc})")


def _sauver_comptes() -> None:
    try:
        chemin = RACINE_DEPOT / "var" / "dev-comptes.json"
        chemin.parent.mkdir(parents=True, exist_ok=True)
        chemin.write_text(
            _json.dumps(
                [
                    {"id": u.id, "nom": u.nom, "cle": u.cle, "langue": u.langue, "profil": u.profil}
                    for u in _USERS.values()
                ]
            ),
            encoding="utf-8",
        )
    except Exception as exc:  # noqa: BLE001
        print(f"comptes d'essai non sauves ({exc})")


def _cle_de(request: Request) -> str:
    brut = request.headers.get("authorization") or ""
    if brut.lower().startswith("bearer "):
        brut = brut[7:]
    return brut.strip()


def _utilisateur(cle: str) -> DevUser:
    identifiant = _PAR_CLE.get(cle)
    if not identifiant or identifiant not in _USERS:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Session inconnue")
    return _USERS[identifiant]


def _plans_pour(appelant: DevUser, destinataire: DevUser) -> list[dict]:
    """Un plan par locuteur : ses mots, dans la langue de l'autre, avec sa voix."""
    plans = []
    for locuteur, auditeur in ((appelant, destinataire), (destinataire, appelant)):
        if locuteur.langue == auditeur.langue:
            continue
        plans.append(
            {
                "identity": locuteur.id,
                "language": locuteur.langue,
                "voice": locuteur.profil or settings.agent_voice,
                "target_language": auditeur.langue,
            }
        )
    return plans


def _acces_livekit(user: DevUser, room: str) -> dict:
    """Acces LiveKit d'un participant (URL + jeton a duree limitee)."""
    jeton = issue_access_token(room_name=room, identity=user.id, name=user.nom)
    return {"url": settings.livekit_url, "jeton": jeton, "salle": room}


def _public(user: DevUser) -> dict:
    return {"id": user.id, "nom": user.nom, "en_ligne": user.en_ligne}


def _appel_public(call: DevCall) -> dict:
    appelant = _USERS.get(call.appelant)
    return {
        "id": call.id,
        "salle": call.room,
        "statut": call.statut,
        "appelant": _public(appelant) if appelant else {"id": call.appelant, "nom": "?", "en_ligne": False},
        "destinataire": call.destinataire,
        "traduction": call.traduction,
        "langue_source": call.langue_source,
        "langue_cible": call.langue_cible,
    }


async def _pousser(user: DevUser, message: dict) -> None:
    """Envoie un evenement a toutes les sockets ouvertes d'un utilisateur."""
    for socket in list(user.sockets):
        try:
            await socket.send_json(message)
        except Exception:  # noqa: BLE001 - une socket morte ne doit rien casser
            if socket in user.sockets:
                user.sockets.remove(socket)


async def _pousser_presence() -> None:
    message = {"type": "presence", "pairs": [_public(u) for u in _USERS.values()]}
    for user in list(_USERS.values()):
        await _pousser(user, message)


# --- Routes ----------------------------------------------------------------


_charger_comptes()


@router.post("/register", status_code=status.HTTP_201_CREATED)
def register(body: RegisterIn) -> dict:
    nom = " ".join(body.nom.split())
    normalise = nom.casefold()
    existant = _NOMS.get(normalise)
    if existant and existant in _USERS:
        # Meme nom : on rend la session existante plutot que d'en creer une
        # seconde, pour qu'un redemarrage de l'app retrouve son compte.
        user = _USERS[existant]
        if body.langue in LANGUAGES:
            user.langue = body.langue
        if body.profil.strip():
            user.profil = body.profil.strip()
        _sauver_comptes()
        return {"user_id": user.id, "nom": user.nom, "cle": user.cle, "reprise": True}

    user = DevUser(
        id=f"u{secrets.token_hex(4)}",
        nom=nom,
        cle=secrets.token_urlsafe(24),
        langue=body.langue if body.langue in LANGUAGES else "fr",
        profil=body.profil.strip(),
    )
    _USERS[user.id] = user
    _PAR_CLE[user.cle] = user.id
    _NOMS[normalise] = user.id
    _sauver_comptes()
    return {"user_id": user.id, "nom": user.nom, "cle": user.cle, "reprise": False}


@router.get("/peers")
def peers(request: Request) -> dict:
    user = _utilisateur(_cle_de(request))
    return {
        "moi": _public(user),
        "pairs": [_public(u) for u in _USERS.values() if u.id != user.id],
    }


@router.post("/calls", status_code=status.HTTP_201_CREATED)
async def create_call(body: CallIn, request: Request) -> dict:
    user = _utilisateur(_cle_de(request))
    cible = _USERS.get(body.destinataire)
    if cible is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Destinataire inconnu")
    if cible.id == user.id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Impossible de s'appeler soi-meme")
    for appel in _CALLS.values():
        if appel.statut in {"en_attente", "en_cours"} and {appel.appelant, appel.destinataire} & {user.id, cible.id}:
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Un appel est deja en cours")

    source = body.langue_source if body.langue_source in LANGUAGES else "fr"
    cible_langue = body.langue_cible if body.langue_cible in LANGUAGES else "en"
    call = DevCall(
        id=f"c{secrets.token_hex(5)}",
        room=build_room_name(),
        appelant=user.id,
        destinataire=cible.id,
        statut="en_attente",
        traduction=body.traduction,
        langue_source=source,
        langue_cible=cible_langue,
        cree_le=time.time(),
    )
    _CALLS[call.id] = call
    # L'agent demarre des la sonnerie : son prechauffage (25 s environ) se fait
    # pendant que le telephone sonne, au lieu de retarder la premiere phrase.
    _demarrer_agent(call.room, _plans_pour(user, cible))
    await _pousser(
        cible,
        {
            "type": "incoming_call",
            "appel": _appel_public(call),
        },
    )
    return {"appel": _appel_public(call), "livekit": _acces_livekit(user, call.room)}


@router.post("/calls/{call_id}/accept")
async def accept_call(call_id: str, request: Request) -> dict:
    call = _CALLS.get(call_id)
    if call is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appel inconnu")
    user = _utilisateur(_cle_de(request))
    if user.id != call.destinataire:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Ce n'est pas votre appel")
    if call.statut != "en_attente":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=f"Appel {call.statut}")

    call.statut = "en_cours"
    appelant = _USERS.get(call.appelant)
    if appelant:
        await _pousser(appelant, {"type": "call_accepted", "appel": _appel_public(call)})
    return {"appel": _appel_public(call), "livekit": _acces_livekit(user, call.room)}


@router.post("/calls/{call_id}/decline")
async def decline_call(call_id: str, request: Request) -> dict:
    call = _CALLS.get(call_id)
    if call is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appel inconnu")
    user = _utilisateur(_cle_de(request))
    if user.id not in {call.destinataire, call.appelant}:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Ce n'est pas votre appel")
    deja_fini = call.statut in {"termine", "refuse"}
    call.statut = "refuse"
    _arreter_agent(call.room)
    if not deja_fini:
        autre = _USERS.get(call.destinataire if user.id == call.appelant else call.appelant)
        if autre:
            await _pousser(autre, {"type": "call_declined", "appel": _appel_public(call)})
    return {"appel": _appel_public(call)}


@router.post("/calls/{call_id}/end")
async def end_call(call_id: str, request: Request) -> dict:
    call = _CALLS.get(call_id)
    if call is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appel inconnu")
    user = _utilisateur(_cle_de(request))
    if user.id not in {call.destinataire, call.appelant}:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Ce n'est pas votre appel")
    deja_fini = call.statut in {"termine", "refuse"}
    call.statut = "termine"
    _arreter_agent(call.room)
    if not deja_fini:
        autre = _USERS.get(call.destinataire if user.id == call.appelant else call.appelant)
        if autre:
            await _pousser(autre, {"type": "call_ended", "appel": _appel_public(call)})
    return {"appel": _appel_public(call)}


@router.websocket("/ws")
async def socket(websocket: WebSocket) -> None:
    """File d'evenements : presence, sonnerie, acceptation, fin d'appel."""
    cle = websocket.query_params.get("cle") or ""
    identifiant = _PAR_CLE.get(cle)
    if not identifiant or identifiant not in _USERS:
        await websocket.close(code=4401, reason="Session inconnue")
        return

    user = _USERS[identifiant]
    await websocket.accept()
    user.sockets.append(websocket)
    user.en_ligne = True
    await websocket.send_json({"type": "ready", "moi": _public(user)})
    await _pousser_presence()

    try:
        while True:
            message = await websocket.receive_text()
            if message.strip() in {"ping", '{"type":"ping"}'}:
                await websocket.send_json({"type": "pong"})
    except WebSocketDisconnect:
        pass
    finally:
        if websocket in user.sockets:
            user.sockets.remove(websocket)
        user.en_ligne = bool(user.sockets)
        await _pousser_presence()


@router.post("/voice-profile", status_code=status.HTTP_201_CREATED)
async def creer_profil_vocal(
    nom: str = Form(...),
    texte: str = Form(...),
    langue: str = Form("fr"),
    audio: UploadFile = File(...),
) -> dict:
    """Cree le profil vocal clone de l'utilisateur aupres du moteur de synthese.

    L'enregistrement d'inscription et sa transcription servent de reference : la
    voix obtenue est celle qui prononcera les traductions pendant les appels.
    L'audio n'est pas conserve par le backend, il repart directement au moteur.
    """
    if not settings.voicestudio_base_url.strip():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="VOICESTUDIO_BASE_URL non configuré",
        )
    contenu = await audio.read()
    if not contenu:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Audio vide")

    url = f"{settings.voicestudio_base_url.rstrip('/')}/profiles"
    fichiers = {"ref_audio": ("reference.wav", contenu, "audio/wav")}
    donnees = {
        "name": nom.strip() or "Allo",
        "ref_text": texte.strip(),
        "language": langue if langue in LANGUAGES else "fr",
        "kind": "clone",
    }
    entetes = {}
    if settings.voicestudio_api_key.strip():
        entetes["Authorization"] = f"Bearer {settings.voicestudio_api_key.strip()}"
    try:
        async with httpx.AsyncClient(timeout=180) as client:
            reponse = await client.post(url, data=donnees, files=fichiers, headers=entetes)
    except httpx.HTTPError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"moteur de synthèse injoignable : {exc}",
        ) from exc
    if reponse.status_code >= 400:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"moteur de synthèse : {reponse.text[:200]}",
        )

    profil = reponse.json()
    return {"profil": profil.get("id", ""), "langue": langue, "nom": donnees["name"]}
