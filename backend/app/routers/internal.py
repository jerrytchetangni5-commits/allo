import logging
import math
from datetime import date, datetime, timezone
from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.config import settings
from app.deps import SupabaseDep
from app.internal_auth import require_internal_signature
from app.services.security import VOICE_MESSAGE_STATUSES, ensure_uuid

logger = logging.getLogger("allo_backend.internal")

# Une seule alerte par processus : le repli est appele a chaque segment traduit.
_QUOTA_RPC_WARNED = False

router = APIRouter(prefix="/internal", tags=["internal"], dependencies=[Depends(require_internal_signature)])

TranslationUnavailableReason = Literal["not_requested", "same_language", "voice_missing", "quota_exhausted"]
TRANSLATION_REASONS = {"not_requested", "same_language", "voice_missing", "quota_exhausted"}
SUPPORTED_LANGUAGES = {"fr", "en", "es"}
CALL_FULL_COLUMNS = (
    "id,caller_id,receiver_id,statut,translation_requested,translation_enabled,"
    "translation_unavailable_reason,caller_language,callee_language"
)
CALL_BASE_COLUMNS = "id,caller_id,receiver_id,statut"


class MissionOut(BaseModel):
    call_id: str
    translation_enabled: bool
    reason: TranslationUnavailableReason | None = None
    source_language: str
    target_language: str
    voice: str = ""
    remaining_seconds: float = 0.0


class RoomParticipantOut(BaseModel):
    """Un locuteur de la salle, tel que le worker doit le traiter."""

    identity: str
    language: str
    target_language: str
    voice: str


class RoomMissionOut(BaseModel):
    """Ordre de mission resolu a partir du nom de salle.

    Permet a un worker LiveKit auto-dispatche (qui ne connait que le nom de la salle)
    de retrouver l'appel, la decision de traduction et les profils vocaux sans qu'on
    ait a lui passer un `call_id` en ligne de commande.
    """

    call_id: str
    room_name: str
    translation_enabled: bool
    reason: TranslationUnavailableReason | None = None
    participants: list[RoomParticipantOut] = Field(default_factory=list)
    remaining_seconds: float = 0.0


class UsageIn(BaseModel):
    call_id: str
    translated_seconds: int = Field(gt=0)


class VoiceMessageUpdate(BaseModel):
    statut: Literal["en_attente", "en_traitement", "termine", "erreur"]
    transcription: str | None = None
    traduction: str | None = None
    audio_original_url: str | None = None
    audio_traduit_url: str | None = None
    langue_originale: str | None = Field(default=None, max_length=10)
    langue_destination: str | None = Field(default=None, max_length=10)


def _period_start() -> date:
    now = datetime.now(timezone.utc)
    return date(now.year, now.month, 1)


def _get_call(supabase, call_id: str) -> dict:
    for columns in (CALL_FULL_COLUMNS, CALL_BASE_COLUMNS):
        try:
            res = (
                supabase.table("calls")
                .select(columns)
                .eq("id", call_id)
                .limit(1)
                .execute()
            )
        except Exception:
            continue
        if res.data:
            return res.data[0]
    raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Appel introuvable")


def _language(value: Any, fallback: str) -> str:
    language = str(value or "").strip()
    return language if language in SUPPORTED_LANGUAGES else fallback


def _stored_reason(value: Any) -> str | None:
    reason = str(value or "").strip()
    return reason if reason in TRANSLATION_REASONS else None


def _find_usage_row(supabase, *, user_id: str, call_id: str, period: str) -> dict | None:
    res = (
        supabase.table("translation_usage")
        .select("id,seconds")
        .eq("user_id", user_id)
        .eq("call_id", call_id)
        .eq("period", period)
        .limit(1)
        .execute()
    )
    return res.data[0] if res.data else None


def _increment_usage(supabase, payload: dict) -> None:
    user_id = str(payload["user_id"])
    call_id = str(payload["call_id"])
    period = str(payload["period"])
    row = _find_usage_row(supabase, user_id=user_id, call_id=call_id, period=period)
    if row:
        total = int(row.get("seconds") or 0) + int(payload["seconds"])
        supabase.table("translation_usage").update({"seconds": total}).eq("id", row["id"]).execute()
        return
    try:
        supabase.table("translation_usage").insert(payload).execute()
    except Exception:
        row = _find_usage_row(supabase, user_id=user_id, call_id=call_id, period=period)
        if not row:
            raise
        total = int(row.get("seconds") or 0) + int(payload["seconds"])
        supabase.table("translation_usage").update({"seconds": total}).eq("id", row["id"]).execute()


