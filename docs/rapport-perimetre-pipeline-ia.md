# Rapport de perimetre — Lead IA & Pipeline (Traduction)

Date : 18/12/2026. Etat constate par execution, pas par lecture.

---

## 1. Ta mission, en une phrase

Faire parler deux personnes qui ne partagent pas la langue : l'audio de l'un est
**transcrit** (Deepgram), **traduit** (Gemini), puis **resynthetise avec le timbre du
locuteur** (VoiceStudio/PocketTTS) et diffuse a l'autre. Le tout **segment par segment**
(une proposition ou une phrase), jamais en interpretation simultanee, avec des latences
mesurees et un quota respecte.

Tu ne livres pas un ecran : tu livres un **service**. Le mobile (autre binome) et le
backend metier `relay` (autre binome) t'appellent.

---

## 2. Ou tu t'inseres : les trois briques et qui parle a qui

```
  Mobile A ──audio──┐
                    ├─► LiveKit (transport WebRTC) ──► TON MODULE (Python)
  Mobile B ──audio──┘                                      │
                                                          ├─ Deepgram  (STT)
                                                          ├─ Gemini    (traduction)
                                                          └─ VoiceStudio (clonage + TTS)
                                                          │
                                    ┌─────────────────────┴──────────────┐
                                    ▼                                    ▼
                            Relay (FastAPI+Supabase)              LiveKit
                     appels, quotas, langues, consentements   publication piste traduite
```

- **`relay`** possede la verite metier : existe-t-il un appel ? les deux ont-ils un profil
  vocal pret ? reste-t-il du quota ? Il te dit « traduis de fr vers en pour cet appel ».
- **Ton module** possede l'audio : il ecoute, transcrit, traduit, synthetise, publie.
- **Tu n'ecris pas** dans `relay` les comptes, contacts, appels. Tu lui **remontes** la
  consommation (secondes traduites) et tes metriques.

**Consequence importante** : ton module doit vivre en **Python**, dans le monde de
`relay`. Le dossier `api/` (Laravel) de ce depot **ne concerne pas ton perimetre**.

---

## 3. Ce qui est DEJA FAIT (verifie par execution)

| # | Element | Preuve |
|---|---|---|
| 1 | VoiceStudio 0.6.1 repond, moteur **PocketTTS** installe, licence acceptee, **actif** | `GET /health` = `{"engine":"pockettts"}` |
| 2 | **Clonage vocal operationnel** | `POST /v1/audio/speech` avec profil clone = 200, WAV 24 kHz mono valide |
| 3 | 3 cles configurees et **testees une par une** | Deepgram 200 (transcription FR correcte), Gemini 200, VoiceStudio 64 hex identique dans 4 `.env` |
| 4 | Modele de traduction choisi **par mesure** | `gemini-3.1-flash-lite` 933 ms mediane ; 3.5-flash-lite 1398 ms ; flash-latest 16,6 s ; 3.8-flash 39,7 s |
| 5 | **Chaine complete mesuree** de bout en bout | `bench/` : 6/6 segments, profil purge (DELETE 200) |
| 6 | Les trois etages sont **deja ecrits** et reutilisables | `bench/voicestudio_bench/stages.py` : `transcribe`, `translate`, `synthesize`, `create_profile`, `add_consent`, `delete_profile` |
| 7 | Contrat du backend groupe extrait et documente | `docs/contrat-relay/` (12 fichiers + README) |
| 8 | Squelette agent + verification de configuration | `python -m allo_agent check` = « configuration complete » |
| 9 | Deux bugs corriges | modele TTS `pocket-tts` -> alias `tts-1` ; `/api/*` 500 -> 401 JSON |

### Les chiffres a retenir (mediane, echantillon FR de 19,86 s)

| Etage | Temps |
|---|---|
| Deepgram Nova-3 (transcription complete du fichier) | 3,80 s |
| Gemini (traduction) | 1,81 s |
| TTS : premier octet | 4,41 s |
| TTS : total | 27,14 s |
| **Premier fragment audible, bout en bout** | **10,55 s** (p90 67,6 s) |
| Facteur temps reel du TTS | **1,99** |

