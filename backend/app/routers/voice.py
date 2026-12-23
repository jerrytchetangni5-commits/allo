from datetime import datetime, timezone
from typing import Any

from fastapi import APIRouter, File, Form, HTTPException, UploadFile, status
from pydantic import BaseModel, Field

from app.deps import CurrentUser, SupabaseDep
from app.services.security import ensure_member, ensure_uuid
from app.services.voicestudio import (
    VoiceStudioError,
    VoiceStudioNotConfigured,
    create_voice_profile,
    delete_voice_profile,
)

router = APIRouter(prefix="/voice", tags=["voice"])

ALLOWED_VOICE_PROFILE_LANGS = {"fr", "en", "es"}


def _voice_studio_error(exc: VoiceStudioError, action: str) -> HTTPException:
    if isinstance(exc, VoiceStudioNotConfigured):
        return HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="VOICESTUDIO_BASE_URL non configuré",
        )
    if action == "create":
        return HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"moteur de synthèse : {exc}",
        )
    return HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="Suppression distante du profil vocal indisponible",
    )


class VoiceProfileCreate(BaseModel):
    voicestudio_profile_id: str = Field(min_length=1, max_length=200)
    langue: str = Field(min_length=2, max_length=10)
    consentement: bool


class VoiceProfileOut(BaseModel):
    id: str
    user_id: str
    voicestudio_profile_id: str | None = None
    langue: str | None = None
    consentement: bool
    consentement_date: str | None = None
    created_at: str | None = None


def _iso(value: Any) -> str | None:
    if value is None:
        return None
    if isinstance(value, str):
        return value
    if hasattr(value, "isoformat"):
        return value.isoformat()
    return str(value)


def _row_to_out(row: dict[str, Any]) -> VoiceProfileOut:
    return VoiceProfileOut(
        id=str(row["id"]),
        user_id=str(row["user_id"]),
        voicestudio_profile_id=row.get("voicestudio_profile_id"),
        langue=row.get("langue"),
        consentement=bool(row.get("consentement")),
        consentement_date=_iso(row.get("consentement_date")),
        created_at=_iso(row.get("created_at")),
    )


@router.post("/profiles", response_model=VoiceProfileOut, status_code=status.HTTP_201_CREATED)
def create_voice_profile(body: VoiceProfileCreate, user: CurrentUser, supabase: SupabaseDep) -> VoiceProfileOut:
    if not body.consentement:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Le consentement explicite est requis")
    if body.langue not in ALLOWED_VOICE_PROFILE_LANGS:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Langue non supportée (fr, en, es)")

    payload = {
        "user_id": user["id"],
        "voicestudio_profile_id": body.voicestudio_profile_id.strip(),
        "langue": body.langue,
        "consentement": True,
        "consentement_date": datetime.now(timezone.utc).isoformat(),
    }
    try:
        res = supabase.table("voice_profiles").insert(payload).execute()
    except Exception as exc:  # noqa: BLE001
        # Conflit probable sur l'unicité user_id / voicestudio_profile_id
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Profil vocal déjà existant ou identifiant déjà utilisé") from exc

    if not res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Création du profil vocal impossible")
    return _row_to_out(res.data[0])


@router.post(
    "/profiles/sample",
    response_model=VoiceProfileOut,
    status_code=status.HTTP_201_CREATED,
)
async def create_voice_profile_from_sample(
    audio: UploadFile = File(...),
    langue: str = Form(...),
    consentement: bool = Form(...),
    nom: str = Form(""),
    texte: str = Form(""),
    user: CurrentUser = None,
    supabase: SupabaseDep = None,
) -> VoiceProfileOut:
    """Crée le profil vocal cloné depuis l'échantillon de l'utilisateur connecté.

    L'audio ne touche jamais le disque : il part vers VoiceStudio puis la ligne
    `voice_profiles` est enregistrée avec l'identifiant distant.
    """
    if not consentement:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Le consentement explicite est requis",
        )
    if langue not in ALLOWED_VOICE_PROFILE_LANGS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Langue non supportée (fr, en, es)",
        )
    contenu = await audio.read()
    if not contenu:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Audio vide",
        )

    user_id = user["id"]
    existing = (
        supabase.table("voice_profiles")
        .select("id,voicestudio_profile_id")
        .eq("user_id", user_id)
        .limit(1)
        .execute()
    )
    previous_remote = (
        str(existing.data[0].get("voicestudio_profile_id") or "").strip()
        if existing.data
        else ""
    )
    try:
        remote_id = await create_voice_profile(
            name=nom.strip() or "Allo",
            ref_text=texte.strip(),
            language=langue,
            audio=contenu,
            filename=audio.filename or "reference.wav",
            content_type=audio.content_type or "audio/wav",
        )
    except VoiceStudioError as exc:
        raise _voice_studio_error(exc, "create") from exc

    payload = {
        "user_id": user_id,
        "voicestudio_profile_id": remote_id,
        "langue": langue,
        "consentement": True,
        "consentement_date": datetime.now(timezone.utc).isoformat(),
    }
    try:
        if existing.data:
            res = (
                supabase.table("voice_profiles")
                .update(payload)
                .eq("user_id", user_id)
                .execute()
            )
        else:
            res = supabase.table("voice_profiles").insert(payload).execute()
        if not res.data:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Enregistrement du profil vocal impossible",
            )
    except HTTPException:
        # Ne pas laisser une empreinte distante orpheline si la base a refusé.
        try:
            await delete_voice_profile(remote_id)
        except VoiceStudioError:
            pass
        raise
    except Exception as exc:  # noqa: BLE001
        try:
            await delete_voice_profile(remote_id)
        except VoiceStudioError:
            pass
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Profil vocal déjà existant ou données invalides",
        ) from exc

    if previous_remote and previous_remote != remote_id:
        # L'ancien profil est remplacé : on le supprime côté VoiceStudio.
        try:
            await delete_voice_profile(previous_remote)
        except VoiceStudioError:
            pass

    return _row_to_out(res.data[0])


