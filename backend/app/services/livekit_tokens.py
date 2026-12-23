from datetime import timedelta
from uuid import uuid4

from livekit import api

from app.config import settings


def build_room_name() -> str:
    return f"allo-{uuid4().hex[:12]}"


def issue_access_token(*, room_name: str, identity: str, name: str, ttl_seconds: int | None = None) -> str:
    if ttl_seconds is None:
        ttl_seconds = settings.livekit_token_ttl_seconds
    if not settings.livekit_api_key or not settings.livekit_api_secret:
        raise RuntimeError("LIVEKIT_API_KEY / LIVEKIT_API_SECRET manquants")

    grants = api.VideoGrants(
        room_join=True,
        room=room_name,
        can_publish=True,
        can_subscribe=True,
        can_publish_data=True,
    )
    token = (
        api.AccessToken(settings.livekit_api_key, settings.livekit_api_secret)
        .with_identity(identity)
        .with_name(name)
        .with_grants(grants)
        .with_ttl(timedelta(seconds=ttl_seconds))
    )
    return token.to_jwt()
