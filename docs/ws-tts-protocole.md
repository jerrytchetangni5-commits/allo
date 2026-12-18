# WebSocket `/ws/tts` de VoiceStudio — protocole releve et verifie

Date : 18/12/2026. Le document de specification du moteur indiquait ce point comme
**non documente** (« Format des messages du WebSocket /ws/tts : non detaille »). Il est
desormais releve dans le code du moteur installe et **verifie par execution** sur cette
machine.

## Pourquoi ce transport existe

La route HTTP `POST /v1/audio/speech` **ne sait pas streamer** : `stream=true` n'y est pas
pris en charge. Pour un appel, il faut donc le WebSocket : le moteur y rend l'audio
phrase par phrase.

## Protocole

Connexion : `ws://127.0.0.1:3900/ws/tts`

### Requete du client (une par segment)

```json
{
  "text": "Bonjour.",
  "voice": "402d812e",
  "language": "en",
  "engine": "pockettts",
  "speed": 1.0
}
```

| Champ | Obligatoire | Sens |
|---|---|---|
| `text` | oui | texte a prononcer (frame `error` si absent) |
| `voice` | non | identifiant de profil clone **ou** nom d'un timbre du catalogue |
| `language` | non | code de langue (`fr`, `en`, `es` pour notre perimetre) |
| `engine` | non | force un moteur pour cette requete, sinon le moteur actif |
| `speed` | non | vitesse relative (defaut 1.0) |

Champs acceptes mais inutiles ici : `duration_factor`, `instruct`, `description`,
`emo_vector`, `emo_text`, `emo_audio`, `emo_alpha`.

### Reponses du moteur, dans l'ordre

| Frame | Contenu |
|---|---|
| `{"type":"routing", "status":..., "reason":...}` | indicatif, peut etre absent |
| `{"type":"start", "sample_rate":24000, "channels":1, "format":"pcm16", "engine":"..."}` | format de l'audio qui suit |
| **octets binaires** | PCM16 mono, morceaux d'environ 200 ms (4800 echantillons) |
| `{"type":"done", "duration_s":..., "gen_time_s":..., "ttfa_ms":..., "rtf":...}` | mesures du moteur |
| `{"type":"error", "detail":"..."}` | echec, a n'importe quel moment |

**La connexion reste ouverte apres `done`** : on enchaine les segments sur le meme socket
(mode conversationnel), ce qui evite une poignee de main par phrase.

### Acces

`require_ws_access` refuse dans cet ordre :

1. une poignee de main portant un `Origin` etranger (protection cross-site) ; un client
   natif sans `Origin` passe ;
2. tout client **non local** sans credential.

Depuis `127.0.0.1` aucune cle n'est exigee. A distance : en-tete
`Authorization: Bearer <OMNIVOICE_API_KEY>`.

## Mesures sur cette machine (PocketTTS, CPU, moteur chaud)

Trois phrases enchainees sur **une seule** connexion, timbre du catalogue `cosette` :

| Segment | 1er son | Audio produit | `ttfa_ms` moteur | RTF |
|---|---|---|---|---|
| 1 (34 car.) | 7,9 s | 3,36 s | 7 903 | 2,34 |
| 2 (60 car.) | 11,7 s | 5,12 s | 11 724 | 2,28 |
| 3 (26 car.) | 3,7 s | 1,84 s | 3 741 | 2,00 |

Profil clone `demo0001`, phrase de 38 caracteres : 1er son 4,24 s, audio 3,12 s, RTF 1,34.

### Deux constats qui changent la conception

1. **`ttfa_ms` est egal au temps de generation complet.** Le moteur n'envoie la frame
   `start` que lorsque le premier morceau est pret, et pour PocketTTS ce premier morceau
   arrive apres la synthese de toute la phrase. Le WebSocket apporte donc un **decoupage
   de la livraison**, pas un demarrage anticipe. Consequence directe : **la seule facon de
   reduire la latence percue est de raccourcir le texte envoye** — d'ou l'importance du
   segmenteur (`pipeline/segmenter.py`), et l'interet d'une borne basse.
2. **Le demarrage a froid est tres long** : premier appel apres lancement du moteur,
   ~41 s avec un timbre du catalogue. Cela justifie le prechauffage avant le premier
   appel d'une journee.

## Client fourni

`agent/src/allo_agent/pipeline/voice_stream.py` — `VoiceStreamClient`.

```python
async with VoiceStreamClient("ws://127.0.0.1:3900/ws/tts") as client:
    async for event in client.stream("Bonjour.", voice="402d812e", language="en"):
        match event:
            case AudioChunk(pcm):      publier(pcm)          # tout de suite
            case StreamCompleted(...): mesurer(event.ttfa_ms)
```

- evite de bloquer sur un moteur muet (`response_timeout`) ;
- transforme les frames en evenements types, pas en dictionnaires opaques ;
- normalise les erreurs de transport en `VoiceStreamError` ;
- reactions couvertes par 11 tests locaux, sans dependance a VoiceStudio
  (`agent/tests/test_voice_stream.py`, faux moteur WebSocket) ;
- verifie en conditions reelles sur cette machine : catalogue, profil clone, 3 segments
  enchaines, en-tete Bearer.
