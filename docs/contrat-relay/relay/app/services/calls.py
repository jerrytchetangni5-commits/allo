"""Orchestration des appels : création, réponse, refus, fin, jeton de reconnexion, historique."""

from collections.abc import Sequence
from dataclasses import dataclass
from datetime import datetime, timedelta
from uuid import UUID

from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.errors import (
    AppError,
    ConflictError,
    ForbiddenError,
    NotFoundError,
    ServiceUnavailableError,
    UnprocessableError,
)
from app.models import Call, CallStatus, Profile, TranslationUnavailableReason
from app.repositories import audit as audit_repo
from app.repositories import calls as calls_repo
from app.repositories import contacts as contacts_repo
from app.repositories import profiles as profiles_repo
from app.repositories import usage as usage_repo
from app.repositories import voices as voices_repo
from app.services import livekit as livekit_service
from app.services.livekit import LiveKitSession


@dataclass(frozen=True, slots=True)
class CallSession:
    call: Call
    livekit: LiveKitSession
    translation_unavailable_reason: TranslationUnavailableReason | None = None


async def _commit_then_raise(session: AsyncSession, error: AppError) -> None:
    """Conserve les effets de bord déjà appliqués (ex. expiration d'appels oubliés) puis échoue."""
    await session.commit()
    raise error


async def _expire_stale(session: AsyncSession, settings: Settings) -> None:
    await calls_repo.expire_stale(
        session,
        ring_timeout=timedelta(seconds=settings.ring_timeout_seconds),
        max_duration=timedelta(seconds=settings.max_call_duration_seconds),
    )


async def _load_call(session: AsyncSession, call_id: UUID) -> Call:
    call = await calls_repo.get_call(session, call_id)
    if call is None:  # supprimé entre-temps (suppression de compte)
        raise NotFoundError("Appel introuvable.", code="call_not_found")
    return call


async def _get_participant_call(session: AsyncSession, call_id: UUID, user_id: UUID) -> Call:
    call = await calls_repo.get_call(session, call_id)
    if call is None or user_id not in (call.caller_id, call.callee_id):
        raise NotFoundError("Appel introuvable.", code="call_not_found")
    return call


def _session_for(settings: Settings, call: Call, user: Profile) -> LiveKitSession:
    return livekit_service.issue_participant_token(
        settings,
        call_id=call.id,
        user_id=user.id,
        display_name=user.display_name,
        language_code=user.language_code,
    )


async def _translation_unavailable_reason(
    session: AsyncSession,
    settings: Settings,
    caller: Profile,
    callee: Profile,
    translation_requested: bool,
) -> TranslationUnavailableReason | None:
    if not translation_requested:
        return TranslationUnavailableReason.NOT_REQUESTED
    if caller.language_code == callee.language_code:
        return TranslationUnavailableReason.SAME_LANGUAGE
    with_voice = await voices_repo.active_user_ids(session, [caller.id, callee.id])
    if {caller.id, callee.id} - with_voice:
        return TranslationUnavailableReason.VOICE_MISSING
    quota = settings.monthly_translation_quota_seconds
    for user in (caller, callee):
        if quota <= 0 or await usage_repo.used_seconds(session, user.id) >= quota:
            return TranslationUnavailableReason.QUOTA_EXHAUSTED
    return None


async def start_call(
    session: AsyncSession,
    settings: Settings,
    *,
    caller: Profile,
    callee_id: UUID,
    translation_requested: bool,
) -> CallSession:
    if callee_id == caller.id:
        raise UnprocessableError("Impossible de s'appeler soi-même.", code="cannot_call_self")
    callee = await profiles_repo.get_profile(session, callee_id)
    if callee is None:
        raise NotFoundError("Correspondant introuvable.", code="user_not_found")
    if not await contacts_repo.exists(session, caller.id, callee.id):
        raise ForbiddenError(
            "Ce correspondant ne fait pas partie de vos contacts.", code="not_a_contact"
        )

    # Verrous de transaction : « vérifier la disponibilité puis créer l'appel » est atomique.
    await calls_repo.lock_users(session, caller.id, callee.id)
    await _expire_stale(session, settings)

    if await calls_repo.find_active_for_user(session, caller.id):
        await _commit_then_raise(
            session, ConflictError("Vous êtes déjà en appel.", code="caller_busy")
        )
    if await calls_repo.find_active_for_user(session, callee.id):
        await _commit_then_raise(
            session, ConflictError("Votre correspondant est déjà en appel.", code="callee_busy")
        )

    reason = await _translation_unavailable_reason(
        session, settings, caller, callee, translation_requested
    )
    translation_enabled = reason is None
    if translation_enabled:
        await calls_repo.lock_translation_capacity(session)
        if (
            await calls_repo.count_active_translated(session)
            >= settings.max_active_translated_calls
        ):
            await _commit_then_raise(
                session,
                ServiceUnavailableError(
                    "Service saturé : réessayez plus tard ou sans traduction.",
                    code="service_saturated",
                ),
            )

    created = await calls_repo.create_call(
        session,
        caller_id=caller.id,
        callee_id=callee.id,
        caller_language=caller.language_code,
        callee_language=callee.language_code,
        translation_enabled=translation_enabled,
    )
    await audit_repo.record(
        session,
        actor_id=caller.id,
        action="call.created",
        target_type="call",
        target_id=str(created.id),
        callee_id=str(callee.id),
        translation_enabled=translation_enabled,
    )
    await session.commit()

    call = await _load_call(session, created.id)
    return CallSession(call, _session_for(settings, call, caller), reason)


