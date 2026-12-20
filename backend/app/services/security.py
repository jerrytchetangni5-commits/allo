import re
from uuid import UUID

from fastapi import HTTPException, status

UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$"
)


def ensure_uuid(value: str, name: str = "id") -> str:
    if not UUID_RE.match(value or ""):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=f"{name} invalide")
    # normalize
    return str(UUID(value))


def ensure_member(supabase, conversation_id: str, user_id: str) -> None:
    res = (
        supabase.table("conversation_members")
        .select("id")
        .eq("conversation_id", conversation_id)
        .eq("user_id", user_id)
        .limit(1)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Accès refusé à cette conversation")


def ensure_call_participant(supabase, call_id: str, user_id: str) -> dict:
    res = (
        supabase.table("calls")
        .select("id,caller_id,receiver_id,room_name,statut,caller_id,receiver_id")
        .eq("id", call_id)
        .limit(1)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appel introuvable")
    call = res.data[0]
    if user_id not in (call.get("caller_id"), call.get("receiver_id")):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Accès refusé à cet appel")
    return call
