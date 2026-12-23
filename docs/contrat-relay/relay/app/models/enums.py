"""Énumérations métier (valeurs identiques à celles de la base)."""

from enum import Enum, StrEnum


def enum_values(enum_class: type[Enum]) -> list[str]:
    """Valeurs (et non noms) des membres : ce sont elles qui sont stockées en base."""
    return [member.value for member in enum_class]


class VoiceProfileStatus(StrEnum):
    PENDING = "pending"
    ACTIVE = "active"
    REVOKED = "revoked"


class CallStatus(StrEnum):
    RINGING = "ringing"
    ACCEPTED = "accepted"
    REJECTED = "rejected"
    CANCELLED = "cancelled"
    MISSED = "missed"
    ENDED = "ended"
    FAILED = "failed"

    @property
    def is_active(self) -> bool:
        return self in ACTIVE_CALL_STATUSES

    @property
    def is_terminal(self) -> bool:
        return not self.is_active


ACTIVE_CALL_STATUSES = frozenset({CallStatus.RINGING, CallStatus.ACCEPTED})


class DevicePlatform(StrEnum):
    ANDROID = "android"
    IOS = "ios"


class ReportReason(StrEnum):
    HARASSMENT = "harassment"
    IMPERSONATION = "impersonation"
    VOICE_CLONING_WITHOUT_CONSENT = "voice_cloning_without_consent"
    SPAM = "spam"
    OTHER = "other"


class TranslationUnavailableReason(StrEnum):
    """Pourquoi un appel démarre sans traduction (renvoyé au client à la création)."""

    NOT_REQUESTED = "not_requested"
    SAME_LANGUAGE = "same_language"
    VOICE_MISSING = "voice_missing"
    QUOTA_EXHAUSTED = "quota_exhausted"
