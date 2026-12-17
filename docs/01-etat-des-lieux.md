# Etat des lieux — 17 decembre 2026

Ce que la machine sait faire aujourd'hui, verifie par execution (pas par lecture).
Relancer `./scripts/check-env.sh` pour rafraichir.

## 1. Environnement verifie

| Element | Etat | Preuve |
|---|---|---|
| PHP | 8.3.30 (ZTS, Laragon) | `php -v` — Laravel 13 exige `^8.3` |
| Composer | 2.9.4 | `composer --version` |
| MySQL | 8.4.3, en marche, base `allo` creee (utf8mb4) | `mysql -u root -e "use allo"` ; demarrage : `mysqld --defaults-file=C:\laragon\bin\mysql\mysql-8.4.3-winx64\my.ini` |
| Python | 3.13.0 | `python -V` |
| uv | 0.13.17 | `~/.local/bin/uv.exe --version` (ajouter ce dossier au PATH pour l'utiliser sans chemin) |
| Git | 2.45.1 | depot initialise |
| Node | 24.14.0 | utile au client de test web (`livekit-client` via CDN ou npm) |
| Docker | **absent** | ni Docker Desktop, ni WSL2 configure (decision D9) |
| `livekit-server` | 1.14.1, `tools/livekit/livekit-server.exe` | demarre en `--dev`, cles `devkey`/`secret`, HTTP 200 sur `127.0.0.1:7880` |
| VoiceStudio | 0.6.1 native, en marche, `/health` = `{"status":"ok","device":"cpu","engine":"pockettts"}` | `curl 127.0.0.1:3900/health` |
| PocketTTS | **installe et actif** (moteur `pockettts`, licence acceptee, synthese verifiee : 4,56 s de WAV 24 kHz en 22 s) | `voicestudio engines list` ; `POST /v1/audio/speech` avec `voice=cosette` = 200 |
| Deepgram | joignable, **cle absente** | `api.deepgram.com` repond |
| Gemini | joignable, **cle et modele absents** | `generativelanguage.googleapis.com` repond |

## 2. Ce qui est deja construit

### `api/` — Laravel 13.48.0 (phase 2 non commencee, socle pret)

- Projet cree sans kit de demarrage, Sanctum installe (`php artisan install:api`).
- Base `allo` migree : `users`, `cache`, `jobs`, `personal_access_tokens`.
- Trait `HasApiTokens` ajoute au modele `User`.
- `php artisan test` : 2 tests passent.
- `.env` configure pour MySQL ; cles du projet ajoutees (section 14 du plan) et
  `INTERNAL_API_SECRET` genere (64 hex, valeur identique dans `api/.env` et `agent/.env`).
- Note Laravel 13 : les modeles utilisent les attributs `#[Fillable]` / `#[Hidden]`
  au lieu des proprietes `$fillable` / `$hidden`.
- Serveur verifie : `GET /` = 200, `GET /api/user` sans jeton = 401 en `Accept: application/json`.
- **Corrige le 17/12** : sans en-tete `Accept`, une requete non authentifiee renvoyait 500
  (`Route [login] not defined`). Cause reelle : Laravel 11+ enregistre par defaut
  `Authenticate::redirectUsing(fn () => route('login'))` ; `shouldRenderJsonWhen` (deja
  present) ne suffit pas car `route('login')` est appele *avant* le rendu. Correctif dans
  `bootstrap/app.php` : `$middleware->redirectGuestsTo(fn ($r) => $r->is('api/*') ? null :
  (Route::has('login') ? route('login') : null))`. Verifie : `/api/user` sans jeton =
  **401 JSON** avec et sans `Accept`. Non-regression : `tests/Feature/ApiAuthTest.php`
  (echoue sans le correctif).

### `agent/` — squelette Python (phase 6 non commencee)

- `uv sync` fait : livekit-agents 1.9.4, livekit 1.2.1, livekit-api 2.0.1,
  plugins deepgram / google / silero 1.9.4, httpx 0.29.0, websockets 17.4,
  pydantic-settings 2.16.4.
- `src/allo_agent/settings.py` + `python -m allo_agent check` : lit `.env`, liste les cles
  manquantes, sort en code 1 s'il en manque.
- `python -m allo_agent dev` echoue volontairement : le worker n'existe pas encore.

### `infra/` — pret, non execute

- `infra/docker-compose.yml` : `voicestudio` (image epinglee, `127.0.0.1:3900`,
  `OMNIVOICE_API_KEY` obligatoire, volumes `voicestudio-data` et `hf-cache`) et un service
  `agent` sous profil `full` (phase 8).
- `infra/.env.example` : `VOICESTUDIO_API_KEY`.

### `scripts/`

- `scripts/check-env.sh` : etat complet de la chaine, PASS/WARN/FAIL.
- `scripts/dev-up.sh` : lance `livekit`, `api`, `reverb`, `queue`, `schedule` avec journaux
  dans `var/log/`.

### `bench/` — banc d'essai (phase 1, partiel)

Deja ecrit et valide en `--dry-run` : harnais `voicestudio_bench` (probe, create-profile,
run multi-flux, delete-check), echantillons francais de reference et de consentement
(19,86 s et 13,36 s), `run_step0.sh`.

Ecarts restants avec la phase 1 du plan : jeu de 10 phrases, chronologie par etage
(fin de transcription, premier jeton, premier octet, fin de synthese), chemin WebSocket
`/ws/tts`, palier a 3 flux simultanes, test de mise en cache du profil, et le document
`docs/decision-bench.md`.

## 3. Actions humaines restantes

Aucune n'est faisable depuis le terminal.

1. ~~**Poids de clonage PocketTTS (HF)**~~ — **fait le 17/12**. Termes acceptes sur
   <https://huggingface.co/kyutai/pocket-tts> et jeton enregistre (`voicestudio settings
   hf-token show` : `app yes`, `hf-cli yes`). Verifie par execution :
   `POST /v1/audio/speech` avec un profil clone = **200**, WAV valide 24 kHz mono 2,56 s.
   Le moteur actif reste `pockettts`.
2. **Cle API VoiceStudio** — l'instance native repond sans cle. Definir
   `OMNIVOICE_API_KEY` dans les reglages de l'app (et la reporter dans
   `agent/.env` / `infra/.env`), puis verifier qu'une requete sans cle est refusee (401).
3. **Cle Deepgram** (200 $ offerts) → `DEEPGRAM_API_KEY` dans `agent/.env` et `bench/.env`.
4. **Cle Gemini + identifiant du modele** (Google AI Studio) → `GEMINI_API_KEY`,
   `GEMINI_MODEL` (verifier le quota gratuit du modele choisi).
5. **PHP 8.4 (facultatif)** — Laragon > PHP > Version > `php-8.4`. Le projet fonctionne en
   8.3 ; la cible du plan est 8.4.
6. **Docker Desktop (phase 8)** — `winget install -e --id Docker.DockerDesktop` en
   administrateur, puis redemarrage. Ensuite : `cd infra && cp .env.example .env`,
   renseigner `VOICESTUDIO_API_KEY`, `docker compose up -d voicestudio`.
7. **Comptes reseau** — LiveKit Cloud (plan Build) pour les tests telephone, Firebase /
   FCM pour la phase 4.

## 4. Pieges de cette machine (constat du 17/12/2026)

- **`github.com` injoignable** depuis ce reseau (`curl` : « Failed to connect … port 443 »),
  alors que `api.github.com` et `objects.githubusercontent.com` repondent. Telecharger un
  binaire de release ainsi :

  ```bash
  ID=$(curl -s https://api.github.com/repos/livekit/livekit/releases/latest \
    | python -c "import json,sys;print(next(a['id'] for a in json.load(sys.stdin)['assets'] if a['name']=='livekit_1.14.1_windows_amd64.zip'))")
  curl -L -H "Accept: application/octet-stream" -o lk.zip \
    "https://api.github.com/repos/livekit/livekit/releases/assets/$ID"
  ```

- **DNS instable** : `uv add` echoue par intermittence (`error resolving DNS`). Relancer la
  commande ; uv reprend depuis son cache. `UV_HTTP_TIMEOUT=180` aide.
- **`VIRTUAL_ENV` herite** : le shell herite parfois `bench/.venv`, ce qui fait ignorer
  `agent/.venv` par uv. Utiliser `uv run` depuis le dossier concerne, ou `uv sync --active`.
- **`pip install --user` refuse** dans cet environnement : installer uv par le script
  officiel (`irm https://astral.sh/uv/install.ps1 | iex`).

## 5. Definition of done de la phase 0

| Critere du plan | Etat |
|---|---|
| `php -v` affiche 8.4 | Non : 8.3.30 (accepte par Laravel 13) |
| VoiceStudio repond sur `127.0.0.1:3900` | Oui, PocketTTS installe, licence acceptee et actif |
| `uv --version` repond | Oui (chemin `~/.local/bin/uv.exe`) |
| Clonage/synthese prets | Oui : synthese et **clonage** verifies le 17/12 (WAV 24 kHz via profil clone) |

## 6. Variables d'environnement : qui lit quoi

Quatre fichiers, jamais versionnes (`.env*` est dans `.gitignore`). Le nom **canonique**
est celui que le code lit ; les alias sont acceptes en secours pour ne pas casser une
doc ou un ancien fichier.

| Variable | `api/.env` (Laravel) | `agent/.env` | `bench/.env` | `infra/.env` | Alias accepte |
|---|---|---|---|---|---|
| cle VoiceStudio | `VOICESTUDIO_API_KEY` | `VOICESTUDIO_API_KEY` | `OMNIVOICE_API_KEY` | `VOICESTUDIO_API_KEY` | agent : `OMNIVOICE_API_KEY` |
| URL VoiceStudio | `VOICESTUDIO_URL` | `VOICESTUDIO_URL` | `VOICESTUDIO_BASE_URL` | — (compose force `voicestudio:3900`) | bench : `VOICESTUDIO_URL` |
| Deepgram | — | `DEEPGRAM_API_KEY` | `DEEPGRAM_API_KEY` + `DEEPGRAM_MODEL` | — | — |
| Gemini | — | `GEMINI_API_KEY` + `GEMINI_MODEL` | idem | — | — |
| LiveKit | `LIVEKIT_URL/KEY/SECRET` | idem | — | — (agent charge `../agent/.env`) | — |
| API Laravel | — | `API_BASE_URL` + `INTERNAL_API_SECRET` | — | — | agent : `LARAVEL_API_URL` |
| Quotas / push | `QUOTA_MONTHLY_SECONDS`, `FCM_CREDENTIALS` | — | — | — | — |

Points verifies le 17/12 par execution :

- `agent/.env` et `bench/.env` sont lus sans erreur (`python -m allo_agent check`,
  `voicestudio_bench.cli run --dry-run`).
- Les alias fonctionnent : `OMNIVOICE_API_KEY` + `LARAVEL_API_URL` alimentent bien
  `settings.voicestudio_api_key` / `settings.api_base_url` ; `VOICESTUDIO_URL` alimente
  `bench.config.voicestudio_base_url` quand `VOICESTUDIO_BASE_URL` est absent.
- `infra/docker-compose.yml` n'accepte que `VOICESTUDIO_API_KEY` (`:?` = echec explicite) ;
  les cles Deepgram/Gemini/LiveKit y sont inutiles, le service `agent` charge `../agent/.env`.
- `INTERNAL_API_SECRET` doit etre **identique** dans `api/.env` et `agent/.env`.

## 7. Phase 1 : premiere mesure de bout en bout (18/12/2026)

Chaine complete pour la premiere fois : Deepgram (STT) -> Gemini (traduction) ->
PocketTTS (clonage + synthese). Mesure par `bench/run_step0.sh`, echantillon francais
de 19,86 s, profil clone cree puis purge (DELETE 200, profil absent de la liste apres).

| Etage | Mediane |
|---|---|
| Transcription (Deepgram Nova-3) | 3,80 s |
| Traduction (Gemini `gemini-3.1-flash-lite`) | 1,81 s |
| TTS : premier octet | 4,41 s |
| TTS : total | 27,14 s |
| Facteur temps reel (TTS) | 1,99 |
| Premier fragment audible, bout en bout | **10,55 s** (p90 67,6 s) |

**Verdict : 6/6 segments reussis, seuil du plan non tenu (10,55 s >> 1,2 s).**
Le goulot est le TTS CPU avec clonage (RTF ~2 : il faut 2 s de calcul par seconde
d'audio). Pistes, par ordre de cout : decouper en segments plus courts, tester
`kittentts` (anglais seulement) pour comparer, ou passer le TTS sur GPU (OmniVoice).
Le premier appel a froid coute ~67 s (chargement des poids) : prechauffer le moteur.

Choix du modele de traduction mesure, pas devine (meme phrase, 3 tours) :
`gemini-3.1-flash-lite` 933 ms de mediane contre `gemini-3.5-flash-lite` 1 398 ms,
`gemini-flash-latest` 16,6 s et `gemini-3.8-flash` 39,7 s sur ce poste.

**Correction apportee** : le banc envoyait `model: "pocket-tts"` (nom du depot Hugging
Face) a `/v1/audio/speech`, qui repond 400 « Unknown model ». Remplace par l'alias
`tts-1` (resolu vers le moteur actif) dans `bench/voicestudio_bench/config.py`.
Les resultats bruts sont desormais dans `.gitignore` : ils contiennent les
transcriptions et les WAV generes.
