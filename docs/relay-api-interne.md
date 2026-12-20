# Contrat interne agent → `relay` (à implémenter côté backend)

Date : 18/12/2026. **Ces deux routes n'existent pas encore** dans le backend du groupe :
`relay` n'expose aujourd'hui que des routes client (`/calls`, `/calls/{id}/accept`,
`/reject`, `/end`, `/token`, `/languages`, `/me`…). Le module `agent/pipeline/relay.py`
implémente le côté agent ; il manque ce pendant serveur.

Sans ces routes, le worker tourne en **mode local** : il traduit, mais personne ne vérifie
le consentement ni le quota, et la consommation n'est pas enregistrée.

## Authentification (plan, section 13)

Chaque requête porte :

| En-tête | Contenu |
|---|---|
| `X-Timestamp` | secondes Unix, au moment de l'envoi |
| `X-Signature` | `HMAC-SHA256(secret, corps)` en hexadécimal minuscule |

Côté serveur : refuser si l'horodatage s'écarte de plus de **60 s**, puis recalculer la
signature et comparer en temps constant. Le secret est `INTERNAL_API_SECRET`, déjà partagé
entre les `.env` de l'API et de l'agent.

Pour un `GET`, le corps est vide : la signature est celle de la chaîne vide.

## 1. Ordre de mission

```
GET /internal/calls/{call_id}/mission
```

Réponse `200` :

```json
{
  "call_id": "8f14e45f-ceea-467a-9f8b-000000000001",
  "translation_enabled": true,
  "reason": null,
  "source_language": "fr",
  "target_language": "en",
  "voice": "402d812e",
  "remaining_seconds": 900
}
```

Quand la traduction ne doit pas démarrer, le backend répond `200` avec
`translation_enabled: false` et **une** des quatre raisons de
`TranslationUnavailableReason` (déjà défini dans `app/models/enums.py`) :

| `reason` | Sens | Ce que fait l'agent |
|---|---|---|
| `not_requested` | l'utilisateur n'a pas demandé la traduction | ne rejoint pas la salle |
| `same_language` | les deux interlocuteurs ont la même langue | ne rejoint pas la salle |
| `voice_missing` | pas de profil vocal prêt | ne rejoint pas la salle |
| `quota_exhausted` | quota mensuel épuisé | ne rejoint pas la salle |

Dans les quatre cas, **l'audio original continue de passer** : le worker ne publie aucune
piste, donc les deux interlocuteurs s'entendent normalement. C'est la dégradation prévue,
pas une erreur.

`voice` est obligatoire quand `translation_enabled` vaut `true` : l'agent refuse une
mission active sans profil vocal (il n'aurait rien à cloner).

## 2. Déclaration de consommation

```
POST /internal/calls/{call_id}/usage
```

Corps :

```json
{"call_id": "8f14e45f-...", "translated_seconds": 12}
```

Réponse attendue : `204` (ou `200`). Le backend écrit une ligne `translation_usage` avec
`seconds` et `period` = premier jour du mois courant (UTC).

Valeurs côté agent :

- `translated_seconds` est **arrondi à l'entier supérieur**, avec un minimum de 1 : la
  contrainte en base impose `seconds > 0`, et une fraction de seconde traduite ne doit pas
  disparaître ;
- l'appel est fait **après chaque énoncé traduit**, pas en fin d'appel : un appel coupé
  brutalement ne doit pas effacer la consommation ;
- un échec de déclaration **n'interrompt jamais l'appel** : l'agent journalise un
  avertissement et continue.

## Comportement de l'agent (déjà implémenté et testé)

| Situation | Comportement |
|---|---|
| backend absent (`RELAY_URL` vide) | mode local : traduit sans quota, le signale au démarrage |
| mission refusée | ne se connecte pas, journalise la raison |
| backend en erreur au démarrage | traité comme un refus (prudent) |
| erreur pendant la déclaration | avertissement, l'appel continue |
| mission sans profil vocal | erreur explicite, pas de traduction |

Vérifié par 15 tests (`agent/tests/test_relay.py`) et 5 tests de dégradation
(`agent/tests/test_worker.py`), avec un transport HTTP simulé — aucun backend réel n'est
nécessaire pour valider le contrat.

## Ce qu'il reste à décider ensemble

1. **Une route ou deux ?** Le nom `internal` est une proposition : si le backend préfère
   `/agent/calls/...`, seul `RelayClient` change (une ligne par route).
2. **Port et déploiement** : le worker et `relay` tournent-ils sur la même machine ? Si le
   backend est distant, l'aller-retour de la mission doit être mis en cache ou fusionné
   avec la livraison du jeton LiveKit.
3. **Quota par période** : `remaining_seconds` suppose un calcul par `period` mensuel
   UTC. À confirmer avec la définition retenue côté backend.
