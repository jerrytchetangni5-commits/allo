"""Consommation du quota de traduction."""

import uuid
from datetime import date

from sqlalchemy import ForeignKey, text
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base, CreatedAtMixin


class TranslationUsage(CreatedAtMixin, Base):
    __tablename__ = "translation_usage"

    id: Mapped[int] = mapped_column(primary_key=True, autoincrement=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("profiles.id", ondelete="CASCADE"))
    call_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey("calls.id", ondelete="SET NULL"))
    seconds: Mapped[int]
    period: Mapped[date] = mapped_column(
        server_default=text("(date_trunc('month', timezone('utc', now())))::date")
    )
