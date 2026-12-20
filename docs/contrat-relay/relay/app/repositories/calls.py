"""Accès aux données : appels (machine à états atomique, verrous, expiration)."""

from collections.abc import Collection, Sequence
from datetime import datetime, timedelta
from typing import Any
from uuid import UUID

from sqlalchemy import func, or_, select, text, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import joinedload

from app.models import ACTIVE_CALL_STATUSES, Call, CallStatus

_ACTIVE = tuple(ACTIVE_CALL_STATUSES)
_WITH_PARTIES = (joinedload(Call.caller), joinedload(Call.callee))


async def lock_users(session: AsyncSession, *user_ids: UUID) -> None:
    """Verrous de transaction par utilisateur (ordre stable : pas d'interblocage).

    Rend atomique la séquence « vérifier la disponibilité puis créer l'appel ».
    """
    for key in sorted({str(user_id) for user_id in user_ids}):
        await session.execute(
            text("SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))"),
            {"key": f"user:{key}"},
        )


async def lock_translation_capacity(session: AsyncSession) -> None:
    await session.execute(
        text("SELECT pg_advisory_xact_lock(hashtextextended('translated_calls', 0))")
    )


async def expire_stale(
    session: AsyncSession, *, ring_timeout: timedelta, max_duration: timedelta
) -> int:
    result = await session.execute(
        text("SELECT public.expire_stale_calls(:ring_timeout, :max_duration)"),
        {"ring_timeout": ring_timeout, "max_duration": max_duration},
    )
    return int(result.scalar_one())


async def find_active_for_user(session: AsyncSession, user_id: UUID) -> Call | None:
    stmt = (
        select(Call)
        .where(or_(Call.caller_id == user_id, Call.callee_id == user_id), Call.status.in_(_ACTIVE))
        .limit(1)
    )
    return (await session.scalars(stmt)).first()


async def count_active_translated(session: AsyncSession) -> int:
    stmt = (
        select(func.count())
        .select_from(Call)
        .where(Call.translation_enabled.is_(True), Call.status.in_(_ACTIVE))
    )
    return int((await session.execute(stmt)).scalar_one())


async def create_call(
    session: AsyncSession,
    *,
    caller_id: UUID,
    callee_id: UUID,
    caller_language: str,
    callee_language: str,
    translation_enabled: bool,
) -> Call:
    call = Call(
        caller_id=caller_id,
        callee_id=callee_id,
        caller_language=caller_language,
        callee_language=callee_language,
        translation_enabled=translation_enabled,
    )
    session.add(call)
    await session.flush()
    return call


async def get_call(session: AsyncSession, call_id: UUID) -> Call | None:
    """Charge l'appel avec ses deux participants (état toujours relu depuis la base)."""
    stmt = (
        select(Call)
        .options(*_WITH_PARTIES)
        .where(Call.id == call_id)
        .execution_options(populate_existing=True)
    )
    return (await session.execute(stmt)).scalar_one_or_none()


async def transition(
    session: AsyncSession,
    call_id: UUID,
    *,
    from_statuses: Collection[CallStatus],
    to_status: CallStatus,
    end_reason: str | None = None,
    caller_id: UUID | None = None,
    callee_id: UUID | None = None,
) -> bool:
    """Change le statut seulement si l'appel est encore dans un des états attendus.

    Un seul UPDATE conditionnel : sûr face aux requêtes concurrentes (accepter / annuler / expirer).
    Renvoie True si la transition a eu lieu.
    """
    values: dict[str, Any] = {"status": to_status}
    if to_status is CallStatus.ACCEPTED:
        values["answered_at"] = func.now()
    if to_status.is_terminal:
        values["ended_at"] = func.now()
        values["end_reason"] = end_reason

    stmt = (
        update(Call)
        .where(Call.id == call_id, Call.status.in_(tuple(from_statuses)))
        .values(**values)
        .returning(Call.id)
    )
    if caller_id is not None:
        stmt = stmt.where(Call.caller_id == caller_id)
    if callee_id is not None:
        stmt = stmt.where(Call.callee_id == callee_id)

    result = await session.execute(stmt.execution_options(synchronize_session=False))
    return result.scalar_one_or_none() is not None


async def list_history(
    session: AsyncSession, user_id: UUID, *, before: datetime | None, limit: int
) -> Sequence[Call]:
    stmt = (
        select(Call)
        .options(*_WITH_PARTIES)
        .where(or_(Call.caller_id == user_id, Call.callee_id == user_id))
        .order_by(Call.created_at.desc(), Call.id.desc())
        .limit(limit)
    )
    if before is not None:
        stmt = stmt.where(Call.created_at < before)
    return (await session.scalars(stmt)).all()