**Lecture honnete de ces chiffres** : ce n'est pas la faute du cablage, c'est la machine.
Le TTS CPU avec clonage demande ~2 s de calcul par seconde d'audio produite. Le premier
appel a froid coute ~67 s (chargement des poids).

---

## 4. Ce qui RESTE, et la logique de chaque morceau

Par ordre de dependance : chaque ligne suppose la precedente faite.

### Etape A — Le segmentateur (petit, mais tout en depend)

**Quoi** : decouper le flux de transcription en unites traduisibles (fin de phrase ou
proposition), avec un texte stable par segment.

**Logique** : le plan interdit l'interpretation simultanee et impose le segment. Et la
mesure le confirme : plus le texte envoye au TTS est long, plus le premier son arrive tard
(27 s de synthese pour 20 s d'audio). Decouper en phrases courtes est **la seule facon
gratuite** d'ameliorer la latence percue. Sans segmentateur, tout le reste est fausse.

**Fini quand** : une fonction pure, testee (ponctuation FR/EN/ES, chiffres, sigles), qui
sort des segments de longueur bornee.

### Etape B — Le streaming de synthese via `/ws/tts`

**Quoi** : synthetiser par WebSocket au lieu d'un POST unique.

**Logique** : le spec VoiceStudio est explicite — `stream=true` **n'existe pas** sur
`/v1/audio/speech` ; le flux continu passe par **`/ws/tts`**, rendu phrase par phrase.
Aujourd'hui le banc utilise le POST simple : on ne peut donc pas publier l'audio pendant
que la suite se calcule.

**Fini quand** : l'audio du segment N est publie avant que le segment N+1 soit synthetise.

### Etape C — Le worker temps reel (phase 6 du plan)

**Quoi** : un participant LiveKit qui ecoute la piste de l'appelant, lance A -> B -> C,
et publie sur la piste traduite.

**Logique** : c'est le coeur du produit. Aujourd'hui `python -m allo_agent dev` echoue
volontairement : le worker n'existe pas. Les etages existent deja dans `bench/`, il
« suffit » de les brancher sur le flux LiveKit au lieu d'un fichier.

**Fini quand** : deux clients de test connectes a `livekit-server --dev` s'entendent
traduits, sans coupure, avec un seul flux actif.

### Etape D — Le lien avec `relay` (quota, limites, replis)

**Quoi** : avant de traduire, interroger `relay` ; apres, lui remonter les secondes.

**Logique** : `relay` tient `translation_usage(seconds, period)` avec
`MONTHLY_TRANSLATION_QUOTA_SECONDS=1800` et `MAX_ACTIVE_TRANSLATED_CALLS=1`. Si ton module
ne remonte rien, le quota n'existe pas et un utilisateur peut consommer sans limite. A
l'inverse, si tu ne lis pas son verdict, tu traduis des appels qui ne devraient pas l'etre.

**Les 4 cas ou la traduction demarre desactivee — sans erreur** :
`not_requested` (pas demande), `same_language` (memes langues), `voice_missing` (profil
vocal pas pret), `quota_exhausted` (quota epuise). Dans ces cas, **l'audio original doit
continuer de passer** : on degrade, on ne casse pas.

**Fini quand** : un appel sans profil vocal ne fait aucune erreur, et les secondes
apparaissent en base apres l'appel.

### Etape E — Les metriques par etage

**Quoi** : ecrire `call_metrics` : `stt_final_ms`, `mt_first_token_ms`, `tts_first_chunk_ms`,
`e2e_ms`, `chars_in`, `chars_out` — **aucun texte**.

**Logique** : sans ces chiffres, on ne peut pas prouver que le seuil est tenu, ni dire a
l'equipe mobile si l'indicateur « Traduction en cours... » doit s'afficher 1 s ou 10 s. Et
le plan impose de ne stocker aucun texte : on mesure des millisecondes et des longueurs.

**Fini quand** : une ligne de `call_metrics` par utterance, sans contenu linguistique.

### Etape F — Robustesse et cout a froid

**Quoi** : prechauffer le moteur, mettre en cache l'empreinte vocale, definir le
comportement en cas d'echec d'un etage.

**Logique** : 67 s a froid signifierait 67 s de silence au premier appel de la journee —
inacceptable en production. Et si Gemini tombe, il faut continuer en audio original
plutot que couper la conversation.

**Fini quand** : un premier appel apres demarrage ne depasse pas le seuil mesure, et une
panne simulee de chaque etage degrade proprement.

### Etape G — Tests et non-regression

**Quoi** : tests unitaires du segmentateur et du client VoiceStudio, plus un test
d'integration avec un faux `relay`.

**Logique** : tu vas toucher du temps reel ; sans test, chaque modification se verifie a
la main avec deux telephones. C'est intenable et c'est la cause n°1 des regressions
audio.

**Fini quand** : `pytest` passe et couvre les 4 cas de repli + le decoupage.

---

## 5. Le contrat technique exact (a ne pas negocier)

| Contrainte | Valeur | Source |
|---|---|---|
| Langues autorisees | `fr`, `en`, `es` | contrainte SQL `^[a-z]{2,3}$` + insert `languages` |
| Quota | 1800 s / mois / compte | `MONTHLY_TRANSLATION_QUOTA_SECONDS` |
| Appels traduits simultanes | 1 par utilisateur | `MAX_ACTIVE_TRANSLATED_CALLS` |
| A remplir dans `calls` | `translation_enabled`, `caller_language`, `callee_language` | schema SQL |
| A remplir dans `translation_usage` | `user_id`, `call_id`, `seconds > 0`, `period` (1er du mois UTC) | schema SQL |
| Statuts de profil vocal | `pending`, `active`, `revoked` | `enums.py` |
| Aucun audio ni texte stocke | regle non negociable | plan §13 |
| VoiceStudio jamais expose | `127.0.0.1:3900` seulement | plan §13 |

Format de sortie audio : **PCM 24 kHz mono** (verifie sur le moteur actif).

---

## 6. Risques et decisions a remonter a l'equipe

1. **Deux backends metier.** `relay` = FastAPI + Supabase ; `api/` = Laravel + MySQL.
   La decision D1 du plan ne prevoyait qu'un seul backend. Il faut trancher : ton module
   parle a `relay`, donc `api/` est hors jeu pour ton perimetre.
2. **Le seuil du plan n'est pas tenable sur CPU avec clonage** (10,55 s contre 1,2 s).
   Soit on accepte un seuil degrade et on le documente, soit on passe le TTS sur GPU, soit
   on change de moteur. C'est un choix d'equipe, pas une decision d'implementation.
3. **`/ws/tts` n'est pas documente** dans les pages du spec (« Format des messages non
   detaille »). Il faut le sonder experimentalement avant de batir dessus.
4. **Le cache d'empreinte vocale** (meme profil, deux requetes) n'a pas ete teste : sans
   lui, le timbre est recalcule a chaque segment, ce qui peut expliquer une partie de la
   lenteur.
5. **Secrets deja manipules en clair** dans les echanges : a regenerer avant toute mise en
   ligne.

---

## 7. Definition of done de ton perimetre

1. Deux clients de test se parlent, chacun entend la voix de l'autre dans **sa** langue.
2. Premier fragment traduit : **mesure, stable, et le seuil est celui que l'equipe a choisi**
   — pas un seuil implicite.
3. Deux flux simultanes tiennent sans coupure (le plan demande 2, le quota en autorise 1
   par utilisateur : il faut clarifier ce point).
4. Les secondes consommees apparaissent dans `translation_usage`.
5. Un appel sans profil vocal pret, ou quota epuise, **continue en audio original**.
6. Aucun audio, aucune transcription en base ni dans les journaux.
7. `pytest` couvre segmentateur, client VoiceStudio et les 4 replis.
