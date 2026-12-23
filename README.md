# Allo

Application mobile Android prioritaire de messagerie sociale avec traduction vocale. Le MVP défini par le cahier des charges V3 couvre les conversations 1-à-1, le chat, les notes vocales traduites et les appels audio LiveKit. Les appels de groupe, les groupes, les stories, iOS et les fichiers lourds restent en phase 2.

## Structure du dépôt

- `backend/` contient le relais FastAPI, les contrats Supabase et les migrations SQL.
- `agent/` contient le worker LiveKit et les étapes Deepgram, Gemini et VoiceStudio.
- `mobile/` contient le projet Flutter et les parcours UI. Il est relié au schéma Supabase réel, au profil vocal (`/voice/profiles/sample`) et aux appels (`/calls` + LiveKit) ; le mode démonstration reste disponible sans backend.
- `docs/` regroupe le plan, l’architecture, le protocole de relais et le cahier des charges.
- `infra/`, `bench/` et `scripts/` contiennent l’environnement local, les mesures IA et les outils de développement.
- `api/` (Laravel/MySQL) et `server/` (ancienne API V2) sont conservés comme éléments historiques. Le backend V3 de référence est `backend/` avec Supabase.

Le PDF final `docs/rapport_projet.pdf` demandé par le cahier des charges n’est pas encore présent.

## Lancer les vérifications

```powershell
cd backend
python -m pip install -r requirements.txt
python -m pytest -q
```

Pour l’agent, suivre [agent/README.md](agent/README.md) et utiliser son environnement Python. Pour Flutter, installer le SDK, puis lancer `flutter pub get`, `flutter analyze` et `flutter test` depuis `mobile/`.

## État d’intégration V3

Les branches backend/Supabase et pipeline/Flutter sont maintenant réunies dans `main`. Le relais FastAPI gère les appels, l’accès aux messages vocaux et les opérations de profil vocal. L’agent et l’application Flutter sont présents dans le dépôt.

Le flux vocal complet reste à brancher de bout en bout. La création du profil vocal ne relaie pas encore l’audio d’empreinte et la preuve vocale de consentement. La route de note vocale crée une tâche en attente, mais le worker n’est pas encore raccordé à ce flux. Côté Flutter, les repositories lisent et écrivent le schéma réel (`profiles`, `contacts`, `conversations`, `conversation_members`, `messages`, `voice_messages`, `voice_profiles`, `calls`), la création du profil vocal passe par `POST /voice/profiles/sample`, et les appels utilisent `POST /calls`, `accept`, `token`, `PATCH /calls/{id}/status`, la présence Supabase et Realtime `calls`. L’intégration LiveKit native (`livekit_client`) et les tests réels de bout en bout restent à valider avec un environnement Supabase, le backend lancé et `VOICESTUDIO_BASE_URL`.

Les scripts Supabase sont dans `backend/supabase/`. Sur une base neuve, appliquer dans l’ordre `01_schema.sql`, `02_securite_realtime_storage.sql`, `05_relay_m3.sql`, `04_verifications.sql`, puis `06_relais_quota_atomique.sql`. Le fichier `03_donnees_test.sql` est facultatif et requiert deux comptes de test dans Supabase Auth.

Pour le mobile en mode réel : copier `mobile/.env.example` en `mobile/.env`, renseigner `SUPABASE_URL`, `SUPABASE_ANON_KEY` et `ALLO_API_BASE_URL` (ou son alias `ALLO_API_URL`), puis lancer `flutter run --dart-define-from-file=.env` depuis `mobile/`.

Ne jamais versionner de fichier `.env`, de clé API, de résultat de banc contenant des transcriptions ni d’échantillon vocal. Les fichiers de configuration modèles sont nommés `.env.example`.
