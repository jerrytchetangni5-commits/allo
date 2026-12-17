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

## Demarrage (phase 6)

```bash
uv run python -m allo_agent dev
```

Rien d'autre n'est implemente a ce stade : le pipeline (Deepgram -> Gemini ->
VoiceStudio -> piste LiveKit), les modes degrades, l'anti-echo, le quota et les
metriques arrivent en phase 6 du plan (`docs/00-plan.md`).

## Regles

- Aucun audio ni texte transcrit n'est ecrit sur disque ni journalise.
- Seule identite agent : `interpreter`. Attributs lus depuis le jeton, jamais du client.
- Tout appel externe a un delai d'attente ; aucune exception non geree dans la boucle audio.
