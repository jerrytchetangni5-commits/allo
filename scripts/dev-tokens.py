"""Fabrique des jetons LiveKit pour essayer un vrai appel en local.

Lit les cles depuis `agent/.env` (LIVEKIT_API_KEY / LIVEKIT_API_SECRET) et
n'ecrit aucun secret a l'ecran en dehors des jetons demandes, qui expirent.

    agent/.venv/Scripts/python.exe scripts/dev-tokens.py --room demo-salle \
        --identity moi --lan

    agent/.venv/Scripts/python.exe scripts/dev-tokens.py --room demo-salle \
        --identity appelant --identity moi --lan --dart-defines

`--lan` remplace 127.0.0.1 par l'IP locale de la machine, pour qu'un telephone
du meme Wi-Fi puisse joindre le serveur.
"""

from __future__ import annotations

import argparse
import datetime
import socket
import sys
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
ENV_AGENT = RACINE / "agent" / ".env"
sys.path.insert(0, str(RACINE / "agent" / "src"))

from livekit import api  # noqa: E402


def _cle_env(nom: str) -> str:
    """Valeur d'une cle dans agent/.env, ou chaine vide."""
    if not ENV_AGENT.exists():
        return ""
    for ligne in ENV_AGENT.read_text(encoding="utf-8").splitlines():
        ligne = ligne.strip()
        if not ligne or ligne.startswith("#") or "=" not in ligne:
            continue
        cle, _, valeur = ligne.partition("=")
        if cle.strip() == nom:
            return valeur.strip().strip('"').strip("'")
    return ""


def _ip_locale() -> str:
    """IP de la machine sur le reseau local (pas 127.0.0.1)."""
    sonde = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        # Aucun paquet n'est envoye : connect() choisit seulement la route.
        sonde.connect(("192.0.2.1", 9))
        return sonde.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        sonde.close()


def _jeton(cle: str, secret: str, salle: str, identite: str, nom: str, ttl: int) -> str:
    grants = api.VideoGrants(
        room_join=True, room=salle, can_publish=True, can_subscribe=True
    )
    return (
        api.AccessToken(cle, secret)
        .with_identity(identite)
        .with_name(nom or identite)
        .with_grants(grants)
        .with_ttl(datetime.timedelta(seconds=ttl))
        .to_jwt()
    )


def main(argv: list[str]) -> int:
    analyseur = argparse.ArgumentParser(description=__doc__)
    analyseur.add_argument("--room", required=True, help="nom de la salle")
    analyseur.add_argument(
        "--identity",
        action="append",
        required=True,
        help="identite d'un participant (repetable)",
    )
    analyseur.add_argument("--name", default="", help="nom affiche (defaut : identite)")
    analyseur.add_argument(
        "--ttl",
        type=int,
        default=6 * 3600,
        help="duree de validite du jeton, en secondes (6 h par defaut)",
    )
    analyseur.add_argument(
        "--url",
        default="",
        help="URL du serveur (defaut : LIVEKIT_URL de agent/.env)",
    )
    analyseur.add_argument(
        "--lan",
        action="store_true",
        help="remplace 127.0.0.1 par l'IP locale (telephone sur le meme Wi-Fi)",
    )
    analyseur.add_argument(
        "--dart-defines",
        action="store_true",
        help="affiche les --dart-define prets a coller pour flutter run",
    )
    args = analyseur.parse_args(argv)

    cle = _cle_env("LIVEKIT_API_KEY")
    secret = _cle_env("LIVEKIT_API_SECRET")
    if not cle or not secret:
        print("LIVEKIT_API_KEY / LIVEKIT_API_SECRET absents de agent/.env")
        return 1

    url = args.url or _cle_env("LIVEKIT_URL") or "ws://127.0.0.1:7880"
    if args.lan and "127.0.0.1" in url:
        url = url.replace("127.0.0.1", _ip_locale())
    if args.lan and "localhost" in url:
        url = url.replace("localhost", _ip_locale())

    print(f"salle : {args.room}")
    print(f"url   : {url}")
    jetons: dict[str, str] = {}
    for identite in args.identity:
        jeton = _jeton(cle, secret, args.room, identite, args.name, args.ttl)
        jetons[identite] = jeton
        print(f"\n[{identite}]")
        print(jeton)

    if args.dart_defines:
        for identite, jeton in jetons.items():
            print(f"\npour flutter run ({identite}) :")
            print(
                f'  --dart-define=ALLO_LIVEKIT_URL={url}'
                f' --dart-define=ALLO_LIVEKIT_TOKEN={jeton}'
                f' --dart-define=ALLO_ROOM={args.room}'
            )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
