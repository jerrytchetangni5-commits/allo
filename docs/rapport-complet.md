# Rapport complet — projet Allo, pipeline de traduction vocale

Document de tracabilite. Tout ce qui suit a ete **verifie par execution** : chaque
affirmation renvoie a une commande, une mesure ou un test. Les dates sont celles de la
machine (17 et 18 decembre 2026).

Redige le 18/12/2026, branche `voice-translation`.

---

## 0. Resume executif

Le projet transforme un appel entre deux personnes de langues differentes : la voix de
l'un est transcrite, traduite, puis resynthetisee **avec le timbre du locuteur** et
diffusee a l'autre, segment par segment.

Etat au 18/12/2026 :

| Question | Reponse verifiee |
|---|---|
| La chaine complete fonctionne-t-elle ? | **Oui**, en conditions reelles dans une salle LiveKit |
| Le clonage de voix fonctionne-t-il ? | **Oui**, WAV produit depuis un profil clone |
| Les trois services externes repondent-ils ? | **Oui** : Deepgram 200, Gemini 200, VoiceStudio 200 |
| Combien de tests automatises ? | **100**, en 6,2 s, sans reseau ni modele |
| Le seuil de latence du plan est-il tenu ? | **Non** : 10,55 s mesures pour 1,2 s vises |
| Est-ce commite ? | Les docs oui ; **le code du pipeline non** (a dessein) |

Le point bloquant n'est pas le code : c'est le **TTS sur CPU avec clonage**, qui coute
environ deux secondes de calcul par seconde d'audio produite.

---

## 1. Point de depart

Le depot contenait un socle (commit `02ea146`, 17/12 11:36) :

- `api/` — Laravel 13.48.0, Sanctum installe, base MySQL `allo` migree ;
- `agent/` — squelette Python, dependances installees, `check` fonctionnel, `dev` echouant
  volontairement ;
- `bench/` — banc d'essai deja ecrit, valide en `--dry-run` uniquement ;
- `infra/` — compose Docker pret mais inutilisable (Docker absent) ;
- `docs/` — plan en 8 phases, etat des lieux, decisions D1–D10.

Le document `docs/01-etat-des-lieux.md` listait **7 actions restantes**, presentees comme
« humaines, aucune faisable depuis le terminal ». Une partie etait en realite faisable.

Environnement constate : PHP 8.3.30, Composer 2.9.4, MySQL 8.4.3, Python 3.13.0, uv
0.13.17, Node 24.14.0, `livekit-server` 1.14.1 (binaire local), VoiceStudio 0.6.1 (app
native), **Docker absent**.

Versions des bibliotheques installees : Laravel 13.48.0, livekit-agents 1.9.4, livekit-rtc
1.2.1, livekit-api 2.0.1, websockets 17.4, httpx 0.29.0, pydantic-settings 2.16.4.

---

## 2. Journal detaille, seance par seance

### Seance 1 — 17/12, 20:00 → 23:59 : VoiceStudio et PocketTTS

**Objectif** : installer le moteur de synthese et de clonage exige par le plan.

1. **Diagnostic** : `curl 127.0.0.1:3900/engines` renvoie `pockettts → available: false`,
   motif « This engine's package isn't installed yet ». Le moteur actif etait `omnivoice`.

2. **Installation du moteur** (faisable en terminal, contrairement a ce qu'annoncait
   l'etat des lieux) :
   ```
   voicestudio engines install --type tts pockettts
   ```
   Etapes observees dans le journal d'installation : `preflight` (uv trouve, espace disque
   OK), `fetch_source` (paquet PyPI), `create_venv`, `install_deps`, `verify`
   (`import pocket_tts OK`), `persist`. Duree : 2 minutes. Journal conserve dans
   `var/log/pockettts-install.log`.

3. **Licence du moteur** : le CLI n'expose pas cette action (`models license accept` ne
   concerne que le catalogue). Verification dans l'OpenAPI local : la route
   `POST /api/settings/license` existe et attend `{"engine_id": ..., "accepted": bool}`.
   Licence acceptee par cet appel (MIT pour le code, CC-BY-4.0 pour les poids). Action
   reversible : il suffit de rejouer l'appel avec `accepted: false`.

4. **Activation** : `voicestudio engines select --type tts pockettts` → moteur actif
   `pockettts`, routage `cpu`, appareil effectif `cpu`.

5. **Premiere synthese** : `POST /v1/audio/speech` avec le timbre catalogue `cosette` →
   **HTTP 200**, WAV de 4,56 s a 24 kHz. Preuve que la synthese fonctionne.

6. **Blocage du clonage** : avec un profil clone, la reponse est
   `500 → "We could not download the weights for the model with voice cloning..."`.
   Le message du moteur est explicite : les poids de clonage sont *gated* sur Hugging Face
   (accepter les conditions sur `kyutai/pocket-tts`, puis `uvx hf auth login`).

7. **Deblocage** : le jeton HF a ensuite ete trouve en place
   (`voicestudio settings hf-token show` → `app yes`, `hf-cli yes`). Nouvelle synthese avec
   un profil clone → **HTTP 200**, WAV valide 24 kHz mono de 2,56 s.

8. **Purge** : le profil de test `402d812e` a ete supprime (`DELETE /profiles/402d812e` →
   `{"deleted": "402d812e"}`), conformement a la regle « aucun audio conserve ».

9. **Cle API VoiceStudio** : aucune route ne permet de la definir depuis le terminal. La
   lecture du code du moteur (`resources/backend/core/auth.py`) apprend deux choses
   decisives :
   - la variable attendue est **`OMNIVOICE_API_KEY`** ;
   - `is_loopback()` fait que **127.0.0.1 passe sans cle**. Poser la variable ne casse donc
     ni l'agent ni le banc.
   La variable a ete posee au niveau utilisateur par PowerShell
   (`[Environment]::SetEnvironmentVariable(..., "User")`) puis relue : 64 caracteres,
   empreinte `120b33…506b`. Un redemarrage de l'app reste necessaire pour qu'elle soit lue.

### Seance 1 (suite) — le bug 401 de l'API Laravel

L'etat des lieux signalait : « sans en-tete `Accept`, une requete non authentifiee renvoie
500 au lieu de 401 », et proposait d'ajouter `shouldRenderJsonWhen`. Verification faite :
**`shouldRenderJsonWhen` etait deja present et ne corrigeait rien**.

Cause reelle, trouvee dans la trace d'exception (`Authenticate.php:113` →
`ApplicationBuilder.php:242` → `helpers.php:870`) : Laravel 11+ enregistre par defaut
`Authenticate::redirectUsing(fn () => route('login'))`, et cette route n'existe pas dans une
API sans session.

Correctif dans `api/bootstrap/app.php` :

```php
$middleware->redirectGuestsTo(
    fn (Request $request) => $request->is('api/*')
        ? null
        : (Route::has('login') ? route('login') : null),
);
```

Verification : `GET /api/user` sans jeton → **401 JSON** avec *et* sans en-tete `Accept`.
Test de non-regression `api/tests/Feature/ApiAuthTest.php` (2 tests), **prouve discriminant**
en retirant le correctif : le test echoue.

### Seance 2 — 18/12, 00:00 → 00:30 : secrets, cles, banc complet

1. **Les quatre `.env`** (`api/`, `agent/`, `bench/`, `infra/`) ont ete reecrits avec
   sections et commentaires, en **conservant les valeurs existantes**. Controle
   programmatique : aucune valeur modifiee, aucune cle perdue (comparaison champ par
   champ avec les originaux). `infra/.env` a ete cree : la documentation le mentionnait
   mais il n'existait pas.

2. **Alias de variables** : un tableau de correspondances fourni par l'utilisateur
   renommait trois variables. Applique tel quel, il cassait l'agent et Docker. Solution :
   accepter les deux noms.
   - `agent/settings.py` : `AliasChoices("VOICESTUDIO_API_KEY", "OMNIVOICE_API_KEY")` et
     `AliasChoices("API_BASE_URL", "LARAVEL_API_URL")` ;
   - `bench/config.py` : `VOICESTUDIO_URL` accepte si `VOICESTUDIO_BASE_URL` est absent.
   Prouve dans les deux sens par execution (noms canoniques et alias).

3. **Cle Deepgram** : testee sur `bench/samples/fr_ref_16k.wav` → **HTTP 200**,
   transcription francaise correcte, confiance 1,0.

4. **Cle Gemini** : la premiere valeur fournie renvoyait **401**. C'etait une erreur de
   lecture OCR (`1` lu `I`, `0` lu `O`) ; la seconde valeur est valide. La liste reelle des
   modeles a ete recuperee (**50 modeles** `generateContent` disponibles).

5. **Choix du modele par mesure**, meme phrase, 3 tours :

   | Modele | Mediane |
   |---|---|
   | `gemini-3.1-flash-lite` | **933 ms** |
   | `gemini-3.5-flash-lite` | 1 398 ms |
   | `gemini-flash-latest` | 16 644 ms |
   | `gemini-3.8-flash` | 39 700 ms |

   `gemini-3.1-flash-lite` retenu — un ecart de 40× justifie la mesure plutot que
   l'intuition « prendre le plus recent ».

6. **Premiere execution complete du banc** : echec sur l'etage TTS,
   `400 Unknown model 'pocket-tts'`. Le banc envoyait le **nom du depot Hugging Face**
   alors que l'API attend un alias OpenAI ou un identifiant de moteur. Corrige en `tts-1`
   (resolu vers le moteur actif) dans `bench/voicestudio_bench/config.py`.

7. **Mesure obtenue** (echantillon francais 19,86 s, 2 flux × 3 tours, 6/6 segments) :

   | Etage | Mediane |
   |---|---|
   | Transcription (Nova-3) | 3,80 s |
   | Traduction | 1,81 s |
   | TTS premier octet | 4,41 s |
   | TTS total | 27,14 s |
   | Facteur temps reel | 1,99 |
   | **Premier fragment audible** | **10,55 s** (p90 67,6 s) |

8. **Deux incidents d'exploitation** :
   - **MySQL s'est arrete** en cours de seance (`check-env.sh` → FAIL). Relance avec
     `mysqld --defaults-file=.../my.ini`, verifie : 8.4.3, base `allo` presente.
   - **Fuite de donnees** : `bench/results/` contenait les **transcriptions** et les WAV
     generes ; trois anciens fichiers JSON etaient meme **suivis par Git**, ce qui viole la
     regle non negociable « aucun audio ni texte transcrit stocke ». Fichiers supprimes,
     `bench/results/` ajoute au `.gitignore`.

### Seance 3 — 18/12, 17:00 → 17:30 : perimetre et contrat

1. **Perimetre clarifie** : projet de groupe ; la partie de l'utilisateur est
   « Lead IA & Pipeline (Traduction) » — Deepgram + Gemini + VoiceStudio/PocketTTS, le
   traitement des messages vocaux traduits et le streaming `/ws/tts`. Backend uniquement.

2. **Analyse du backend du groupe** (`files(2)`, FastAPI + Supabase, nom de code `relay`),
   60 fichiers passes au crible :
   - `deepgram` : **aucune occurrence** ;
   - `gemini` : **aucune occurrence** ;
   - `tts` / `/ws/tts` : **aucune occurrence** ;
   - `voicestudio` : present, mais uniquement pour l'enrolement et le consentement ;
   - `translate` : present, mais uniquement comme **comptabilite** d'appel.

   Conclusion : **le module pipeline est entierement a ecrire**, et il doit etre en Python
   pour s'integrer a `relay` (le dossier `api/` en Laravel ne concerne pas ce perimetre).

3. **Contrat extrait** dans `docs/contrat-relay/` (12 fichiers + README) : schema SQL,
   modeles, enumerations, service d'appels, configuration. Contraintes relevees :

   | Contrainte | Valeur |
   |---|---|
   | Langues autorisees | `fr`, `en`, `es` (contrainte SQL `^[a-z]{2,3}$`) |
   | Quota | `MONTHLY_TRANSLATION_QUOTA_SECONDS=1800` |
   | Appels traduits actifs | `MAX_ACTIVE_TRANSLATED_CALLS=1` |
   | Champs a alimenter | `calls.translation_enabled`, `caller_language`, `callee_language` ; `translation_usage(seconds, period)` |
   | Quatre raisons de refus | `not_requested`, `same_language`, `voice_missing`, `quota_exhausted` |

4. **Rapport de perimetre** ecrit : `docs/rapport-perimetre-pipeline-ia.md` (216 lignes),
   avec les etapes A a G, la logique de chacune, les risques et la definition de « termine ».

### Seance 4 — 18/12, 19:30 → 20:30 : ecriture du pipeline

Quatre etapes, dans un ordre impose par les dependances. Aucun commit (demande
explicitement).

#### Etape A — le segmentateur

**Fichier** : `agent/src/allo_agent/pipeline/segmenter.py` (307 lignes) +
`agent/tests/test_segmenter.py` (271 lignes, 25 tests).

**Pourquoi ce module d'abord** : la mesure du banc montre que le TTS coute ~2 s de calcul
par seconde d'audio. Plus le texte envoye est long, plus le premier son arrive tard.
Decouper est le seul gain de latence qui ne coute rien. Et le plan interdit
l'interpretation simultanee : on traduit des segments.

**Decisions de conception** :

- **fonction pure** (ni reseau, ni horloge, ni etat global) → 25 tests en 0,3 s ;
- **entree = transcription cumulative** (pas un delta), comme le fait un moteur de
  reconnaissance vocale ; le module retient ce qu'il a deja emis, donc **un segment n'est
  jamais emis deux fois** ;
- **ponctuation fine** plutot qu'un `split('.')` : abreviations (`M.`, `Dr`, `etc.`),
  initiales (`J. Martin`), decimales (`3.14`), noms de domaine (`exemple.fr`), ellipses,
  suites (`?!`), espagnol inverse (`¿Vienes?`), guillemets fermants separes par une espace
  (`« bonjour ! »`) ;
