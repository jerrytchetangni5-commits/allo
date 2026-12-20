import hashlib
import hmac
import time

from fastapi import Header, HTTPException, Request, status

from app.config import settings

MAX_SKEW_SECONDS = 60


def _verify_signature(secret: str, body: bytes, signature: str) -> bool:
    expected = hmac.new(secret.encode("utf-8"), body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, signature.strip().lower())


async def require_internal_signature(
    request: Request,
    x_timestamp: str | None = Header(default=None, alias="X-Timestamp"),
    x_signature: str | None = Header(default=None, alias="X-Signature"),
) -> None:
    secret = settings.internal_api_secret.strip()
    if not secret:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail="INTERNAL_API_SECRET non configuré")

    if not x_timestamp or not x_signature:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Signature interne manquante")

    try:
        ts = int(x_timestamp)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Horodatage invalide") from exc

    if abs(int(time.time()) - ts) > MAX_SKEW_SECONDS:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Horodatage expiré")

    body = await request.body()
    if not _verify_signature(secret, body, x_signature):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Signature invalide")
