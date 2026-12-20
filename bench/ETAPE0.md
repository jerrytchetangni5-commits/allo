# Etape 0 — Banc d'essai : etat au 16/12/2026

> Mis a jour le 17/12/2026 : le cahier V2 est remplace par le plan `docs/00-plan.md`
> (API Laravel 13, agent Python, client de test web). Le harnais reste valable ; il manque
> les points de la phase 1 (10 phrases, chronologie par etage, `/ws/tts`, 3 flux,
> cache du profil, `docs/decision-bench.md`). Image Docker officielle retenue :
> `ghcr.io/voicestudio-labs/voicestudio:stable`. VoiceStudio natif 0.6.1 repond
> desormais sur `/health` avec le moteur `omnivoice` ; PocketTTS reste a installer
> (Reglages > Modeles). Voir `docs/01-etat-des-lieux.md`.

## Ce qui est pret

| Element | Etat |
|---|---|
| Harnais Python (`bench/voicestudio_bench/`) | ecrit, valide en dry-run (4/4 segments, seuils evalues) |
| Dependances `bench/.venv` | httpx 0.28.1, websockets 15.0.1, psutil 6.1.1 |
| Connectivite Deepgram | joignable (HTTP 401 sans cle) |
| Connectivite Gemini | joignable (HTTP 403 sans cle) |
| Echantillon de reference FR | `samples/fr_ref_16k.wav` — 19,86 s, mono 16 kHz, crete 0,70 |
| Phrase de consentement FR | `samples/consent_fr_16k.wav` — 13,36 s |
| Textes lus (a passer en `--ref-text`) | `samples/fr_ref_text.txt`, `samples/consent_text.txt` |
| VoiceStudio 0.6.1 Windows | installe (`%LOCALAPPDATA%\Programs\VoiceStudio`), SHA-256 verifie |

## Faits confirmes par la documentation officielle

- Image Docker : `ghcr.io/debpalash/voicestudio:stable`, port publie en loopback uniquement.
- Moteur PocketTTS : pas un identifiant de `model` mais `OMNIVOICE_TTS_BACKEND=pockettts`
  (ou Model Catalogue > Use). Leve le point 2.5.3 du cahier des charges.
- PocketTTS : 6 langues, un modele par langue ; **le francais rend toujours via le
  checkpoint 24 couches** (environ la moitie de la vitesse annoncee).
- Poids PocketTTS **gated sur HuggingFace** : accord d'usage a accepter dans l'app,
  token HF requis (`voicestudio settings hf-token`).
- Un CLI officiel existe : `resources/cli/voicestudio.exe`
  (`engines list|install|select`, `models license|install`, `voices`, `speak`, `status`).

## Blocages

1. **Setup de premiere execution non termine.** Le backend ne demarre pas tant que
   l'assistant n'est pas valide dans la fenetre (`backend.json` : `stage: setup_required`).
   Non contournable par `OMNIVOICE_SERVER_MODE=1` ni par le CLI. Action humaine requise.
2. **`DEEPGRAM_API_KEY` absente.**
3. **`GEMINI_API_KEY` + `GEMINI_MODEL` absentes.**

## Reprise : tout est scripte

```bash
cd bench && ./run_step0.sh          # probe -> clone -> mesures 1 puis 2 flux -> purge
./run_step0.sh --dry-run            # verifie la chaine sans VoiceStudio ni cles
```

Variables : `KEEP_PROFILE=1`, `RUNS=5`, `STREAMS=2`, `THRESHOLD=1.5`, `VOICESTUDIO_MODEL=pockettts`.
Les cles se lisent dans `bench/.env` (copier `bench/.env.example`).

## Commandes equivalentes, etape par etape

```bash
cd bench
.venv/Scripts/python.exe -m voicestudio_bench.cli probe          # moteurs, modele actif
.venv/Scripts/python.exe -m voicestudio_bench.cli create-profile \
    --ref-audio samples/fr_ref_16k.wav \
    --ref-text "$(cat samples/fr_ref_text.txt)" \
    --consent-audio samples/consent_fr_16k.wav \
    --consent-text "$(cat samples/consent_text.txt)"
.venv/Scripts/python.exe -m voicestudio_bench.cli run \
    --audio samples/fr_ref_16k.wav --src fr --tgt en \
    --profile-id <id> --runs 3 --streams 2
.venv/Scripts/python.exe -m voicestudio_bench.cli delete-check \
    --ref-audio samples/fr_ref_16k.wav --ref-text "$(cat samples/fr_ref_text.txt)"
```

Seuils de l'etape 0 : mediane du 1er fragment <= 1,2 s, deux flux simultanes tenus,
aucun segment en echec, clone juge reconnaissable par 3 testeurs (ecoute manuelle).
