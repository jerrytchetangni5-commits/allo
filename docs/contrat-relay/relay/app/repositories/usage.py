"""Accès aux données : quota de traduction (secondes par utilisateur et par mois, UTC)."""

from dataclasses import dataclass
from datetime import UTC, date, datetime
from uuid import UUID

from sqlalchemy import func, select, text
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import TranslationUsage


@dataclass(frozen=True, slots=True)
class QuotaGrant:
    granted: int
    remaining: int


def current_period_start(now: datetime | None = None) -> date:
    moment = now or datetime.now(UTC)
    return date(moment.year, moment.month, 1)


async def used_seconds(session: AsyncSession, user_id: UUID, *, period: date | None = None) -> int:
    stmt = select(func.coalesce(func.sum(TranslationUsage.seconds), 0)).where(
        TranslationUsage.user_id == user_id,
        TranslationUsage.period == (period or current_period_start()),
    )
    return int((await session.execute(stmt)).scalar_one())


async def consume(
    session: AsyncSession,
    *,
    user_id: UUID,
    call_id: UUID | None,
    seconds: int,
    monthly_limit: int,
) -> QuotaGrant:
    """Consomme du quota de façon atomique, sans jamais dépasser la limite mensuelle."""
    result = await session.execute(
        text(
            "SELECT granted, remaining "
            "FROM public.consume_translation_quota(:user_id, :call_id, :seconds, :monthly_limit)"
        ),
        {
            "user_id": user_id,
            "call_id": call_id,
            "seconds": seconds,
            "monthly_limit": monthly_limit,
        },
    )
    row = result.one()
    return QuotaGrant(granted=row.granted, remaining=row.remaining)
