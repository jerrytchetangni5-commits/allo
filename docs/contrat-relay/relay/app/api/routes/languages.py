"""Langues prises en charge."""

from fastapi import APIRouter

from app.api.deps import SessionDep
from app.repositories import profiles as profiles_repo
from app.schemas.profile import LanguageOut

router = APIRouter(prefix="/languages", tags=["languages"])


@router.get("", response_model=list[LanguageOut])
async def list_languages(session: SessionDep) -> list[LanguageOut]:
    languages = await profiles_repo.list_enabled_languages(session)
    return [LanguageOut.model_validate(language) for language in languages]
