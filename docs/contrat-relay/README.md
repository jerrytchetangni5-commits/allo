# Contrat `relay` — ce qui concerne le module pipeline IA

Copie de reference, **non executee**, extraite de `files(2)` (backend FastAPI + Supabase du
groupe) le 18/12/2026. Sert uniquement a savoir quelle forme de donnees le pipeline doit
produire et lire. Ne pas modifier ici : la source est le depot du groupe.

## Qui possede quoi

| Sujet | Proprietaire |
|---|---|
| Comptes, contacts, appels, jetons LiveKit, quotas, consentements, profils vocaux | backend `relay` (FastAPI + Supabase) |
| STT -> traduction -> TTS, streaming audio, latences | **module pipeline IA (ce depot)** |

## Ce que le module doit alimenter (champs reels du schema)

| Objet | Champ | Type / valeurs |
|---|---|---|
| `calls` | `translation_enabled` | bool, defaut `false` |
| `calls` | `caller_language`, `callee_language` | code `languages` (`fr`, `en`, `es`) |
| `calls` | `answered_at`, `ended_at`, `end_reason` | horodatages / texte libre |
| `translation_usage` | `user_id`, `call_id`, `seconds`, `period` | `seconds > 0`, `period` = 1er du mois UTC |
| `profiles` / voix | `voice_profiles.status` | `pending`, `active`, `revoked` |

Langues reellement autorisees en base (`insert into public.languages`) : **`fr`, `en`, `es`**
uniquement. Le check SQL impose `^[a-z]{2,3}$`.

## Quota et limites (cote `relay`, a respecter cote pipeline)

- `MONTHLY_TRANSLATION_QUOTA_SECONDS=1800` (30 min par mois et par compte, valeur par defaut)
- `MAX_ACTIVE_TRANSLATED_CALLS=1` (un seul appel traduit actif par utilisateur)
- `RING_TIMEOUT_SECONDS` : delai de sonnerie

## Pourquoi un appel peut demarrer sans traduction

`TranslationUnavailableReason` — le pipeline doit accepter ces cas sans erreur :

| Valeur | Sens |
|---|---|
| `not_requested` | l'utilisateur n'a pas demande de traduction |
| `same_language` | les deux interlocuteurs ont la meme langue |
| `voice_missing` | pas de profil vocal pret pour l'un des deux |
| `quota_exhausted` | quota mensuel de secondes epuise |

## Le trou a combler

Aucune occurrence de `deepgram`, `gemini`, `tts` ou `/ws/tts` n'existe dans `relay` :
le module pipeline IA est **entierement a ecrire**. Ce qui existe deja et fonctionne
aujourd'hui dans ce depot, verifie par execution :

- `bench/` : chaine complete Deepgram -> Gemini -> PocketTTS mesuree (6/6 segments,
  10,55 s de mediane au premier fragment, goulot = TTS CPU, RTF ~2) ;
- `agent/` : squelette LiveKit Agents pret (dependances installees, configuration
  verifiee), worker a ecrire ;
- aucune route `/ws/tts` pour l'instant.

## Point d'architecture a trancher avec l'equipe

`relay` est en **FastAPI + Supabase** ; le dossier `api/` de ce depot est en
**Laravel + MySQL** (decision D1 de `docs/02-decisions.md`). Deux backends metier
coexistent, ce qui n'etait pas prevu. Le module pipeline doit rester en **Python** pour
s'integrer a `relay` ; `api/` ne sert donc pas a ce perimetre.

## Contenu copie

| Fichier | Pourquoi |
|---|---|
| `relay/app/models/enums.py` | statuts d'appel, `TranslationUnavailableReason` |
| `relay/app/models/call.py` | champs de traduction de l'appel |
| `relay/app/models/usage.py` | consommation du quota |
| `relay/app/repositories/calls.py`, `usage.py` | ecritures attendues |
| `relay/app/services/calls.py` | regles de creation d'appel et de quota |
| `relay/app/api/routes/languages.py` | langues exposees au client |
| `relay/app/schemas/call.py` | forme JSON renvoyee au mobile |
| `relay/app/core/config.py` | limites et quotas |
| `relay/.env.example` | noms des variables d'environnement |
| `supabase/migrations/20261216000000_init_schema.sql` | schema complet, source de verite |
