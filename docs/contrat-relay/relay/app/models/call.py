"""Appels (la salle LiveKit correspondante s'appelle `call_<id>`)."""

import uuid
from datetime import datetime

from sqlalchemy import ForeignKey, text
from sqlalchemy.dialects.postgresql import ENUM
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base, CreatedAtMixin
from app.models.enums import CallStatus, enum_values
from app.models.profile import Profile


class Call(CreatedAtMixin, Base):
    __tablename__ = "calls"

    id: Mapped[uuid.UUID] = mapped_column(
        primary_key=True, default=uuid.uuid4, server_default=text("gen_random_uuid()")
    )
    caller_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("profiles.id", ondelete="CASCADE"))
    callee_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("profiles.id", ondelete="CASCADE"))
    status: Mapped[CallStatus] = mapped_column(
        ENUM(
            CallStatus,
            name="call_status",
            create_type=False,
            values_callable=enum_values,
        ),
        server_default=text("'ringing'"),
    )
    translation_enabled: Mapped[bool] = mapped_column(server_default=text("false"))
    caller_language: Mapped[str] = mapped_column(ForeignKey("languages.code"))
    callee_language: Mapped[str] = mapped_column(ForeignKey("languages.code"))
    answered_at: Mapped[datetime | None]
    ended_at: Mapped[datetime | None]
    end_reason: Mapped[str | None]

    # Chargés explicitement (joinedload) : jamais de chargement paresseux.
    caller: Mapped[Profile] = relationship(foreign_keys=[caller_id], lazy="raise")
    callee: Mapped[Profile] = relationship(foreign_keys=[callee_id], lazy="raise")

    @property
    def duration_seconds(self) -> int | None:
        if self.answered_at is None or self.ended_at is None:
            return None
        return max(0, int((self.ended_at - self.answered_at).total_seconds()))
