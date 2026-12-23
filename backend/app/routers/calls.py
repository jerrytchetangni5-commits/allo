from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, HTTPException, status
from pydantic import BaseModel, Field

from app.config import settings
from app.deps import CurrentUser, SupabaseDep
from app.services.livekit_tokens import build_room_name, issue_access_token
from app.services.security import (
    ensure_accepted_contact,
    ensure_call_participant,
    ensure_no_active_call,
    ensure_uuid,
)

router = APIRouter(prefix="/calls", tags=["calls"])

# Valeurs EXACTES du CHECK SQL (01_schema.sql)
CALL_STATUSES = {"en_attente", "en_cours", "termine", "manque", "refuse"}


class CallCreate(BaseModel):
    receiver_id: str = Field(min_length=1)
    # Champs acceptés pour compat agent/UX; non persistés (voir backend/DEMANDES_M3.md).
    translation_requested: bool = False
    source_language: str | None = None
    target_language: str | None = None


class CallStatusUpdate(BaseModel):
    statut: Literal["en_attente", "en_cours", "termine", "manque", "refuse"]


def _room_name(existing: str | None) -> str:
    name = (existing or "").strip()
    return name if name else build_room_name()


def _call_public(row: dict) -> dict:
    return {
        "id": row["id"],
        "caller_id": row.get("caller_id"),
        "receiver_id": row.get("receiver_id"),
        "room_name": row.get("room_name"),
        "statut": row.get("statut"),
        "date_debut": row.get("date_debut"),
        "date_fin": row.get("date_fin"),
        "duree": row.get("duree"),
        "created_at": row.get("created_at"),
        # Décision de traduction figée à la création / transition de l'appel :
        # l'historique mobile s'en sert pour afficher « Appel traduit ».
        "translation_requested": row.get("translation_requested"),
        "translation_enabled": row.get("translation_enabled"),
        "translation_unavailable_reason": row.get("translation_unavailable_reason"),
        "caller_language": row.get("caller_language"),
        "callee_language": row.get("callee_language"),
        "end_reason": row.get("end_reason"),
    }


def _profile_language(row: dict | None) -> str:
    language = str((row or {}).get("langue") or "").strip()
    return language if language in {"fr", "en", "es"} else "fr"


def _parse_dt(value) -> datetime | None:
    if value is None:
        return None
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    if isinstance(value, str):
        try:
            return datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError:
            return None
    return None


@router.post("", status_code=status.HTTP_201_CREATED)
def create_call(body: CallCreate, user: CurrentUser, supabase: SupabaseDep) -> dict:
    receiver_id = ensure_uuid(body.receiver_id, "receiver_id")
    caller_id = user["id"]
    if receiver_id == caller_id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Impossible de s'appeler soi-même")

    ensure_accepted_contact(supabase, caller_id, receiver_id)
    ensure_no_active_call(supabase, caller_id)
    ensure_no_active_call(supabase, receiver_id)

    receiver = supabase.table("profiles").select("id,langue").eq("id", receiver_id).limit(1).execute()
    if not receiver.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Destinataire introuvable")

    caller = supabase.table("profiles").select("id,langue").eq("id", caller_id).limit(1).execute()
    room_name = build_room_name()
    base_payload = {
        "caller_id": caller_id,
        "receiver_id": receiver_id,
        "room_name": room_name,
        "statut": "en_attente",
    }
    decision_payload = {
        "translation_requested": body.translation_requested,
        "translation_enabled": body.translation_requested,
        "translation_unavailable_reason": None if body.translation_requested else "not_requested",
        "caller_language": _profile_language(caller.data[0] if caller.data else None),
        "callee_language": _profile_language(receiver.data[0]),
    }
    try:
        res = supabase.table("calls").insert({**base_payload, **decision_payload}).execute()
    except Exception:
        res = supabase.table("calls").insert(base_payload).execute()
    if not res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Création de l'appel impossible")
    call = res.data[0]

    token = issue_access_token(room_name=room_name, identity=caller_id, name=caller_id)
    return {"call": _call_public(call), "livekit": {"url": settings.livekit_url, "token": token, "room_name": room_name}}


