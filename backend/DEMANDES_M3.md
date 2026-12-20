# Demandes à M3 (schéma Supabase)

Ce backend n'utilise que les colonnes existantes de `backend/supabase/*.sql`. Les éléments ci-dessous manquent pour le contrat complet agent <-> backend. Ne pas les ajouter ici : à valider et appliquer par M3.

## 1. Table `translation_usage` (quota mensuel)
Nécessaire pour `/internal/calls/{id}/mission` (champ `remaining_seconds`) et `/internal/calls/{id}/usage`.

```sql
create table if not exists public.translation_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  call_id uuid references public.calls(id) on delete set null,
  seconds integer not null check (seconds > 0),
  period date not null,  -- premier jour du mois UTC
  created_at timestamptz default now(),
  unique (user_id, call_id)
);
alter table public.translation_usage enable row level security;
create index if not exists idx_usage_user_period on public.translation_usage(user_id, period);
```

Raison: l'agent déclare la consommation après chaque énoncé traduit (contract `docs/relay-api-interne.md` sur la branche M1). Sans cette table, le backend répond `503` à `/usage` et le quota ne peut pas être vérifié.

## 2. Colonnes de décision de traduction dans `calls`
Actuellement `calls` contient: caller_id, receiver_id, room_name, statut, date_debut, date_fin, duree. Il manque:

- `translation_requested boolean default false`
- `translation_enabled boolean default false`
- `translation_unavailable_reason varchar(40)` — CHECK dans: `not_requested`, `same_language`, `voice_missing`, `quota_exhausted`, `null`.
- `caller_language varchar(10)`, `callee_language varchar(10)` — instantané de la langue au moment de l'appel (les profils peuvent changer).
- `end_reason text` — diagnostic (hangup / rejected / timeout / saturation).

Raison: le client et l'agent doivent savoir pourquoi la traduction est désactivée, et rejouer la langue d'origine même si le profil change.

## 3. Statut des profils vocaux
`voice_profiles` n'a pas de `statut` (`pending|active|revoked`). Le backend considère actuellement « prêt » = `consentement = true` et `voicestudio_profile_id` non nul. Ajouter un `statut` + CHECK permettrait de distinguer un clone en cours de création d'un clone utilisable.

## 4. Droit d'écriture backend sur `voice_messages`
Confirmé par le SQL: aucune policy INSERT/UPDATE pour `voice_messages`, donc service_role uniquement — OK pour ce backend. Le Storage est privé et les URLs signées sont générées par le backend (à brancher quand M1 fournit le chemin exact de sortie; convention actuelle du SQL: `<user_id>/<message_id>.m4a`).

## 5. Accès des destinataires aux audios via URL signée
Le bucket `voice-notes` est privé; une URL signée service_role est nécessaire. Pour l'instant `GET .../voice` renvoie les chemins stockés. Ajouter une route `GET .../voice/url` dès que le format de chemin de l'audio traduit est stabilisé par M1.