def _consume_quota(supabase, *, user_id: str, call_id: str, seconds: int, monthly_limit: int) -> None:
    payload = {
        "user_id": user_id,
        "call_id": call_id,
        "seconds": seconds,
        "period": _period_start().isoformat(),
    }
    if monthly_limit > 0:
        try:
            supabase.rpc(
                "consume_translation_quota",
                {
                    "user_id": user_id,
                    "call_id": call_id,
                    "seconds": seconds,
                    "monthly_limit": monthly_limit,
                },
            ).execute()
            return
        except Exception as exc:  # noqa: BLE001
            # La RPC s'appuie sur `unique (user_id, call_id)` dans translation_usage.
            # Si backend/supabase/06_relais_quota_atomique.sql n'a pas ete applique,
            # Postgres repond 42P10 a chaque segment : on le dit clairement une fois
            # au lieu de masquer la panne derriere un repli non atomique.
            global _QUOTA_RPC_WARNED
            if not _QUOTA_RPC_WARNED:
                _QUOTA_RPC_WARNED = True
                logger.warning(
                    "consume_translation_quota indisponible (%s) : le quota n'est PAS "
                    "consomme de facon atomique. Appliquer "
                    "backend/supabase/06_relais_quota_atomique.sql.",
                    exc,
                )
    _increment_usage(supabase, payload)


def _get_profile(supabase, user_id: str) -> dict | None:
    res = supabase.table("profiles").select("id,langue").eq("id", user_id).limit(1).execute()
    return res.data[0] if res.data else None


def _get_voice_profile(supabase, user_id: str) -> dict | None:
    res = (
        supabase.table("voice_profiles")
        .select("user_id,voicestudio_profile_id,langue,consentement")
        .eq("user_id", user_id)
        .limit(1)
        .execute()
    )
    return res.data[0] if res.data else None


def _used_seconds(supabase, user_id: str) -> int:
    try:
        res = (
            supabase.table("translation_usage")
            .select("seconds")
            .eq("user_id", user_id)
            .eq("period", _period_start().isoformat())
            .execute()
        )
    except Exception:
        return 0
    total = 0
    for row in res.data or []:
        try:
            total += int(row.get("seconds") or 0)
        except (TypeError, ValueError):
            continue
    return total


def _remaining_seconds(supabase, user_id: str, quota_limit: int) -> float:
    if quota_limit <= 0:
        return 0.0
    return float(max(0, quota_limit - _used_seconds(supabase, user_id)))


@router.get("/calls/{call_id}/mission", response_model=MissionOut)
def get_mission(call_id: str, supabase: SupabaseDep) -> MissionOut:
    call_id = ensure_uuid(call_id, "call_id")
    call = _get_call(supabase, call_id)
    caller_id = call.get("caller_id")
    receiver_id = call.get("receiver_id")

    # Manque d'info structurelle -> refuser prudemment.
    if not caller_id or not receiver_id:
        return MissionOut(
            call_id=call_id,
            translation_enabled=False,
            reason="voice_missing",
            source_language="fr",
            target_language="fr",
            voice="",
            remaining_seconds=0.0,
        )

    caller = _get_profile(supabase, caller_id) or {}
    callee = _get_profile(supabase, receiver_id) or {}
    source_language = _language(call.get("caller_language"), _language(caller.get("langue"), "fr"))
    target_language = _language(call.get("callee_language"), _language(callee.get("langue"), "fr"))

    quota_limit = settings.monthly_translation_quota_seconds
    remaining = _remaining_seconds(supabase, caller_id, quota_limit) if quota_limit > 0 else float("inf")

    def refuse(reason: TranslationUnavailableReason, voice: str = "") -> MissionOut:
        return MissionOut(
            call_id=call_id,
            translation_enabled=False,
            reason=reason,
            source_language=source_language,
            target_language=target_language,
            voice=voice,
            remaining_seconds=max(0.0, remaining) if remaining != float("inf") else 0.0,
        )

    if call.get("translation_requested") is False:
        return refuse("not_requested")

    stored_reason = _stored_reason(call.get("translation_unavailable_reason"))
    if call.get("translation_enabled") is False:
        return refuse(stored_reason or "not_requested")

    if stored_reason in TRANSLATION_REASONS and call.get("translation_enabled") is not True:
        return refuse(stored_reason)

    if source_language == target_language:
        return refuse("same_language")

    caller_voice = _get_voice_profile(supabase, caller_id)
    callee_voice = _get_voice_profile(supabase, receiver_id)
    # Pour traduire la voix de l'appelant vers la langue du destinataire, on a besoin du profil
    # vocal de l'appelant (clonage de SA voix) et du consentement.
    if not caller_voice or not caller_voice.get("consentement") or not caller_voice.get("voicestudio_profile_id"):
        return refuse("voice_missing")
    # Le destinataire doit aussi avoir un profil prêt pour le sens inverse (2 workers).
    if not callee_voice or not callee_voice.get("consentement") or not callee_voice.get("voicestudio_profile_id"):
        return refuse("voice_missing")

    if quota_limit > 0 and remaining <= 0:
        return refuse("quota_exhausted", voice=str(caller_voice.get("voicestudio_profile_id") or ""))

    return MissionOut(
        call_id=call_id,
        translation_enabled=True,
        reason=None,
        source_language=source_language,
        target_language=target_language,
        voice=str(caller_voice["voicestudio_profile_id"]),
        remaining_seconds=remaining if remaining != float("inf") else 999999.0,
    )


