from fastapi import FastAPI, HTTPException, UploadFile, File, Form

from app.voicestudio import VoiceStudioError, voicestudio


app = FastAPI(
    title="VoiceStudio Call API",
    version="0.1.0",
)


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/integrations/voicestudio/health")
async def voicestudio_health() -> dict:
    try:
        return await voicestudio.health()
    except VoiceStudioError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


@app.post("/profiles")
async def create_profile(
    name: str = Form(...),
    ref_text: str = Form(...),
    language: str = Form(...),
    ref_audio: UploadFile = File(...),
) -> dict:
    if language not in {"fr", "en", "es"}:
        raise HTTPException(status_code=400, detail="Unsupported MVP language")

    try:
        result = await voicestudio.create_profile(
            name=name,
            ref_audio=await ref_audio.read(),
            ref_text=ref_text,
            language=language,
        )
        return result
    except VoiceStudioError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc


@app.delete("/profiles/{profile_id}")
async def delete_profile(profile_id: str) -> dict[str, str]:
    try:
        await voicestudio.delete_profile(profile_id)
        return {"status": "deleted"}
    except VoiceStudioError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc

