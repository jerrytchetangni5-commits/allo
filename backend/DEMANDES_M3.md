# Contrat Backend ↔ Supabase (M3)

Les objets Supabase attendus par le relais sont maintenant appliqués dans le projet Supabase, versionnés dans `backend/supabase/05_relay_m3.sql` et vérifiés par `backend/supabase/04_verifications.sql` :

- table `public.translation_usage` ;
- six colonnes de décision dans `public.calls` (`translation_requested`, `translation_enabled`, `translation_unavailable_reason`, `caller_language`, `callee_language`, `end_reason`) ;
- fonction `public.consume_translation_quota(user_id uuid, call_id uuid, seconds integer, monthly_limit integer)`, réservée à `service_role`.

Le backend détecte ces objets à l'exécution et garde un repli pour les projets où ils ne sont pas encore appliqués. Le fichier SQL M3 n'a pas été modifié ici.

## 1. Quota mensuel

```sql
create table if not exists public.translation_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  call_id uuid references public.calls(id) on delete set null,
  seconds integer not null check (seconds > 0),
  period date not null,
  created_at timestamptz default now(),
  unique (user_id, call_id)
);
alter table public.translation_usage enable row level security;
create index if not exists idx_usage_user_period on public.translation_usage(user_id, period);
```

Utilisé par `/internal/calls/{id}/mission` (`remaining_seconds`) et `/internal/calls/{id}/usage`.

## 2. Décision de traduction dans `calls`

Colonnes utilisées par le backend :

```sql
translation_requested boolean default false,
translation_enabled boolean default false,
translation_unavailable_reason varchar(40),
caller_language varchar(10),
callee_language varchar(10),
end_reason text
```

Valeurs autorisées pour `translation_unavailable_reason` : `not_requested`, `same_language`, `voice_missing`, `quota_exhausted`, `null`. Le backend ne renvoie jamais d'autre raison à l'agent.

## 3. Consommation atomique

Signature attendue par `POST /internal/calls/{id}/usage` :

```sql
consume_translation_quota(
  user_id uuid,
  call_id uuid,
  seconds integer,
  monthly_limit integer
)
returns table (granted integer, remaining integer)
```

Le backend appelle cette fonction via RPC avec sa clé `service_role`. Plusieurs rapports par appel sont attendus : la RPC ajoute les secondes à la ligne existante (`on conflict ... do update set seconds = ...`). Le repli lit la ligne `(user_id, call_id, period)` et met à jour `seconds` par addition si elle existe, sinon il l'insère ; cela évite l'échec de `unique (user_id, call_id)` au 2ᵉ rapport.

## 4. Notes vocales et Storage

- `voice_messages` reste en lecture seule côté application : insertion et mise à jour uniquement via le backend (`POST /conversations/{id}/voice-messages`, `PATCH /internal/voice-messages/{id}`).
- Bucket privé `voice-notes`, chemin original `<user_id>/<message_id>.m4a`.
- Chemin traduit retenu par le backend quand aucun chemin relatif n'est stocké : `<user_id>/<message_id>.traduit.m4a`.
- Les destinataires reçoivent des URL signées de courte durée via `GET /conversations/{id}/messages/{message_id}/voice/url` ; le TTL est `SIGNED_URL_TTL_SECONDS`.

## 5. Profils vocaux

`voice_profiles` reste créé uniquement via `POST /voice/profiles` (consentement obligatoire) et supprimable par l'utilisateur via `DELETE /voice/profiles/me`. Le backend considère un profil comme utilisable si `consentement = true` et `voicestudio_profile_id` non nul.

## 6. Reproduction du dépôt

Sur un projet Supabase vierge, appliquer `01_schema.sql`, `02_securite_realtime_storage.sql`, puis `05_relay_m3.sql`. Enfin, exécuter `04_verifications.sql`. Le script `03_donnees_test.sql` est facultatif et doit être exécuté après création des deux comptes Auth de test. Le backend ne modifie pas ces scripts.
