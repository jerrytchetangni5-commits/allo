# API du relais — référence générée depuis le code

Généré depuis le schéma OpenAPI de `backend/app/main.py`.
Toute divergence entre ce document et le code est un bug de documentation.

## Authentification

| Type de route | En-tête attendu |
|---|---|
| `/health` | aucune |
| `/internal/*` | `X-Timestamp` + `X-Signature` (HMAC-SHA256 du corps, écart max 60 s) |
| Routes utilisateur | `Authorization: Bearer <jwt Supabase>` |

## Routes

| Méthode | Chemin | Corps de requête | Réponse |
|---|---|---|---|
| POST | `/calls` | `CallCreate` : receiver_id:string, translation_requested?:boolean, source_language?:string, target_language?:string | `201` object |
| GET | `/calls` | — | `200` object |
| GET | `/calls/{call_id}` | — | `200` object |
| POST | `/calls/{call_id}/accept` | — | `200` object |
| PATCH | `/calls/{call_id}/status` | `CallStatusUpdate` : statut:string | `200` object |
| POST | `/calls/{call_id}/token` | — | `200` object |
| GET | `/conversations/{conversation_id}/messages` | — | `200` object |
| GET | `/conversations/{conversation_id}/messages/{message_id}/voice` | — | `200` object |
| GET | `/conversations/{conversation_id}/messages/{message_id}/voice/url` | — | `200` object |
| POST | `/conversations/{conversation_id}/voice-messages` | `VoiceMessageCreate` : message_id:string, audio_original_url?:string, langue_originale?:string, langue_destination?:string | `201` object |
| GET | `/health` | — | `200` object |
| GET | `/internal/calls/{call_id}/mission` | — | `200` `MissionOut` : call_id:string, translation_enabled:boolean, reason?:string, source_language:string, target_language:string, voice?:string, remaining_seconds?:number |
| POST | `/internal/calls/{call_id}/usage` | `UsageIn` : call_id:string, translated_seconds:integer | `422` `HTTPValidationError` : detail?:array |
| PATCH | `/internal/voice-messages/{voice_message_id}` | `VoiceMessageUpdate` : statut:string, transcription?:string, traduction?:string, audio_original_url?:string, audio_traduit_url?:string, langue_originale?:string, langue_destination?:string | `200` object |
| POST | `/voice/profiles` | `VoiceProfileCreate` : voicestudio_profile_id:string, langue:string, consentement:boolean | `201` `VoiceProfileOut` : id:string, user_id:string, voicestudio_profile_id?:string, langue?:string, consentement:boolean, consentement_date?:string, created_at?:string |
| GET | `/voice/profiles/me` | — | `200` `VoiceProfileOut` : id:string, user_id:string, voicestudio_profile_id?:string, langue?:string, consentement:boolean, consentement_date?:string, created_at?:string |
| DELETE | `/voice/profiles/me` | — | `204` vide ; `503` si VoiceStudio ne peut pas confirmer la suppression distante |