@router.get("")
def list_calls(user: CurrentUser, supabase: SupabaseDep, limit: int = 50) -> dict:
    limit = max(1, min(limit, 100))
    # Deux requêtes simples (caller/receiver) puis fusion côté API pour éviter l'OR complexe.
    as_caller = (
        supabase.table("calls").select("*").eq("caller_id", user["id"]).order("created_at", desc=True).limit(limit).execute()
    ).data or []
    as_receiver = (
        supabase.table("calls").select("*").eq("receiver_id", user["id"]).order("created_at", desc=True).limit(limit).execute()
    ).data or []
    seen: set[str] = set()
    merged = []
    for row in sorted(as_caller + as_receiver, key=lambda r: r.get("created_at") or "", reverse=True):
        if row["id"] in seen:
            continue
        seen.add(row["id"])
        merged.append(_call_public(row))
        if len(merged) >= limit:
            break
    return {"items": merged}


@router.get("/{call_id}")
def get_call(call_id: str, user: CurrentUser, supabase: SupabaseDep) -> dict:
    call_id = ensure_uuid(call_id, "call_id")
    call = ensure_call_participant(supabase, call_id, user["id"])
    return {"call": _call_public(call)}


@router.post("/{call_id}/accept")
def accept_call(call_id: str, user: CurrentUser, supabase: SupabaseDep) -> dict:
    call_id = ensure_uuid(call_id, "call_id")
    call = ensure_call_participant(supabase, call_id, user["id"])
    if call.get("receiver_id") != user["id"]:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Seul le destinataire peut accepter l'appel")
    if call.get("statut") != "en_attente":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="L'appel n'est plus en attente")

    room_name = _room_name(call.get("room_name"))
    now = datetime.now(timezone.utc).isoformat()
    res = (
        supabase.table("calls")
        .update({"statut": "en_cours", "room_name": room_name, "date_debut": now})
        .eq("id", call_id)
        .eq("statut", "en_attente")
        .execute()
    )
    updated = res.data[0] if res.data else ensure_call_participant(supabase, call_id, user["id"])
    if updated.get("statut") != "en_cours":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Transition d'état refusée")

    token = issue_access_token(room_name=room_name, identity=user["id"], name=user["id"])
    return {"call": _call_public(updated), "livekit": {"url": settings.livekit_url, "token": token, "room_name": room_name}}


@router.post("/{call_id}/token")
def refresh_call_token(call_id: str, user: CurrentUser, supabase: SupabaseDep) -> dict:
    call_id = ensure_uuid(call_id, "call_id")
    call = ensure_call_participant(supabase, call_id, user["id"])
    if call.get("statut") not in {"en_attente", "en_cours"}:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="L'appel n'est plus actif")
    room_name = _room_name(call.get("room_name"))
    token = issue_access_token(room_name=room_name, identity=user["id"], name=user["id"])
    return {"call": _call_public(call), "livekit": {"url": settings.livekit_url, "token": token, "room_name": room_name}}


@router.patch("/{call_id}/status")
def update_call_status(call_id: str, body: CallStatusUpdate, user: CurrentUser, supabase: SupabaseDep) -> dict:
    call_id = ensure_uuid(call_id, "call_id")
    call = ensure_call_participant(supabase, call_id, user["id"])
    new_status = body.statut
    if new_status not in CALL_STATUSES:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Statut invalide")

    current = call.get("statut")
    if new_status == current:
        return {"call": _call_public(call)}

    allowed: dict[str, set[str]] = {
        "en_attente": {"en_cours", "refuse", "manque"},
        "en_cours": {"termine", "manque"},
        "termine": set(),
        "manque": set(),
        "refuse": set(),
    }
    if new_status not in allowed.get(current, set()):
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=f"Transition {current} -> {new_status} refusée")

    if current == "en_attente" and new_status in {"refuse", "manque"}:
        # L'un des deux participants peut clore une sonnerie (refus côté destinataire, annulation côté appelant).
        if user["id"] not in (call.get("caller_id"), call.get("receiver_id")):
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Accès refusé")

    payload: dict = {"statut": new_status}
    now = datetime.now(timezone.utc).isoformat()
    if new_status == "en_cours":
        payload["date_debut"] = now
        payload["room_name"] = _room_name(call.get("room_name"))
    if new_status in {"termine", "manque", "refuse"}:
        payload["date_fin"] = now
        debut = _parse_dt(call.get("date_debut"))
        if new_status == "termine" and debut:
            payload["duree"] = max(0, int((datetime.now(timezone.utc) - debut).total_seconds()))

    res = supabase.table("calls").update(payload).eq("id", call_id).execute()
    if not res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Mise à jour de l'appel impossible")
    return {"call": _call_public(res.data[0])}
