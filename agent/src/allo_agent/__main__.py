"""Point d'entree `python -m allo_agent`.

    python -m allo_agent check     # verifie que la configuration est complete
    python -m allo_agent dev       # phase 6 : worker LiveKit (non implemente)

Le pipeline audio (transcription, traduction, synthese, publication) arrive en
phase 6. Tant qu'il n'existe pas, `dev` echoue proprement plutot que de laisser
croire que l'agent fonctionne.
"""

from __future__ import annotations

import sys

from .settings import settings


def check() -> int:
    missing = settings.missing()
    print(f"allo-agent {__import__('allo_agent').__version__}")
    print(f"livekit  : {settings.livekit_url}")
    print(f"api      : {settings.api_base_url}")
    print(f"voice    : {settings.voicestudio_url}")
    print(f"gemini   : {settings.gemini_model or '(non configure)'}")
    if missing:
        print("cles manquantes : " + ", ".join(missing))
        return 1
    print("configuration complete")
    return 0


def run(argv: list[str]) -> int:
    command = argv[0] if argv else "check"
    if command == "check":
        return check()
    if command == "dev":
        print("phase 6 non implementee : le worker LiveKit n'existe pas encore.")
        return 2
    print(f"commande inconnue : {command} (attendu : check, dev)")
    return 2


if __name__ == "__main__":
    sys.exit(run(sys.argv[1:]))
