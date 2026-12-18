# Worker de traduction LiveKit — architecture et verification

Date : 18/12/2026. Etat : le pipeline tourne de bout en bout dans une vraie salle LiveKit.

## Vue d'ensemble

```
appelant ──piste micro──► LiveKit ──► WORKER ──► piste "translated" ──► auditeur
                                        │
                                        ├─ utterance.py    : coupe en enonces (RMS)
                                        ├─ transcribe.py   : Deepgram nova-3 (REST)
                                        ├─ segmenter.py    : phrases traduisibles
                                        ├─ translate.py    : Gemini flash-lite
                                        └─ voice_stream.py : PocketTTS via /ws/tts
```

Un worker traduit **un seul sens** (A -> B). Pour un appel traduit dans les deux sens, on
en lance deux, avec des couples de langues inverses. C'est plus simple a raisonner qu'un
agent bidirectionnel et cela colle au quota du backend (`MAX_ACTIVE_TRANSLATED_CALLS`).

## Repartition des fichiers

| Fichier | Role | Teste par |
|---|---|---|
| `pipeline/segmenter.py` | decoupe le texte en phrases traduisibles | `tests/test_segmenter.py` (25) |
| `pipeline/utterance.py` | coupe le flux audio en enonces | `tests/test_audio_utterance.py` |
| `pipeline/audio.py` | PCM16, RMS, WAV | idem |
| `pipeline/transcribe.py` | Deepgram, appel HTTP | `tests/test_stages.py` (transport simule) |
| `pipeline/translate.py` | Gemini, prompt deterministe | idem |
| `pipeline/voice_stream.py` | WebSocket `/ws/tts` | `tests/test_voice_stream.py` (11) |
| `pipeline/flow.py` | enchainement des etages, degradation | `tests/test_flow.py` (12) |
| `pipeline/relay.py` | ordre de mission et consommation du quota | `tests/test_relay.py` (15) |
| `pipeline/worker.py` | transport LiveKit uniquement | `tests/test_worker.py` (5) + integration reelle |
| `scripts/e2e_room.py` | verification manuelle a trois participants | manuel |

`flow.py` ne connait ni LiveKit ni le reseau : les trois etages lui sont injectes derriere
des protocoles. C'est ce qui permet de tester tout l'enchainement sans modele ni service.

## Lancer

```bash
# 1. serveur local
tools/livekit/livekit-server.exe --dev

# 2. worker (un par sens de traduction)
cd agent
uv run python -m allo_agent dev --room demo-salle --from fr --to en --voice cosette

# 3. verification manuelle : appelant + auditeur
uv run python scripts/e2e_room.py demo-salle ../bench/samples/fr_ref_16k.wav sortie.wav --duree 70
```

`--voice` accepte un identifiant de profil clone (ex. `402d812e`) ou un timbre du
catalogue (`cosette`, `marius`, ...).

## Verification de bout en bout (18/12/2026)

Echantillon francais de 19,86 s publie par un client, traduit vers l'anglais, enregistre
par un troisieme participant. Mesures relevees dans les journaux du worker :

| Segment | STT | Traduction | TTS 1er morceau | Caracteres | Audio produit |
|---|---|---|---|---|---|
| 0 | 2 232 ms | 785 ms | 12 816 ms | 55 -> 47 | 142 080 o |
| 1 | 2 071 ms | 725 ms | 1 802 ms | 33 -> 31 | 96 000 o |
| 2 | 850 ms | 614 ms | 4 457 ms | 132 -> 125 | 299 520 o |
| 3 | 1 869 ms | 635 ms | 1 713 ms | 36 -> 37 | 111 360 o |

**Preuve du contenu** : l'audio enregistre par l'auditeur, retranscrit en anglais, donne
la traduction exacte du texte francais d'origine :

> Hello. My name is Camille, and I live near Lyon. Today, the weather is overcast. I am
> going to take the 09:00 train to meet my friends, and we will eat together in a small
> restaurant in the Old Quarter. This text is used to record my voice.

## Deux bugs trouves par l'integration reelle

Les tests unitaires ne pouvaient pas les voir ; ils viennent du SDK LiveKit :

1. `rtc.AudioStream` rend des `AudioFrameEvent`, pas des `AudioFrame` : l'image est dans
   `.frame`. Avec `frame.data`, la tache de lecture mourait silencieusement (exception
   dans une tache asyncio non attendue) et plus rien n'etait traduit.
2. Egalement corrige : l'auditeur de verification enregistrait aussi le micro de
   l'appelant, ce qui melangeait les deux pistes dans le fichier de controle.

Le premier point justifie a lui seul de garder `scripts/e2e_room.py` : une erreur dans une
tache de fond ne remonte pas, seul un test reel la montre.

## Quota et consentement (fait cote agent)

Le worker demande son **ordre de mission** avant toute connexion, et declare la
consommation apres chaque enonce. Les quatre refus (`not_requested`, `same_language`,
`voice_missing`, `quota_exhausted`) laissent passer l'audio original : le worker ne publie
simplement aucune piste.

**Il manque le pendant serveur** : `relay` n'expose encore aucune route interne. Le contrat
precis a implementer est decrit dans `docs/relay-api-interne.md`. En attendant,
`RELAY_URL` vide = mode local (aucun quota verifie), signale par un avertissement au
demarrage.

## Ce qui reste

1. **Les routes internes cote `relay`** : `GET /internal/calls/{id}/mission` et
   `POST /internal/calls/{id}/usage`, avec verification de signature (voir le document
   dedie). Rien a changer cote agent quand elles existeront.
2. **Prechauffage** : le premier appel apres demarrage coute ~41 s (chargement du moteur).
3. **Latence** : le premier segment a mis 12,8 s jusqu'au premier son. Le TTS CPU avec
   clonage reste le goulot (RTF ~2). Le decoupage aide ; le GPU trancherait.
4. **Deux sens** : un worker par sens. Le lancement double et le partage de salle ne sont
   pas encore outilles.

## Lancer sans backend

```bash
cd agent
uv run python -m allo_agent dev --room demo-salle --from fr --to en --voice cosette
# RELAY_URL vide : avertissement « mode local, aucun quota » au demarrage
```

Avec backend, renseigner `RELAY_URL` dans `agent/.env` : le worker exigera alors un ordre
de mission valide avant de traduire.
