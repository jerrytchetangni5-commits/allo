-- =====================================================================
-- 05 — Objets attendus par le backend relais (M2)
-- Contrat : backend/DEMANDES_M3.md (branche feature/backend-relais-api)
--   1. table  public.translation_usage
--   2. colonnes de décision dans public.calls
--   3. fonction public.consume_translation_quota(user_id, call_id, seconds, monthly_limit)
-- Réexécutable sans danger. À lancer APRÈS 02, puis lancer 04.
-- Les noms (colonnes, paramètres de la fonction) sont ceux du backend : ne pas
-- les changer sans prévenir M2, l'appel RPC se fait par paramètres nommés.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Quota mensuel de traduction
-- ---------------------------------------------------------------------
create table if not exists public.translation_usage (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  call_id     uuid references public.calls(id) on delete set null,
  seconds     integer not null check (seconds > 0),
  -- le backend renseigne period ; le défaut (1er du mois UTC) ne sert que de filet
  period      date not null default (date_trunc('month', timezone('utc', now())))::date,
  created_at  timestamptz default now(),
  unique (user_id, call_id)
);

create index if not exists idx_usage_user_period
  on public.translation_usage (user_id, period);

alter table public.translation_usage enable row level security;

-- Lecture de ses propres consommations. Aucune policy d'écriture : seul le
-- backend (clé service_role, qui contourne la RLS) insère les lignes.
drop policy if exists "translation_usage_select_own" on public.translation_usage;
create policy "translation_usage_select_own" on public.translation_usage
  for select to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------
-- 2. Décision de traduction dans calls
-- Les lignes existantes reçoivent false (traduction non demandée).
-- ---------------------------------------------------------------------
alter table public.calls
  add column if not exists translation_requested boolean default false,
  add column if not exists translation_enabled boolean default false,
  add column if not exists translation_unavailable_reason varchar(40),
  add column if not exists caller_language varchar(10),
  add column if not exists callee_language varchar(10),
  add column if not exists end_reason text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.calls'::regclass
      and conname = 'raison_traduction_valide'
  ) then
    alter table public.calls add constraint raison_traduction_valide check (
      translation_unavailable_reason is null
      or translation_unavailable_reason in
         ('not_requested', 'same_language', 'voice_missing', 'quota_exhausted')
    );
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 3. Consommation atomique du quota
-- Renvoie les secondes réellement accordées et le solde restant du mois.
-- Un verrou par utilisateur évite de dépasser la limite en cas d'appels
-- simultanés. La contrainte unique (user_id, call_id) est respectée :
-- si l'appel a déjà une ligne, les secondes s'y ajoutent.
-- ---------------------------------------------------------------------
create or replace function public.consume_translation_quota(
  user_id        uuid,
  call_id        uuid,
  seconds        integer,
  monthly_limit  integer
)
returns table (granted integer, remaining integer)
language plpgsql
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_user    uuid    := consume_translation_quota.user_id;
  v_call    uuid    := consume_translation_quota.call_id;
  v_secs    integer := consume_translation_quota.seconds;
  v_limit   integer := consume_translation_quota.monthly_limit;
  v_period  date    := (date_trunc('month', timezone('utc', now())))::date;
  v_used    integer;
  v_grant   integer;
begin
  if v_user is null or v_secs is null or v_secs <= 0 or v_limit is null then
    raise exception 'parametres invalides (user_id, seconds > 0, monthly_limit requis)'
      using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('quota:' || v_user::text, 0));

  select coalesce(sum(u.seconds), 0)::integer
    into v_used
    from public.translation_usage u
   where u.user_id = v_user and u.period = v_period;

  v_grant := greatest(0, least(v_secs, v_limit - v_used));

  if v_grant > 0 then
    insert into public.translation_usage as t (user_id, call_id, seconds, period)
    values (v_user, v_call, v_grant, v_period)
    on conflict (user_id, call_id)
    do update set seconds = t.seconds + excluded.seconds;
  end if;

  return query select v_grant, greatest(0, v_limit - v_used - v_grant);
end;
$$;

-- Réservée au backend : sinon n'importe quel utilisateur connecté pourrait
-- consommer le quota d'un autre en appelant la fonction via l'API.
revoke all on function public.consume_translation_quota(uuid, uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.consume_translation_quota(uuid, uuid, integer, integer)
  to service_role;