- **bornage** : fusion des fragments de moins de 12 caracteres (un aller-retour TTS pour
  « Oui. » coute plus qu'il ne rapporte), coupe au-dela de 180 caracteres en **preferant
  une virgule** pour que la synthese respire.

**Verification sur le vrai transcript mesure** :

```
[0]  55 :: Bonjour, je m'appelle Camille et j'habite pres de Lyon.
[1]  69 :: Aujourd'hui, le temps est couvert mais la temperature reste agreable.
[2] 135 :: Je vais prendre le train de neuf heures pour rejoindre mes amis, et nous...
[3]  36 :: Ce texte sert a enregistrer ma voix.
```

Avec une borne a 90 caracteres, la phrase de 135 se coupe exactement a la virgule :
`[2] 64F :: ... pour rejoindre mes amis,` puis `[3] 70 :: et nous mangerons ensemble...`.

#### Etape B — le protocole `/ws/tts`

Le document de specification du moteur disait ce point **non documente**. Il a ete releve
dans le code du moteur installe (`resources/backend/api/routers/tts_stream.py`), puis
verifie par execution.

**Protocole** (detail complet dans `docs/ws-tts-protocole.md`) :

```
-> {"text","voice","language","engine","speed"}
<- {"type":"routing", ...}                    (optionnel)
<- {"type":"start","sample_rate":24000,"channels":1,"format":"pcm16","engine":...}
<- octets PCM16 mono (morceaux ~200 ms)
<- {"type":"done","duration_s","gen_time_s","ttfa_ms","rtf"}
<- {"type":"error","detail"}                 (en cas d'echec)
```

La connexion **reste ouverte** apres `done` : on enchaine les segments sans nouvelle
poignee de main.

**Mesures reelles** (moteur chaud, 3 phrases sur une connexion) :

| Segment | 1er son | Audio produit | `ttfa_ms` moteur | RTF |
|---|---|---|---|---|
| 34 car. | 7,9 s | 3,36 s | 7 903 | 2,34 |
| 60 car. | 11,7 s | 5,12 s | 11 724 | 2,28 |
| 26 car. | 3,7 s | 1,84 s | 3 741 | 2,00 |

Profil clone `demo0001` : 1er son 4,24 s, audio 3,12 s, RTF 1,34.

**Deux constats qui ont change la conception** :

1. **`ttfa_ms` egale le temps de generation complet.** Le moteur n'envoie `start` qu'une
   fois le premier morceau pret, et pour PocketTTS ce morceau arrive apres la synthese de
   toute la phrase. Le WebSocket apporte un **decoupage de la livraison**, pas un demarrage
   anticipe. La seule facon de reduire la latence percue est donc de **raccourcir le texte
   envoye** — ce qui valide l'etape A.
2. **Le demarrage a froid coute ~41 s** (premier appel apres lancement du moteur).

**Fichier** : `agent/src/allo_agent/pipeline/voice_stream.py` (304 lignes) +
`agent/tests/test_voice_stream.py` (252 lignes, 11 tests, faux moteur WebSocket local).

Le client rend des **evenements types** (`RoutingNotice`, `StreamStarted`, `AudioChunk`,
`StreamCompleted`) plutot que des dictionnaires opaques, borne l'attente
(`response_timeout`) pour ne jamais bloquer sur un moteur muet, et normalise toute erreur
de transport en `VoiceStreamError`.

#### Etape C — le worker LiveKit

**Fichiers** : `audio.py` (74), `utterance.py` (228), `transcribe.py` (114),
`translate.py` (161), `flow.py` (230), `worker.py` (320), `__main__.py` (reecrit),
`scripts/e2e_room.py` (144).

**Separation des responsabilites** — c'est le choix structurant :

- `flow.py` contient **le pipeline lui-meme** et ne connait **ni LiveKit ni le reseau** ;
  les trois etages lui sont injectes derriere des protocoles. C'est ce qui rend possible
  100 tests sans aucun service.
- `worker.py` ne fait que du transport : connexion, lecture des pistes, publication.

**Detection d'enonces** (`utterance.py`) : detection d'energie (RMS), pas de VAD neuronal.
Moins precis dans un lieu bruyant, mais aucun modele a charger, donc demarrage instantane et
comportement previsible. Silence de cloture 600 ms, duree minimale 300 ms, maximum 15 s,
amorce conservee 100 ms de chaque cote.

**Traduction** (`translate.py`) : prompt deterministe, construit en un seul endroit et
testable sans reseau. Cinq regles, chacune pour une raison : sortie = traduction seule
(toute phrase de politesse serait prononcee), conservation des noms et des nombres,
conservation de la ponctuation finale (elle pilote l'intonation), texte deja dans la langue
cible rendu inchange, aucune note ni guillemet. `thinkingBudget: 0` pour que la latence
reste celle du modele et non celle d'un raisonnement.

**Transcription** (`transcribe.py`) : appel REST **par enonce complet** plutot qu'en flux
temps reel — le detecteur fournit deja des blocs finis. `punctuate` et `smart_format` sont
demandes explicitement : sans ponctuation, le segmentateur ne peut pas decouper.

**Degradation** : une panne d'etage produit un `SegmentFailure`, l'appel continue. Un
segment en echec n'annule pas les suivants. L'audio deja publie n'est jamais repris.

**Verification de bout en bout reelle** — trois participants dans une vraie salle
`livekit-server --dev` :

| Seance | Evenement |
|---|---|
| 1 | `test : 'AudioFrameEvent' has no attribute 'data'` — **bug du SDK**, tache de fond morte silencieusement |
| 2 | correction, 4 segments traduits, mesures relevees |
| 3 | audio enregistre retranscrit en anglais → traduction exacte confirmee |

Mesures du worker sur ces 4 segments :

| Segment | STT | Traduction | TTS 1er morceau | Caracteres | Audio produit |
|---|---|---|---|---|---|
| 0 | 2 232 ms | 785 ms | 12 816 ms | 55 → 47 | 142 080 o |
| 1 | 2 071 ms | 725 ms | 1 802 ms | 33 → 31 | 96 000 o |
| 2 | 850 ms | 614 ms | 4 457 ms | 132 → 125 | 299 520 o |
| 3 | 1 869 ms | 635 ms | 1 713 ms | 36 → 37 | 111 360 o |

**Preuve du contenu** : l'audio recu par l'auditeur, retranscrit en anglais par Deepgram,
donne la traduction exacte du texte francais d'origine :

> Hello. My name is Camille, and I live near Lyon. Today, the weather is overcast. I am
> going to take the 09:00 train to meet my friends, and we will eat together in a small
> restaurant in the Old Quarter. This text is used to record my voice.

#### Etape D — le lien avec `relay`

**Constat verifie** : le backend du groupe n'expose **aucune route interne pour l'agent**
(seulement `/calls`, `/accept`, `/reject`, `/end`, `/token`, `/languages`, `/me`) et aucun
mecanisme de signature.

**Fichiers** : `pipeline/relay.py` (247 lignes), `tests/test_relay.py` (230 lignes,
15 tests), `tests/test_worker.py` (151 lignes, 5 tests), `docs/relay-api-interne.md`
(111 lignes).

Cote agent, tout est pret et teste :

- `Mission` — ordre de mission type, avec validation (une mission active ne peut pas avoir
  de raison de refus, une raison doit appartenir aux quatre connues) ;
- `RelayClient` — `GET /internal/calls/{id}/mission` et
  `POST /internal/calls/{id}/usage`, avec en-tetes `X-Timestamp` et `X-Signature`
  (HMAC-SHA256 du corps, conformement au plan section 13) ;
- consommation **arrondie a l'entier superieur, minimum 1** : la contrainte en base impose
  `seconds > 0`, une fraction de seconde traduite ne doit pas disparaitre ;
- `NoRelay` — mode sans backend, pour que le developpement ne depende pas du binome.

Comportement de degradation, prouve par test avec une doublure de `rtc.Room` qui echoue si
elle est instanciee :

| Situation | Comportement |
|---|---|
| mission refusee (une des 4 raisons) | **ne se connecte pas**, journalise la raison |
| backend en erreur au demarrage | traite comme un refus (prudent) |
| erreur pendant la declaration | avertissement, l'appel continue |
| mission active sans profil vocal | erreur explicite |
| `RELAY_URL` vide | mode local, avertissement au demarrage |

Le pendant serveur est decrit pas a pas dans `docs/relay-api-interne.md` : les deux routes,
les payloads exacts, le schema de signature, les codes attendus. Le binome peut l'implementer
sans rien changer cote agent.

---

## 3. Inventaire technique complet

### 3.1 Code ecrit (non commite)

| Fichier | Lignes | Role |
|---|---|---|
| `agent/src/allo_agent/pipeline/__init__.py` | 32 | exports publics du paquet |
| `agent/src/allo_agent/pipeline/audio.py` | 74 | PCM16, RMS, decoupage en tranches, WAV |
| `agent/src/allo_agent/pipeline/segmenter.py` | 307 | phrases traduisibles, ponctuation multilingue |
| `agent/src/allo_agent/pipeline/utterance.py` | 228 | detection d'enonces par energie |
| `agent/src/allo_agent/pipeline/transcribe.py` | 114 | Deepgram (REST) |
| `agent/src/allo_agent/pipeline/translate.py` | 161 | Gemini, prompt deterministe |
| `agent/src/allo_agent/pipeline/voice_stream.py` | 304 | WebSocket `/ws/tts`, evenements types |
| `agent/src/allo_agent/pipeline/flow.py` | 230 | enchainement des etages, degradation |
| `agent/src/allo_agent/pipeline/relay.py` | 247 | ordre de mission, consommation, HMAC |
| `agent/src/allo_agent/pipeline/worker.py` | 320 | transport LiveKit |
| `agent/src/allo_agent/__main__.py` | 130 | CLI : `check`, `dev` |
| `agent/src/allo_agent/settings.py` | 66 | configuration, alias, URL WebSocket |
| `agent/scripts/e2e_room.py` | 144 | verification manuelle a trois participants |

Total code : **2 357 lignes**.

### 3.2 Tests

| Fichier | Lignes | Tests | Ce qui est couvert |
|---|---|---|---|
| `test_segmenter.py` | 271 | 25 | decoupage, ponctuation, bornes, cumul |
| `test_audio_utterance.py` | 187 | 15 | RMS, WAV, detection d'enonces |
| `test_stages.py` | 214 | 17 | Deepgram et Gemini (transport simule) |
| `test_voice_stream.py` | 252 | 11 | evenements, erreurs, Bearer, conversation |
| `test_flow.py` | 245 | 12 | enchainement, mesures, degradation |
| `test_relay.py` | 230 | 15 | signature, mission, quota, mode local |
| `test_worker.py` | 151 | 5 | refus avant connexion, resolution de mission |

Total : **100 tests**, 1 550 lignes de test, execution complete en **6,2 s**, sans reseau,
sans modele, sans base.

A cela s'ajoutent les 4 tests PHP de `api/tests/` (dont les 2 de non-regression 401).

### 3.3 Documentation produite

| Fichier | Lignes | Contenu |
|---|---|---|
| `docs/ws-tts-protocole.md` | 107 | protocole releve dans le source + mesures |
| `docs/agent-worker.md` | 120 | architecture, fichiers, verification reelle |
| `docs/relay-api-interne.md` | 111 | contrat a implementer cote backend |
| `docs/rapport-perimetre-pipeline-ia.md` | 216 | perimetre, etapes A-G, DoD |
| `docs/contrat-relay/` | 12 fichiers | extrait du backend du groupe (reference) |
| `docs/rapport-complet.md` | ce document | tracabilite |

---

## 4. Toutes les mesures, avec leur contexte

Aucune de ces valeurs n'est estimee : toutes viennent d'executions reelles.

### 4.1 Latence du modele de traduction (choix par mesure)

| Modele | Mediane sur 3 tours |
|---|---|
| `gemini-3.1-flash-lite` | **933 ms** (retenu) |
| `gemini-3.5-flash-lite` | 1 398 ms |
| `gemini-flash-latest` | 16 644 ms |
| `gemini-3.8-flash` | 39 700 ms |

### 4.2 Chaine complete par le banc (`bench/`, REST, 6/6 segments)

| Etage | Mediane |
|---|---|
| Transcription | 3,80 s |
| Traduction | 1,81 s |
| TTS premier octet | 4,41 s |
| TTS total | 27,14 s |
| Facteur temps reel | 1,99 |
| Premier fragment audible | 10,55 s (p90 67,6 s) |

### 4.3 Synthese en flux (`/ws/tts`, moteur chaud)

| Cas | 1er son | Audio | RTF |
|---|---|---|---|
| catalogue `cosette`, 34 car. | 7,9 s | 3,36 s | 2,34 |
| catalogue `cosette`, 60 car. | 11,7 s | 5,12 s | 2,28 |
| catalogue `cosette`, 26 car. | 3,7 s | 1,84 s | 2,00 |
| profil clone `demo0001`, 38 car. | 4,24 s | 3,12 s | 1,34 |

Demarrage a froid du moteur de streaming : **~41 s**.
Demarrage a froid du moteur (mesure anterieure, HTTP) : **~67 s**.

### 4.4 Chaine complete par le worker (LiveKit, 4 segments)

| Segment | STT | Traduction | TTS 1er morceau | Caracteres | Audio |
|---|---|---|---|---|---|
| 0 | 2 232 ms | 785 ms | 12 816 ms | 55 -> 47 | 142 080 o |
| 1 | 2 071 ms | 725 ms | 1 802 ms | 33 -> 31 | 96 000 o |
| 2 | 850 ms | 614 ms | 4 457 ms | 132 -> 125 | 299 520 o |
| 3 | 1 869 ms | 635 ms | 1 713 ms | 36 -> 37 | 111 360 o |

Le TTS domine partout : c'est le seul etage dont le temps depasse celui de l'audio produit.

---

## 5. Tous les bugs trouves et corriges

Huit bugs, dont quatre qu'aucun test unitaire ne pouvait attraper.

| # | Bug | Cause reelle | Correctif | Preuve |
|---|---|---|---|---|
| 1 | `/api/*` non authentifie renvoyait **500** au lieu de 401 | Laravel 11+ enregistre `redirectGuestsTo(fn () => route('login'))` ; la route n'existe pas | `redirectGuestsTo` renvoyant `null` sur `api/*` | test qui echoue sans le correctif |
| 2 | Banc : `400 Unknown model 'pocket-tts'` | le banc envoyait le nom du depot Hugging Face au lieu d'un id de moteur | alias `tts-1` par defaut | banc complet 6/6 |
| 3 | `min_chars` laissait passer une toux de 150 ms | la duree mesuree incluait le silence de cloture | compteur `speech_samples` separe + rognage du silence final | test dedie |
| 4 | Une phrase finissant **au-dela** de `max_chars` n'etait jamais coupee | la regle de borne n'etait testee qu'en l'absence de ponctuation | verification `cut > max_chars` apres recherche de frontiere | test dedie |
| 5 | Tache de lecture LiveKit mourrait silencieusement | `rtc.AudioStream` rend des `AudioFrameEvent`, l'image est dans `.frame` | `evenement.frame.data` | integration reelle (aucune traduction) |
| 6 | L'auditeur de verification enregistrait aussi le micro de l'appelant | filtre d'identite absent | ignorer le participant `appelant` | fichier de controle coherent |
| 7 | Message d'exploitation invisible dans les journaux | `print` bufferise, perdu a l'arret du processus | passe au `logger` | relance, message present |
| 8 | Mode local : `call_id` toujours `"local"` | valeur figee dans `NoRelay` | `dataclasses.replace` avec l'identifiant demande | test dedie |

Les bugs 5 et 6 sont la justification de garder `scripts/e2e_room.py` : **une exception dans
une tache asyncio de fond ne remonte pas**, seul un essai reel la montre.

---

## 6. Decisions techniques prises, et pourquoi

| # | Decision | Raison |
|---|---|---|
| 1 | Moteur **PocketTTS** installe et active (a la place d'OmniVoice) | c'est le moteur prevu par le plan (D4) ; cloning + CPU |
| 2 | Licence moteur acceptee par l'API locale, pas par l'interface | l'interface graphique n'est pas pilotable depuis le terminal ; l'appel est reversible |
| 3 | **Ne pas modifier** le code du moteur (AGPL-3.0) | regle du projet ; il a ete **lu** pour relever le protocole |
| 4 | `ttfa_ms` mesure plutot que suppose | le moteur ne demarre pas plus tot qu'il ne genere ; cela a change la strategie de latence |
| 5 | Modele de traduction choisi **par mesure** (933 ms contre 39,7 s) | un ecart de 40x ne se devine pas |
| 6 | Decoupage en **phrases**, pas en mots | le plan interdit le simultane ; le TTS est le goulot, donc raccourcir le texte est le levier |
| 7 | Detection d'enonces par **energie**, pas VAD neuronal | zero modele a charger, demarrage instantane, comportement previsible ; suffisant en prototype |
| 8 | Transcription **par enonce complet**, pas en flux | le detecteur fournit deja des blocs finis ; evite un second etat de flux |
| 9 | `flow.py` **sans LiveKit ni reseau**, etages injectes | permet 100 tests sans service ; un etage remplacable sans toucher le pipeline |
| 10 | Un worker **par sens** de traduction | plus simple qu'un agent bidirectionnel, et aligne sur `MAX_ACTIVE_TRANSLATED_CALLS=1` |
| 11 | Refus de `relay` = **aucune connexion** (pas de piste publiee) | l'audio original continue de passer : degradation, pas rupture |
| 12 | Usage declare **apres chaque enonce**, pas en fin d'appel | un appel coupe ne doit pas effacer la consommation |
| 13 | `seconds` arrondi **au superieur, minimum 1** | contrainte `seconds > 0` en base ; une fraction traduite ne doit pas disparaitre |
| 14 | Alias de variables plutot que renommage | le tableau fourni aurait casse l'agent et Docker ; les deux noms marchent |
| 15 | Aucun commit du code du pipeline | demande explicite de l'utilisateur |

---

## 7. Securite et confidentialite

### 7.1 Ce qui a ete applique

| Regle du plan | Etat |
|---|---|
| Aucun audio ni texte transcrit stocke | applique : profils de test supprimes, fichiers de verification effaces |
| `bench/results/` hors Git | applique : 3 anciens JSON (avec transcriptions) supprimes, dossier dans `.gitignore` |
| VoiceStudio jamais expose | applique : `127.0.0.1:3900` uniquement ; `OMNIVOICE_API_KEY` posee au niveau utilisateur |
| Secrets uniquement dans les `.env` | applique : les 4 `.env` sont ignores par Git (verifie) |
| Internal API signee HMAC | implemente cote agent (`X-Timestamp` + `X-Signature`) |
| Jetons LiveKit courts et limites | applique : `room_join` sur une seule salle, identite imposee |

### 7.2 Points ouverts, a traiter avant toute mise en ligne

1. **Cles passees en clair** dans la conversation et dans des captures d'ecran : Deepgram et
   Gemini a regenerer (2 clics par console). `INTERNAL_API_SECRET` egalement.
2. **Trois anciens `bench/results/*.json` restent dans l'historique Git** (avec leurs
   transcriptions). Les supprimer exige une reecriture d'historique : non fait, a decider.
3. **La cle VoiceStudio n'est pas encore active dans l'app** : la variable est posee mais
   l'application tourne depuis avant, donc elle ne l'a pas lue. Un redemarrage suffit ; rien
   n'est casse entre-temps, car le loopback est exempte.
4. **`http://` en clair** entre les composants : acceptable sur une seule machine, a
   remplacer par TLS ou Tailscale des que le moteur quitte `127.0.0.1`.

---

## 8. Limites connues

| Limite | Detail |
|---|---|
| **Latence** | 10,55 s au premier fragment pour 1,2 s vises. Cause : TTS CPU avec clonage (RTF ~2) |
| **Demarrage a froid** | ~41 s au premier appel apres lancement du moteur |
| **Bout en bout incomplet** | le streaming ne demarre pas plus tot que la generation complete de la phrase |
| **Deux backends metier** | `relay` (FastAPI + Supabase) et `api/` (Laravel + MySQL) coexistent, ce que la decision D1 ne prevoyait pas |
| **Quota non applique** | les routes internes de `relay` n'existent pas ; le worker tourne en mode local |
| **Un seul sens a la fois** | le lancement simultane de deux workers n'est pas outille |
| **VAD par energie** | sensible au bruit ambiant ; un lieu bruyant coupera mal les enonces |
| **Pas de TLS** | tout circule en clair sur la machine |

---

## 9. Comment verifier soi-meme

```bash
# 1. Tests automatises (aucun service requis)
cd agent && uv run pytest tests/ -v

# 2. Configuration complete
uv run python -m allo_agent check

# 3. Etat de la machine (0 FAIL attendu)
./scripts/check-env.sh

# 4. Chaine complete en conditions reelles
../tools/livekit/livekit-server.exe --dev                                  # terminal 1
uv run python -m allo_agent dev --room demo --from fr --to en --voice cosette   # terminal 2
uv run python scripts/e2e_room.py demo ../bench/samples/fr_ref_16k.wav sortie.wav --duree 60  # terminal 3

# 5. Ecouter / verifier le resultat
#    sortie.wav contient la traduction anglaise
```

---

## 10. Etat du depot

**Branche** : `voice-translation`.

**Commits de la periode** :

| Commit | Date | Objet |
|---|---|---|
| `02ea146` | 17/12 11:36 | socle phase 0 (pre-existant) |
| `54cc78f` | 17/12 11:38 | etat des lieux initial |
| `dc62ae0` | 17/12 20:15 | PocketTTS installe, licence acceptee |
| `6557545` | 17/12 20:24 | 401 JSON + test de non-regression |
| `6fa1ba4` | 17/12 23:59 | clonage debloque (jeton HF) |
| `46d5100` | 18/12 00:07 | alias de variables + mapping des 4 `.env` |
| `9226ce4` | 18/12 00:26 | correction du banc + premiere mesure complete |
| `abb8fe0` | 18/12 17:14 | *first config* (commit de l'utilisateur) |
| `af3cff3` | 18/12 17:21 | contrat relay extrait |
| `d31a33f` | 18/12 17:30 | rapport de perimetre |

**Non commite** (a relire avant validation) :

```
 M agent/pyproject.toml          (pytest, pytest-asyncio, config pytest)
 M agent/src/allo_agent/__main__.py
 M agent/src/allo_agent/settings.py
 M agent/uv.lock
?? agent/scripts/
?? agent/src/allo_agent/pipeline/
?? agent/tests/
?? docs/agent-worker.md
?? docs/relay-api-interne.md
?? docs/ws-tts-protocole.md
?? docs/rapport-complet.md
```

**Aucun push** effectue.

---

## 11. Prochaines etapes, par ordre de valeur

1. **Trancher sur le goulot TTS** — c'est le seul point qui empeche le produit d'exister :
   - mesurer `kittentts` sur la meme phrase (comparaison chiffree, CPU, ~80 Mo) ;
   - prechauffer le moteur au demarrage (supprime les 41 s a froid) ;
   - tester un cache d'empreinte vocale (le plan le demande, jamais verifie) ;
   - si rien ne suffit : GPU, ou seuil degrade documente avec l'equipe.
2. **Faire implementer les deux routes internes** par le binome `relay`
   (`docs/relay-api-interne.md`), puis renseigner `RELAY_URL`.
3. **Outiller le double sens** : deux workers par appel, avec les langues inversees.
4. **Ecrire `docs/decision-bench.md`** — livrable attendu par le plan pour cloturer la
   phase 1 : les chiffres existent deja dans ce rapport et dans `docs/agent-worker.md`.
5. **Regenerer les cles** exposees en clair, et decider du sort de l'historique Git.
6. **Verrouiller completement VoiceStudio** : redemarrer l'app pour lire
   `OMNIVOICE_API_KEY`, puis verifier qu'un client non local est refuse.

---

## 12. Corrections apres revue (18/12, apres verdict « bonne base, non termine »)

La revue a identifie quatre points concrets. Trois sont corriges et verifies, le quatrieme
est mesure et documente — il releve d'une decision d'equipe, pas d'une correction de code.

### 12.1 BUG CRITIQUE — une traduction vide faisait prononcer le texte source

**Constat de la revue** : « si Gemini renvoie une traduction vide, le code peut faire
prononcer le texte original dans la langue source avec la voix de synthese ».

**Verifie et confirme**. `translate.py` contenait :

```python
return self._extract(reponse.json()) or contenu   # <= renvoie la SOURCE si vide
```

Pire : un test verrouillait ce defaut (`test_reponse_gemini_vide_rend_le_texte_origine`
affirmait que le resultat devait etre `"Bonjour."`). Le garde-fou de `flow.py`
(`if not traduit.strip()`) etait donc du **code mort** : `translate()` ne rendait jamais
une chaine vide.

**Consequence reelle** : le destinataire entendait du francais avec une voix clonee, dans
son propre appel. Plus dangereux qu'un silence, parce que cela ressemble a un
fonctionnement normal.

**Correctif** : deux refus explicites, qui remontent en `TranslationError` puis en
`SegmentFailure` (donc **aucun audio** n'est publie) :

| Cas | Traitement |
|---|---|
| reponse vide ou blanche | `TranslationError("traduction vide ...")` |
| modele qui recopie la source (>= 24 caracteres) | `TranslationError("traduction inchangee ...")` |
| texte court identique (nom propre, sigle) | accepte (seuil de longueur) |

Le seuil est reglable (`refuse_identical_over`), donc desactivable si un cas legitime se
presente. Trois tests remplacent celui qui verrouillait le bug, dont un qui verifie qu'un
mot propre court reste accepte.

**Preuve** : les deux tests echouaient avant le correctif (`DID NOT RAISE`), ils passent
apres.

### 12.2 Le parcours note vocale (chat) est construit et verifie

**Constat de la revue** : « le parcours complet d'une note vocale de chat reste a confirmer
ou a construire ».

**Construit** : `pipeline/voice_note.py` + `tests/test_voice_note.py` (7 tests) + commande
CLI. Le coeur du traitement est **le meme** que pour l'appel (meme `TranslationPipeline`)
— seule l'enveloppe change :

| | appel live | note vocale |
|---|---|---|
| entree | flux continu, decoupe par silence | fichier deja complet |
| sortie | morceaux publies aussitot | fichier assemble |
| echec | on degrade, l'appel continue | on peut refuser et le dire |

```bash
uv run python -m allo_agent note --file note_fr.wav --out note_en.wav --from fr --to en --voice cosette
```

**Verifie en reel** (moteur demarre, cles reelles) :

```
note : 19.9 s a 16000 Hz
4/4 segments | 14.56 s d'audio | 79527 ms -> ../var/note-en.wav
```

Puis controle du contenu : la sortie retranscrite en anglais donne la traduction exacte du
francais d'origine. Aucun audio conserve apres verification.

Ce qui reste hors de ce module, volontairement : le **stockage et la livraison au
destinataire** appartiennent a `relay`. Notre part est la transformation audio.

### 12.3 Le mode sans quota ne peut plus s'activer par oubli

**Constat de la revue** : « le mode sans backend peut lancer la traduction sans appliquer
de quota ».

**Corrige : ferme par defaut.** Construire un worker sans backend de quota leve maintenant
une erreur, sauf demande explicite :

```
ValueError: aucun backend de quota : fournir relay=... ou allow_without_quota=True
```

En ligne de commande, il faut le drapeau `--sans-quota`, et le worker journalise alors un
avertissement a chaque demarrage :

```
WARNING AUCUN QUOTA VERIFIE : mode local (ni consentement, ni quota). Essai uniquement.
```

Un oubli de configuration ne peut donc plus produire un appel traduit sans consentement ni
quota. Test dedie ajoute.

### 12.4 Latence — mesure du plancher, et conclusion

**Constat de la revue** : 10,55 s avant le premier son, loin de la cible.

Mesure complementaire, moteur chaud, 3 tours par longueur, timbre du catalogue :

| Longueur du segment | 1er son (mediane) | Audio produit |
|---|---|---|
| 15 caracteres (3 mots) | **3 127 ms** | 1,44 s |
| 30 caracteres | 5 292 ms | 2,56 s |
| 75 caracteres | 8 614 ms | 4,40 s |

**Ce que cela demontre** : il existe un **cout fixe d'environ 1,8 a 2 s** par requete de
synthese, plus environ **90 ms par caractere**. Une phrase de trois mots coute deja 3,1 s.

**La cible de 1,2 s est donc structurellement inatteignable** avec PocketTTS sur CPU avec
clonage, quelle que soit la finesse du decoupage : le plancher est au-dessus de la cible.
Ce n'est pas un defaut du pipeline, c'est une limite du couple moteur/materiel.

Deux ameliorations concretes ont ete apportees :

1. **Prechauffage du moteur** au demarrage du worker (synthese d'une phrase vide de sens,
   audio jete). Il absorbe les ~41 s de chargement a froid : mesure **771 ms** a chaud.
   Desactivable par `--sans-prechauffage`.
2. **Borne de segment reglable** (`--segment-chars`, 60 par defaut pour les appels, 180
   pour les notes), qui permet de regler le compromis sans toucher au code.

**Decision qui reste a l'equipe** (aucune ligne de code ne peut la remplacer) :

| Option | Effet | Cout |
|---|---|---|
| GPU (OmniVoice ou autre) | RTF proche de 0,1 -> cible atteignable | materiel ou location |
| Seuil degrade documente (3 a 5 s) | produit utilisable, conversation hachée | acceptation explicite |
| Autre moteur | depend du moteur ; `kittentts` est anglais seulement | incompatible fr/es |

Recommandation, appuyee sur les chiffres : si le seuil doit tenir, c'est le GPU qu'il faut,
pas un reglage. Si le GPU n'est pas disponible, fixer le seuil a 4 s et segmenter a 60
caracteres, puis documenter ce choix dans `docs/decision-bench.md`.

### 12.5 Etat apres corrections

| Controle | Resultat |
|---|---|
| Tests automatises | **110 passes** (contre 100 avant revue) |
| Bug traduction vide | corrige, prouve discriminant |
| Note vocale | construit, verifie sur audio reel |
| Mode sans quota | ferme par defaut, teste |
| Latence | mesuree, plancher etabli, decision documentee |
| Commit | **aucun** (inchange) |
