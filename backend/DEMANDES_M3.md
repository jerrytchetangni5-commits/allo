# État des dépendances M3 (Schéma Supabase)

M3 a appliqué dans le projet Supabase les objets nécessaires au contrat agent <-> backend :

- table `public.translation_usage` ;
- colonnes de décision dans `public.calls` (`translation_requested`, `translation_enabled`, `translation_unavailable_reason`, `caller_language`, `callee_language`) ;
- fonction `public.consume_translation_quota(user_id uuid, call_id uuid, seconds integer, monthly_limit integer)`.

Ces objets ne sont pas encore présents dans les fichiers `backend/supabase/*.sql` versionnés. Le backend les détecte à l'exécution et retombe sur le schéma historique si besoin : aucune modification du schéma n'a été faite ici.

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

Le backend appelle cette fonction via RPC. Si elle est absente, il insère directement une ligne dans `translation_usage` (comportement de repli).

## 4. Notes vocales et Storage

- `voice_messages` reste en lecture seule côté application : insertion et mise à jour uniquement via le backend (`POST /conversations/{id}/voice-messages`, `PATCH /internal/voice-messages/{id}`).
- Bucket privé `voice-notes`, chemin original `<user_id>/<message_id>.m4a`.
- Chemin traduit retenu par le backend quand aucun chemin relatif n'est stocké : `<user_id>/<message_id>.traduit.m4a`.
- Les destinataires reçoivent des URL signées de courte durée via `GET /conversations/{id}/messages/{message_id}/voice/url` ; le TTL est `SIGNED_URL_TTL_SECONDS`.

## 5. Profils vocaux

`voice_profiles` reste créé uniquement via `POST /voice/profiles` (consentement obligatoire) et supprimable par l'utilisateur via `DELETE /voice/profiles/me`. Le backend considère un profil comme utilisable si `consentement = true` et `voicestudio_profile_id` non nul.

## 6. Reproduction du dépôt

Si le dépôt doit être reproductible sur un projet Supabase vierge, M3 peut versionner ces objets dans un nouveau fichier `backend/supabase/05_relay_m3.sql`. Ce backend n'a pas modifié `backend/supabase/`.
