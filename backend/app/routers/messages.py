from typing import Any

from fastapi import APIRouter, HTTPException, Query, status
from pydantic import BaseModel, Field

from app.deps import CurrentUser, SupabaseDep
from app.services.security import ensure_member, ensure_uuid

router = APIRouter(prefix="/conversations", tags=["messages"])

VOICE_MESSAGE_STATUSES = {"en_attente", "en_traitement", "termine", "erreur"}


class VoiceMessageCreate(BaseModel):
    message_id: str = Field(min_length=1)
    audio_original_url: str | None = None
    langue_originale: str | None = Field(default=None, max_length=10)
    langue_destination: str | None = Field(default=None, max_length=10)


def _message_row(row: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": row["id"],
        "conversation_id": row.get("conversation_id"),
        "sender_id": row.get("sender_id"),
        "contenu": row.get("contenu"),
        "langue_originale": row.get("langue_originale"),
        "created_at": row.get("created_at"),
    }


@router.get("/{conversation_id}/messages")
def list_messages(
    conversation_id: str,
    user: CurrentUser,
    supabase: SupabaseDep,
    limit: int = Query(default=50, ge=1, le=100),
    before: str | None = Query(default=None, description="ISO timestamp pour pagination (created_at < before)"),
) -> dict:
    conversation_id = ensure_uuid(conversation_id, "conversation_id")
    ensure_member(supabase, conversation_id, user["id"])

    q = (
        supabase.table("messages")
        .select("id,conversation_id,sender_id,contenu,langue_originale,created_at")
        .eq("conversation_id", conversation_id)
        .order("created_at", desc=True)
        .limit(limit)
    )
    if before:
        q = q.lt("created_at", before)
    res = q.execute()
    items = [_message_row(r) for r in (res.data or [])]
    return {"items": items, "next_before": items[-1]["created_at"] if len(items) == limit else None}


@router.get("/{conversation_id}/messages/{message_id}/voice")
def get_voice_message(conversation_id: str, message_id: str, user: CurrentUser, supabase: SupabaseDep) -> dict:
    conversation_id = ensure_uuid(conversation_id, "conversation_id")
    message_id = ensure_uuid(message_id, "message_id")
    ensure_member(supabase, conversation_id, user["id"])

    msg = (
        supabase.table("messages")
        .select("id,conversation_id")
        .eq("id", message_id)
        .eq("conversation_id", conversation_id)
        .limit(1)
        .execute()
    )
    if not msg.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Message introuvable")

    vm = (
        supabase.table("voice_messages")
        .select("id,message_id,audio_original_url,audio_traduit_url,transcription,traduction,langue_originale,langue_destination,statut,created_at")
        .eq("message_id", message_id)
        .limit(1)
        .execute()
    )
    if not vm.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Aucune note vocale pour ce message")
    return {"voice_message": vm.data[0]}


@router.post("/{conversation_id}/voice-messages", status_code=status.HTTP_201_CREATED)
def create_voice_message(
    conversation_id: str,
    body: VoiceMessageCreate,
    user: CurrentUser,
    supabase: SupabaseDep,
) -> dict:
    """Crée une ligne voice_messages en statut en_attente (utilisé par le pipeline/worker)."""
    conversation_id = ensure_uuid(conversation_id, "conversation_id")
    message_id = ensure_uuid(body.message_id, "message_id")
    ensure_member(supabase, conversation_id, user["id"])

    msg = (
        supabase.table("messages")
        .select("id,conversation_id,sender_id")
        .eq("id", message_id)
        .eq("conversation_id", conversation_id)
        .limit(1)
        .execute()
    )
    if not msg.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Message introuvable")
    message = msg.data[0]
    if message.get("sender_id") != user["id"]:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Seul l'expéditeur peut créer la note vocale")

    payload = {
        "message_id": message_id,
        "audio_original_url": body.audio_original_url,
        "langue_originale": body.langue_originale,
        "langue_destination": body.langue_destination,
        "statut": "en_attente",
    }
    try:
        res = supabase.table("voice_messages").insert(payload).execute()
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Note vocale déjà existante ou données invalides") from exc

    if not res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Création impossible")
    return {"voice_message": res.data[0]}
