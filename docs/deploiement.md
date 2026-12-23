# Mettre Allo en service réel

Trois services externes, trois étapes. Tant qu'une clé manque, l'application
reste en mode démonstration : rien ne casse, mais les données sont fictives.

## 1. Supabase — comptes, contacts, chats

1. Créer un projet sur supabase.com (offre gratuite, aucune carte).
2. *Project Settings → API* : relever `Project URL`, `anon public` et
   `service_role` (cette dernière ne va que dans le backend).
3. *SQL Editor* : exécuter les migrations **dans cet ordre** :
   `backend/supabase/01_schema.sql`, `02_securite_realtime_storage.sql`,
   `05_relay_m3.sql`, `04_verifications.sql`.
4. *Authentication → Providers* : activer Email ; pour le téléphone, activer
   Phone (un fournisseur SMS est nécessaire pour la production).

Côté application (au moment de compiler) :

```bash
flutter run -d <appareil> \
  --dart-define=SUPABASE_URL=https://<projet>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon> \
  --dart-define=ALLO_API_BASE_URL=https://<backend> \
  --dart-define=ALLO_API_URL=https://<backend>
```

Côté backend (`backend/.env`) : `SUPABASE_URL`, `SUPABASE_ANON_KEY`,
`SUPABASE_SERVICE_ROLE_KEY`.

## 2. Backend FastAPI — signalisation et relais

La voix passe par LiveKit Cloud (déjà configuré, aucun port à ouvrir). Le
backend porte la signalisation (qui appelle qui) et les routes métier.

- Héberger `backend/` (Render, Fly, Railway…) avec les variables de
  `backend/.env.example`, puis donner son URL publique à l'application
  (`ALLO_API_URL` pour les appels, `ALLO_API_BASE_URL` pour le social).
- En local, l'URL est l'IP du PC sur le Wi-Fi (`ipconfig`), et le pare-feu doit
  laisser entrer le port 8000 (`scripts/allow-livekit-ports.ps1`, en
  administrateur).

## 3. Firebase — sonnerie quand l'application est fermée

Sans Firebase, un appel ne sonne que si l'application est ouverte.

1. Créer un projet Firebase, y ajouter une application Android
   (`com.voicestudio.mobile`).
2. Télécharger `google-services.json` et le déposer dans
   `mobile/android/app/`.
3. Compiler avec `--dart-define=ALLO_FIREBASE=true`.
4. Côté serveur, conserver la clé FCM pour pousser la notification d'appel
   (à brancher sur `POST /calls`).

## Vérifier que tout tient

```bash
# 1. chaîne vocale de bout en bout, sans téléphone
agent/.venv/Scripts/python.exe scripts/e2e-appel.py

# 2. backend
cd backend && .venv/Scripts/python.exe -m pytest -q

# 3. agent
cd agent && .venv/Scripts/python.exe -m pytest -q

# 4. application
cd mobile && flutter analyze && flutter test
```

## Ce qui n'est pas encore branché

| Sujet | État |
|---|---|
| Notes vocales traduites (worker de file) | le backend crée la ligne `voice_messages`, aucun worker ne la traite |
| Signalisation via Supabase | aujourd'hui en mémoire (`dev_calls.py`) ; `calls.py` + les tables existent pour le remplacement |
| Sous-titres de secours si latence > 4 s | non implémenté |
| Filigrane inaudible | non implémenté |