async def accept_call(
    session: AsyncSession, settings: Settings, *, user: Profile, call_id: UUID
) -> CallSession:
    call = await _get_participant_call(session, call_id, user.id)
    if call.callee_id != user.id:
        raise ForbiddenError("Seul le destinataire peut répondre à l'appel.", code="not_callee")

    await _expire_stale(session, settings)
    applied = await calls_repo.transition(
        session,
        call_id,
        from_statuses=(CallStatus.RINGING,),
        to_status=CallStatus.ACCEPTED,
        callee_id=user.id,
    )
    if not applied:
        current = await _load_call(session, call_id)
        await _commit_then_raise(
            session,
            ConflictError(
                f"L'appel ne sonne plus (statut : {current.status.value}).",
                code="call_not_ringing",
            ),
        )

    await audit_repo.record(
        session,
        actor_id=user.id,
        action="call.accepted",
        target_type="call",
        target_id=str(call_id),
    )
    await session.commit()
    call = await _load_call(session, call_id)
    return CallSession(call, _session_for(settings, call, user))


async def reject_call(session: AsyncSession, *, user_id: UUID, call_id: UUID) -> Call:
    call = await _get_participant_call(session, call_id, user_id)
    if call.callee_id != user_id:
        raise ForbiddenError("Seul le destinataire peut refuser l'appel.", code="not_callee")

    applied = await calls_repo.transition(
        session,
        call_id,
        from_statuses=(CallStatus.RINGING,),
        to_status=CallStatus.REJECTED,
        end_reason="rejected_by_callee",
        callee_id=user_id,
    )
    if not applied:
        current = await _load_call(session, call_id)
        if current.status is CallStatus.REJECTED:  # opération idempotente
            return current
        raise ConflictError(
            f"L'appel ne sonne plus (statut : {current.status.value}).", code="call_not_ringing"
        )

    await audit_repo.record(
        session,
        actor_id=user_id,
        action="call.rejected",
        target_type="call",
        target_id=str(call_id),
    )
    await session.commit()
    return await _load_call(session, call_id)


async def end_call(session: AsyncSession, *, user_id: UUID, call_id: UUID) -> Call:
    """Raccroche : annule (appelant), refuse (destinataire) pendant la sonnerie, sinon termine.

    Idempotent : un appel déjà clos est renvoyé tel quel.
    """
    call = await _get_participant_call(session, call_id, user_id)
    if call.status.is_terminal:
        return call

    applied = False
    if call.status is CallStatus.RINGING:
        is_caller = user_id == call.caller_id
        applied = await calls_repo.transition(
            session,
            call_id,
            from_statuses=(CallStatus.RINGING,),
            to_status=CallStatus.CANCELLED if is_caller else CallStatus.REJECTED,
            end_reason="cancelled_by_caller" if is_caller else "rejected_by_callee",
        )
    if not applied:  # l'appel a été décroché entre-temps, ou était déjà en cours
        applied = await calls_repo.transition(
            session,
            call_id,
            from_statuses=(CallStatus.ACCEPTED,),
            to_status=CallStatus.ENDED,
            end_reason="hangup",
        )

    if applied:
        await audit_repo.record(
            session,
            actor_id=user_id,
            action="call.ended",
            target_type="call",
            target_id=str(call_id),
        )
        await session.commit()
    return await _load_call(session, call_id)


async def refresh_call_token(
    session: AsyncSession, settings: Settings, *, user: Profile, call_id: UUID
) -> CallSession:
    """Nouveau jeton LiveKit (reconnexion) pour un appel en cours."""
    call = await _get_participant_call(session, call_id, user.id)
    if call.status.is_terminal:
        raise ConflictError(
            f"L'appel est terminé (statut : {call.status.value}).", code="call_not_active"
        )
    if call.status is CallStatus.RINGING and user.id == call.callee_id:
        raise ConflictError("L'appel n'a pas encore été accepté.", code="call_not_accepted")
    return CallSession(call, _session_for(settings, call, user))


async def get_call_for_user(session: AsyncSession, *, user_id: UUID, call_id: UUID) -> Call:
    return await _get_participant_call(session, call_id, user_id)


async def list_history(
    session: AsyncSession, *, user_id: UUID, before: datetime | None, limit: int
) -> tuple[Sequence[Call], datetime | None]:
    rows = await calls_repo.list_history(session, user_id, before=before, limit=limit + 1)
    items = rows[:limit]
    next_cursor = items[-1].created_at if len(rows) > limit else None
    return items, next_cursor
