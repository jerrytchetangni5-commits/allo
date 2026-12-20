"""Schémas des appels."""

from datetime import datetime
from typing import Literal, Self
from uuid import UUID

from pydantic import BaseModel

from app.models import Call
from app.models.enums import CallStatus, TranslationUnavailableReason
from app.schemas.social import UserSummary


class CallCreate(BaseModel):
    callee_id: UUID
    # False = appel en voix originale (aucune traduction, pas de contrôle de capacité)
    translation: bool = True


class CallOut(BaseModel):
    id: UUID
    status: CallStatus
    direction: Literal["outgoing", "incoming"]
    translation_enabled: bool
    caller: UserSummary
    callee: UserSummary
    caller_language: str
    callee_language: str
    created_at: datetime
    answered_at: datetime | None
    ended_at: datetime | None
    end_reason: str | None
    duration_seconds: int | None

    @classmethod
    def from_call(cls, call: Call, viewer_id: UUID) -> Self:
        return cls(
            id=call.id,
            status=call.status,
            direction="outgoing" if call.caller_id == viewer_id else "incoming",
            translation_enabled=call.translation_enabled,
            caller=UserSummary.model_validate(call.caller),
            callee=UserSummary.model_validate(call.callee),
            caller_language=call.caller_language,
            callee_language=call.callee_language,
            created_at=call.created_at,
            answered_at=call.answered_at,
            ended_at=call.ended_at,
            end_reason=call.end_reason,
            duration_seconds=call.duration_seconds,
        )


class LiveKitCredentials(BaseModel):
    url: str
    room: str
    token: str
    expires_at: datetime


class CallSessionOut(BaseModel):
    """Appel + identifiants pour rejoindre la salle LiveKit."""

    call: CallOut
    livekit: LiveKitCredentials
    translation_unavailable_reason: TranslationUnavailableReason | None = None
