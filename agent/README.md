# Agent de traduction Allo — etat : squelette (phase 6)

Worker LiveKit Agents (Python 1.9.x) : une session de traduction par participant,
pistes `tr:{destinataire}`, souscription limitee au destinataire.

## Installation

```bash
uv sync                     # cree .venv depuis uv.lock
cp .env.example .env        # renseigner les cles
```

## Verification de la configuration

```bash
uv run python -c "from allo_agent.settings import settings; print(settings.missing() or 'config complete')"
```

## Deux modes d'execution

### 1. Worker dispatche (production)

```bash
uv run python -m allo_agent worker
```

L'agent s'enregistre aupres de LiveKit **sans `agent_name`** : LiveKit lui dispatche
automatiquement chaque nouvelle salle, donc plus aucune commande a taper par appel.
Pour chaque salle recue :

1. l'ordre de mission est demande au backend avec le **nom de la salle**
   (`GET /internal/calls/by-room/{room}/mission`) — decision de traduction, langues,
   profils vocaux des deux locuteurs, quota restant ;
2. si la traduction est refusee (consentement manquant, quota epuise, langues
   identiques), l'agent quitte la salle **sans publier de piste** : l'audio original
   continue de passer, c'est la degradation attendue ;
3. sinon il publie une piste `traduit-<identite>` par locuteur, chacune dans la langue
   de l'autre et avec la voix clonee de son proprietaire.

Prerequis : `RELAY_URL` joignable (le worker refuse de demarrer sans) et VoiceStudio
accessible depuis la machine qui heberge l'agent.

Capacite : une instance traite **un appel a la fois** (`worker is at full capacity`).
Pour N appels simultanes, lancer N instances.

### 2. Lancement manuel (developpement)

```bash
uv run python -m allo_agent dev --room <salle> --to en --voice <profil>
```

Utile pour une salle unique ; `--participants '<json>'` permet de decrire plusieurs
locuteurs, et `--sans-quota` de travailler sans backend (essai local uniquement).

## Regles

- Aucun audio ni texte transcrit n'est ecrit sur disque ni journalise.
- Seule identite agent : `interpreter`. Attributs lus depuis le jeton, jamais du client.
- Tout appel externe a un delai d'attente ; aucune exception non geree dans la boucle audio.
