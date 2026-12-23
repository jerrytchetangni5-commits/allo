"""Agent de traduction Allo (LiveKit Agents). Squelette de la phase 6."""

from __future__ import annotations

from .settings import settings

__all__ = ["main", "settings"]

__version__ = "0.1.0"


def main() -> None:
    """Point d'entree `uv run allo-agent` : verifie la configuration puis sort."""
    from .__main__ import run

    run(["check"])
