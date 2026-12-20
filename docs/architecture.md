# Architecture — decisions appliquees (17 decembre 2026)

Le cahier V2 (Supabase, Flutter, FastAPI) est remplace. L'API metier passe en
Laravel 13 ; l'agent temps reel reste en Python ; le mobile sort du perimetre
pendant le developpement du backend.

```text
Client de test web (bench/web-client, livekit-client)
   |  HTTPS            |  WSS (presence, sonnerie, evenements d'appel)
   v                   v
API Laravel 13  <-->  Reverb            LiveKit (media, salle call_{uuid})
   |  jetons LiveKit        ^                    ^
   |  webhooks             |                    | audio + donnees
   |                       |                    |
   +--> MySQL 8.4     agent Python  ---> Deepgram Nova-3 (STT)
        file = base                 ---> Gemini 3.x Flash (MT)
                                   ---> VoiceStudio (TTS/clonage, 127.0.0.1:3900)
```

## Cinq processus sur la machine de developpement

| Processus | Role | Commande |
|---|---|---|
| `api` | Comptes, contacts, appels, quotas, enrolement vocal, jetons LiveKit, webhooks, push | `php artisan serve` |
| `reverb` | WebSocket Laravel : presence et evenements d'appel | `php artisan reverb:start` |
| `agent` | Worker Python LiveKit : transcription, traduction, synthese, publication audio | `uv run python -m allo_agent dev` |
| `voicestudio` | Clonage et synthese (Docker, PocketTTS CPU) | `docker compose up -d voicestudio` |
| `livekit` | Serveur media (local `--dev`, ou Cloud des tests telephone) | `livekit-server --dev` |

La file d'attente et le cache utilisent MySQL : pas de Redis au MVP.

## Conventions non negociables

- Identites LiveKit : `user:{id}` pour les comptes, `interpreter` pour l'agent.
- Les attributs du jeton (`lang`, `voice_profile`, `quota_s`) sont poses par l'API :
  le client ne peut pas les modifier.
- Pistes de l'agent : `tr:{identite du destinataire}`, visibles du seul destinataire
  (permissions de souscription par participant).
- Messages de donnees : `status` (agent -> clients), `captions` (agent -> destinataire),
  `control` (client -> agent : mode Traduction ou Voix originale).
- Aucun audio ni texte transcrit n'est stocke ni journalise. Les fichiers de reference
  vocale ne vivent que dans le volume VoiceStudio.
- VoiceStudio n'est joignable que depuis la machine (`127.0.0.1:3900`), jamais expose.
