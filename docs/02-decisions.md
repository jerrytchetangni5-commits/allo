# Decisions techniques (journal court, date)

Chaque decision est numerotee et datee. On n'en change pas sans en ajouter une nouvelle
qui explique pourquoi.

## D1 — API metier en Laravel 13 (PHP), 17/12/2026
Remplace Supabase du cahier V2. Authentification Sanctum, presence et signalisation par
Reverb, MySQL, file d'attente base de donnees. Laravel Rust ecarte (ecosysteme, temps de
developpement). Consequence : le dossier `server/` (FastAPI, heritage V2) sort du chemin
critique et n'est plus execute.

## D2 — Agent temps reel en Python, 17/12/2026
LiveKit Agents n'existe qu'en Python et en Node.js. Python retenu pour l'ecosysteme audio
et l'exemple communautaire d'interprete.

## D3 — Media par LiveKit, 17/12/2026
Serveur local `livekit-server --dev` en developpement, LiveKit Cloud (plan Build, gratuit)
pour les essais sur telephone. Un agent auto-heberge compte comme participant WebRTC :
trois participants par appel, donc 5 000 minutes/mois consommees a 3x.

## D4 — Clonage et synthese par VoiceStudio, 17/12/2026
Docker, CPU, moteur PocketTTS, version epinglee. Image officielle
`ghcr.io/voicestudio-labs/voicestudio:stable`, port publie sur `127.0.0.1:3900` seulement,
`OMNIVOICE_API_KEY` exigee, volumes nommes (`omnivoice-data`, `hf-cache`). Image jamais
modifiee (AGPL-3.0).

## D5 — Transcription Deepgram Nova-3, traduction Gemini 3.x Flash, 17/12/2026
L'identifiant du modele Gemini est lu dans la configuration (`GEMINI_MODEL`) : les modeles
Flash sont deplies souvent et les identifiants changent.

## D6 — MySQL (Laragon) + file d'attente base de donnees, 17/12/2026
Pas de Redis au MVP. Une seule machine, un seul appel actif par utilisateur.

## D7 — Client de test web au lieu du mobile, 17/12/2026
Une page HTML `livekit-client` sert de client pendant tout le developpement backend.
Le dossier `mobile/` (Flutter, heritage V2) est conserve sans etre maintenu.

## D8 — Hors perimetre, 17/12/2026
OTP par SMS, iOS (PushKit, CallKit), langues autres que francais, anglais, espagnol.

## D9 — Docker Desktop non installe, 17/12/2026
Docker est absent du poste et son installation demande les droits administrateur puis un
redemarrage. Decision : le banc d'essai (phase 1) demarre sur le VoiceStudio natif deja
installe et `livekit-server` en binaire local ; le compose de `infra/` est ecrit et pret
pour la phase 8, quand Docker sera installe. A reconsidérer si la vérification de purge des
fichiers de reference (phase 3) exige un volume inspectable.

## D10 — Copie du plan dans le depot, 17/12/2026
`docs/00-plan.md` est la reference de travail ; le PDF du cahier V2 reste historique
(`docs/specs-voicestudio.txt`) et ne fait plus foi.
