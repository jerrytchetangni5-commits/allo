# Passer un vrai appel

| Service | Où | Rôle |
|---|---|---|
| LiveKit Cloud | `wss://allo-t7pt53fr.livekit.cloud` | transporte la voix, entre deux réseaux différents (4G comprise) |
| Backend FastAPI | ce PC, port 8000 | qui est en ligne, qui appelle qui, accès LiveKit par appel |
| Agent de traduction | ce PC | démarré **automatiquement** par le backend à chaque appel accepté |

Le serveur LiveKit local (`tools/livekit/`) n'est plus nécessaire : les clés de
`agent/.env` et `backend/.env` pointent sur LiveKit Cloud.

## 1. Démarrer le backend

```bash
cd backend
.venv/Scripts/python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

L'agent de traduction n'est plus à lancer à la main : à l'acceptation d'un
appel, le backend démarre `python -m allo_agent dev --room <salle> --from fr
--to en --voice cosette --sans-quota` dans la salle de l'appel, et l'arrête à
la fin. `AGENT_AUTOSTART=false` dans `backend/.env` pour repasser en manuel.

Le pare-feu Windows doit laisser entrer le port 8000 : lancer une fois
`scripts/allow-livekit-ports.ps1` dans un PowerShell **administrateur**.

## 2. Lancer l'application

```bash
cd mobile
flutter run -d <appareil> --dart-define=ALLO_API_URL=http://<ip-du-pc>:8000
```

L'accueil affiche **Appels réels** : on saisit son nom, on se connecte, on voit
qui est en ligne, on appelle. L'autre téléphone **sonne** (sonnerie générée dans
l'app), on répond, la voix passe par LiveKit Cloud.

L'IP du PC sur le Wi-Fi : `ipconfig`, ligne « Adresse IPv4 » (ici
`192.168.100.9`). La voix passe par le cloud, donc les deux appareils peuvent
être sur des réseaux différents ; seule l'adresse du backend doit rester
joignable (même Wi-Fi pour l'instant, backend hébergé plus tard).

## 3. Vérifier sans téléphone

Le chemin complet — signalisation, jetons, salle cloud, agent, piste traduite —
se vérifie en une commande (backend démarré) :

```bash
agent/.venv/Scripts/python.exe scripts/e2e-appel.py
```

Elle crée deux comptes, fait sonner un appel, l'accepte, publie un WAV français
depuis le premier participant et enregistre la voix anglaise reçue par le second
dans `var/e2e_cloud.wav`.

## Comportements à connaître

- **Une seule voix à la fois** : quand la traduction est active, l'app coupe la
  piste d'origine et écoute la piste `translated`. Désabonner puis réabonner la
  même piste coupait le son en plein appel — corrigé (un seul geste par piste).
- **La sonnerie** est générée par l'app (`ringtone_service.dart`), jouée tant que
  l'appel sonne, arrêtée à la réponse ou au refus.
- **Reconnexion automatique** : les comptes d'essai sont enregistrés dans
  `var/dev-comptes.json` et le nom est mémorisé par l'app. Un redémarrage du
  backend ne demande plus de se reconnecter.
- **Agents** : lancés à la sonnerie (ils préchauffent pendant ce temps), arrêtés
  à la fin de l'appel et à l'arrêt du backend.

## Ce qui reste à faire pour une version publique

1. **Comptes** : remplacer la signalisation d'essai (`backend/app/routers/dev_calls.py`,
   en mémoire vive) par Supabase Auth + les tables `calls` / `contacts`
   (`backend/app/routers/calls.py` existe déjà pour ce chemin).
2. **Sonnerie app fermée** : notification push (Firebase) + `android/app/google-services.json`.
   Aujourd'hui le téléphone sonne app ouverte.
3. **Répertoire de contacts** : chercher quelqu'un par nom ou numéro au lieu de
   la liste « qui est en ligne ».
4. **Langues par appel** : par appel, le backend démarre l'agent avec
   `--from/--to` ; il reste à exposer le choix des langues dans l'interface.
5. **Backend joignable partout** : héberger le FastAPI (le cloud ne concerne que
   la voix), pour que les deux téléphones n'aient pas besoin du même Wi-Fi.
