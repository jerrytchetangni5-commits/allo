-- =====================================================================
-- 05 — translation_usage (PROPOSITION, à valider avec M1 / M2 avant exécution)
-- Suivi des secondes de traduction consommées par utilisateur et par mois.
-- Adaptée au schéma RÉEL (profiles.id, calls.id, noms de colonnes existants).
-- NE PAS exécuter docs/contrat-relay/.../20261216000000_init_schema.sql :
-- c'est l'ancien schéma (callee_id, owner_id, display_name...) incompatible
-- avec la base actuelle.
-- Réexécutable sans danger.
-- =====================================================================

create table if not exists public.translation_usage (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  call_id     uuid references public.calls(id) on delete set null,
  seconds     integer not null check (seconds > 0),
  -- 1er jour du mois en UTC (règle du contrat du relais)
  period      date not null default (date_trunc('month', now() at time zone 'utc'))::date,
  created_at  timestamptz not null default now(),
  constraint translation_usage_period_first_of_month
    check (period = date_trunc('month', period)::date)
);

create index if not exists translation_usage_user_period_idx
  on public.translation_usage (user_id, period);

-- Sécurité : lecture de ses propres consommations uniquement.
-- Aucune policy d'écriture pour les utilisateurs : seul le backend
-- (clé service_role, qui contourne la RLS) insère les lignes.
alter table public.translation_usage enable row level security;

drop policy if exists "translation_usage_select_own" on public.translation_usage;
create policy "translation_usage_select_own" on public.translation_usage
  for select to authenticated
  using (user_id = auth.uid());
