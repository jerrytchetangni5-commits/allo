# Allo

Application de messagerie sociale avec traduction vocale. Le cahier des charges V3 définit le MVP Android comme une messagerie 1-à-1, avec notes vocales traduites et appels audio LiveKit. Les groupes, les stories, iOS, les appels de groupe et les fichiers lourds restent en phase 2.

## État du dépôt

Le code actuellement versionné se trouve dans `backend/`. Il contient le relais FastAPI, les routes d'appels et de notes vocales, les échanges internes signés avec un agent, ainsi que les scripts Supabase.

La branche de travail `feature/supabase` ne contient pas encore de frontend Flutter livrable, d'agent LiveKit versionné ni de rapport PDF. Une branche distincte `voice-translation` contient des sources agent et des écrans Flutter, mais elle n'est pas intégrée dans cette branche. Le dossier local `mobile/` ne contient pas de source Flutter (`lib/`, `pubspec.yaml` ou tests). Les dossiers locaux `api/`, `agent/`, `server/`, `infra/`, `bench/`, `tools/` et `var/` ne font pas partie de l'historique Git de la branche de travail. Les dépendances, journaux, fichiers `.env`, résultats de banc contenant des transcriptions, échantillons audio et binaires présents localement sont exclus de l'index.

Le relais ne couvre pas encore le flux complet défini par V3. La création de profil vocal enregistre actuellement un identifiant VoiceStudio et un booléen de consentement, sans envoyer l'audio d'empreinte ou la preuve vocale de consentement. La suppression distante VoiceStudio est maintenant relayée, puis la ligne Supabase est purgée. La route de note vocale crée une ligne en attente, sans recevoir ni traiter l'audio. Le traitement STT/traduction/TTS, le streaming `/ws/tts`, les notifications FCM, les écrans mobiles, la recherche de contacts et la présence restent à intégrer.

## Backend

Voir [`backend/README.md`](backend/README.md) pour l'installation, la configuration, les routes et les tests.

Les scripts Supabase sont dans `backend/supabase/`. Sur un projet neuf, appliquer `01_schema.sql`, `02_securite_realtime_storage.sql`, puis `05_relay_m3.sql`. Utiliser ensuite `04_verifications.sql`. `03_donnees_test.sql` est facultatif et requiert deux comptes de test déjà créés dans Supabase Auth.

## Vérifications locales

```powershell
cd backend
python -m pip install -r requirements.txt
python -m pytest -q
```

Ne jamais ajouter de clés Supabase `service_role`, LiveKit, Deepgram ou Gemini au frontend ni au dépôt. Copier `backend/.env.example` vers `backend/.env` pour une configuration locale.
