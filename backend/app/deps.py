from typing import Annotated, Any

from fastapi import Depends, Header, HTTPException, status
from supabase import Client

from app.services.supabase_client import get_supabase


def _bearer_token(authorization: str | None) -> str:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Jeton d'authentification manquant")
    token = authorization.split(" ", 1)[1].strip()
    if not token:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Jeton d'authentification manquant")
    return token


async def get_current_user(
    authorization: Annotated[str | None, Header()] = None,
    supabase: Annotated[Client, Depends(get_supabase)] = None,
) -> dict[str, Any]:
    token = _bearer_token(authorization)
    try:
        response = supabase.auth.get_user(token)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Jeton invalide") from exc

    user = getattr(response, "user", None)
    if user is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Jeton invalide")

    # supabase-py returns a User model; normalize to dict-like access.
    user_id = getattr(user, "id", None) or (user.get("id") if isinstance(user, dict) else None)
    if not user_id:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Jeton invalide")
    return {"id": str(user_id), "raw": user}


CurrentUser = Annotated[dict[str, Any], Depends(get_current_user)]
SupabaseDep = Annotated[Client, Depends(get_supabase)]
