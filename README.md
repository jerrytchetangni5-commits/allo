# Allo

Application mobile Android prioritaire de messagerie sociale avec traduction vocale. Le MVP défini par le cahier des charges V3 couvre les conversations 1-à-1, le chat, les notes vocales traduites et les appels audio LiveKit. Les appels de groupe, les groupes, les stories, iOS et les fichiers lourds restent en phase 2.

## Structure du dépôt

- `backend/` contient le relais FastAPI, les contrats Supabase et les migrations SQL.
- `agent/` contient le worker LiveKit et les étapes Deepgram, Gemini et VoiceStudio.
- `mobile/` contient le projet Flutter et les parcours UI. Plusieurs services sont encore simulés et l’application n’est pas reliée au backend V3.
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

Le flux vocal complet reste à brancher de bout en bout. La création du profil vocal ne relaie pas encore l’audio d’empreinte et la preuve vocale de consentement. La route de note vocale crée une tâche en attente, mais le worker n’est pas encore raccordé à ce flux. Côté Flutter, les services de profil vocal et d’appel utilisent encore des simulations, et l’intégration LiveKit n’est pas activée. La recherche de contacts, la présence et les notifications d’appel Android restent à intégrer.

Les scripts Supabase sont dans `backend/supabase/`. Sur une base neuve, appliquer `01_schema.sql`, `02_securite_realtime_storage.sql`, puis `05_relay_m3.sql`. Exécuter ensuite `04_verifications.sql`. Le fichier `03_donnees_test.sql` est facultatif et requiert deux comptes de test dans Supabase Auth.

Ne jamais versionner de fichier `.env`, de clé API, de résultat de banc contenant des transcriptions ni d’échantillon vocal. Les fichiers de configuration modèles sont nommés `.env.example`.