@router.get("/profiles/me", response_model=VoiceProfileOut)
def get_my_voice_profile(user: CurrentUser, supabase: SupabaseDep) -> VoiceProfileOut:
    res = (
        supabase.table("voice_profiles")
        .select("*")
        .eq("user_id", user["id"])
        .limit(1)
        .execute()
    )
    if not res.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Aucun profil vocal")
    return _row_to_out(res.data[0])


@router.delete("/profiles/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_my_voice_profile(user: CurrentUser, supabase: SupabaseDep) -> None:
    profile = (
        supabase.table("voice_profiles")
        .select("voicestudio_profile_id")
        .eq("user_id", user["id"])
        .limit(1)
        .execute()
    )
    if profile.data:
        remote_id = str(profile.data[0].get("voicestudio_profile_id") or "").strip()
        if remote_id:
            try:
                await delete_voice_profile(remote_id)
            except VoiceStudioError as exc:
                # Keep consent metadata until the remote biometric profile is gone.
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail="Suppression distante du profil vocal indisponible",
                ) from exc
    supabase.table("voice_profiles").delete().eq("user_id", user["id"]).execute()
    return None


# --- Compatibilité avec le contrat du module social (M4) ---------------------
# L'application appelle `DELETE /api/voice/{id}` (cahier des charges §3.2).
# On sert donc la même opération sous ce chemin, en vérifiant que l'identifiant
# du chemin est bien celui du profil de l'utilisateur connecté : personne ne
# peut supprimer la voix d'un autre.

api_router = APIRouter(prefix="/api", tags=["voice-compat"])


@api_router.delete("/voice/{voice_profile_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_voice_profile_by_id(
    voice_profile_id: str,
    user: CurrentUser,
    supabase: SupabaseDep,
) -> None:
    profile = (
        supabase.table("voice_profiles")
        .select("id,voicestudio_profile_id")
        .eq("user_id", user["id"])
        .limit(1)
        .execute()
    )
    if not profile.data:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Profil vocal introuvable")
    ligne = profile.data[0]
    if str(ligne.get("id")) != voice_profile_id and str(ligne.get("voicestudio_profile_id")) != voice_profile_id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Ce n'est pas votre profil vocal")

    remote_id = str(ligne.get("voicestudio_profile_id") or "").strip()
    if remote_id:
        try:
            await delete_voice_profile(remote_id)
        except VoiceStudioError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Suppression distante du profil vocal indisponible",
            ) from exc
    supabase.table("voice_profiles").delete().eq("user_id", user["id"]).execute()
    return None


@api_router.post("/messages/voice", status_code=status.HTTP_201_CREATED)
async def send_voice_message(
    audio: UploadFile = File(...),
    conversation_id: str = Form(...),
    client_id: str = Form(...),
    sender_language: str = Form(...),
    recipient_language: str = Form(...),
    duration_ms: str = Form(...),
    user: CurrentUser = None,
    supabase: SupabaseDep = None,
) -> dict:
    conversation_id = ensure_uuid(conversation_id, "conversation_id")
    ensure_member(supabase, conversation_id, user["id"])

    msg_payload = {
        "conversation_id": conversation_id,
        "sender_id": user["id"],
        "contenu": "",
        "langue_originale": sender_language,
    }
    msg_res = supabase.table("messages").insert(msg_payload).execute()
    if not msg_res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Création du message impossible")
    message_id = str(msg_res.data[0]["id"])

    audio_bytes = await audio.read()
    storage_path = f"{user['id']}/{message_id}.m4a"
    try:
        supabase.storage.from_("voice-notes").upload(storage_path, audio_bytes, {"content-type": audio.content_type or "audio/mp4"})
    except Exception as exc:  # noqa: BLE001
        supabase.table("messages").delete().eq("id", message_id).execute()
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Upload audio impossible") from exc

    audio_url = f"voice-notes/{storage_path}"
    vm_payload = {
        "message_id": message_id,
        "audio_original_url": audio_url,
        "langue_originale": sender_language,
        "langue_destination": recipient_language,
        "statut": "en_attente",
    }
    try:
        vm_res = supabase.table("voice_messages").insert(vm_payload).execute()
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail="Note vocale déjà existante ou données invalides") from exc
    if not vm_res.data:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="Création de la note vocale impossible")

    return {"message_id": message_id, "id": message_id}
