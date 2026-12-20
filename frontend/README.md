# Frontend Allo (Flutter) — M4 / M5

Projet Flutter Android de l'application de messagerie avec traduction vocale.

## Récupération

```powershell
cd C:\Users\dell\Documents\projets\messagerie-traduction\frontend
flutter pub get
```

## Configuration locale (obligatoire)

1. Copie `.env.example` vers `.env`.
2. Remplace `SUPABASE_ANON_KEY` par la **clé publishable** reçue en privé.
   - ⚠️ Ne jamais mettre la clé secrète `service_role` dans ce fichier ni dans le code.
3. Ajuste `API_BASE_URL` :
   - émulateur Android : `http://10.0.2.2:8000`
   - téléphone physique : `http://<IP_DE_TA_MACHINE>:8000`

`.env` est ignoré par git (voir `.gitignore` à la racine).

## Lancement

```powershell
powershell -File run_dev.ps1
```

Ou avec un appareil précis :

```powershell
powershell -File run_dev.ps1 -DeviceId <id>
```

Le script transmet les variables via `--dart-define`, sans fichier d'assets ni clé versionnée.

## État actuel

- ✅ Projet Flutter initialisé (`com.allo`).
- ✅ Dépendances : `supabase_flutter`, `provider`, `http`, `intl`, `record`, `just_audio`.
- ✅ Initialisation Supabase au démarrage.
- ✅ Écrans Connexion / Inscription (email + mot de passe, langue fr/en/es).
- ✅ Accueil avec 4 onglets : Contacts / Chats / Historique / Paramètres.
- ✅ Paramètres : lecture du profil + déconnexion.
- ✅ Contacts : liste, recherche, ajout en attente.
- ✅ Chats : liste des conversations + chat temps réel (`messages`).
- ✅ Notes vocales : enregistrement, upload `voice-notes`, déclaration au backend,
  lecture original/traduit via URL signée.

## Prochaines étapes (M4)

1. Test bout en bout avec les 2 comptes de test.
2. Corrections éventuelles et PR finale.