# Declare AVANT `/calls/{call_id}/...` pour rester lisible, meme si le nombre de
# segments les distingue deja.
@router.get("/calls/by-room/{room_name}/mission", response_model=RoomMissionOut)
def get_room_mission(room_name: str, supabase: SupabaseDep) -> RoomMissionOut:
    """Ordre de mission d'un appel, designe par le nom de sa salle LiveKit."""
    name = (room_name or "").strip()
    if not name or len(name) > 128:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="room_name invalide")

    res = (
        supabase.table("calls")
        .select("id")
        .eq("room_name", name)
        .order("created_at", desc=True)
        .limit(1)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Salle inconnue")

    call_id = str(res.data[0]["id"])
    # Reutilise la decision metier unique : consentement, quota, langues.
    mission = get_mission(call_id, supabase)

    call = _get_call(supabase, call_id)
    participants: list[RoomParticipantOut] = []
    if mission.translation_enabled:
        for locuteur, auditeur in (
            (call.get("caller_id"), call.get("receiver_id")),
            (call.get("receiver_id"), call.get("caller_id")),
        ):
            if not locuteur:
                continue
            voix = _get_voice_profile(supabase, str(locuteur)) or {}
            profile = _get_profile(supabase, str(auditeur)) if auditeur else None
            langue_locuteur = _language(
                (_get_profile(supabase, str(locuteur)) or {}).get("langue"), mission.source_language
            )
            langue_auditeur = _language(
                (profile or {}).get("langue"), mission.target_language
            )
            participants.append(
                RoomParticipantOut(
                    identity=str(locuteur),
                    language=langue_locuteur,
                    target_language=langue_auditeur,
                    voice=str(voix.get("voicestudio_profile_id") or mission.voice),
                )
            )

    return RoomMissionOut(
        call_id=call_id,
        room_name=name,
        translation_enabled=mission.translation_enabled,
        reason=mission.reason,
        participants=participants,
        remaining_seconds=mission.remaining_seconds,
    )


@router.post("/calls/{call_id}/usage", status_code=status.HTTP_204_NO_CONTENT)
def report_usage(call_id: str, body: UsageIn, supabase: SupabaseDep) -> None:
    call_id = ensure_uuid(call_id, "call_id")
    if body.call_id != call_id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="call_id incohérent")
    call = _get_call(supabase, call_id)
    caller_id = call.get("caller_id")
    if not caller_id:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="Appel sans appelant")

    seconds = max(1, int(math.ceil(body.translated_seconds)))
    try:
        _consume_quota(
            supabase,
            user_id=caller_id,
            call_id=call_id,
            seconds=seconds,
            monthly_limit=settings.monthly_translation_quota_seconds,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Stockage du quota indisponible",
        ) from exc
    return None


def _get_voice_message(supabase, voice_message_id: str) -> dict:
    res = (
        supabase.table("voice_messages")
        .select("id,message_id,statut")
        .eq("id", voice_message_id)
        .limit(1)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Note vocale introuvable")
    return res.data[0]


@router.patch("/voice-messages/{voice_message_id}")
def update_voice_message(
    voice_message_id: str,
    body: VoiceMessageUpdate,
    supabase: SupabaseDep,
) -> dict:
    voice_message_id = ensure_uuid(voice_message_id, "voice_message_id")
    _get_voice_message(supabase, voice_message_id)
    if body.statut not in VOICE_MESSAGE_STATUSES:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Statut invalide")

    payload = body.model_dump(exclude_unset=True)
    res = (
        supabase.table("voice_messages")
        .update(payload)
        .eq("id", voice_message_id)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Mise à jour impossible")
    return {"voice_message": res.data[0]}
