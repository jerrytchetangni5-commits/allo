-- =============================================================================
-- Translation Phone — schéma initial
-- Source de vérité du schéma : ce fichier (les modèles SQLAlchemy du relais le reflètent).
-- Le relais se connecte avec le rôle `postgres` (contourne la RLS) ; la RLS protège
-- les accès directs des clients (supabase-js, Realtime).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Types
-- -----------------------------------------------------------------------------
create type public.voice_profile_status as enum ('pending', 'active', 'revoked');

create type public.call_status as enum (
  'ringing', 'accepted', 'rejected', 'cancelled', 'missed', 'ended', 'failed'
);

-- -----------------------------------------------------------------------------
-- Fonctions génériques
-- -----------------------------------------------------------------------------
create function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- Langues (table de référence : la phase 2 ajoute des lignes, pas des migrations)
-- -----------------------------------------------------------------------------
create table public.languages (
  code        text primary key,
  label       text not null,
  enabled     boolean not null default true,
  created_at  timestamptz not null default now(),
  constraint languages_code_format_check check (code ~ '^[a-z]{2,3}$')
);

insert into public.languages (code, label) values
  ('fr', 'Français'),
  ('en', 'English'),
  ('es', 'Español');

-- -----------------------------------------------------------------------------
-- Profils utilisateurs (1:1 avec auth.users)
-- -----------------------------------------------------------------------------
create table public.profiles (
  id                          uuid primary key references auth.users (id) on delete cascade,
  username                    text not null,
  display_name                text not null,
  phone                       text,  -- renseigné uniquement après vérification SMS (Supabase Auth)
  language_code               text not null references public.languages (code),
  adult_declared_at           timestamptz,
  processing_consent_version  text,
  processing_consent_at       timestamptz,
  created_at                  timestamptz not null default now(),
  updated_at                  timestamptz not null default now(),
  constraint profiles_username_key unique (username),
  constraint profiles_username_format_check check (username ~ '^[a-z0-9_]{3,30}$'),
  constraint profiles_display_name_length_check check (char_length(display_name) between 1 and 80),
  constraint profiles_phone_format_check check (phone is null or phone ~ '^\+[1-9][0-9]{6,14}$'),
  constraint profiles_consent_consistency_check check (
    (processing_consent_version is null) = (processing_consent_at is null)
  )
);

create unique index profiles_phone_key on public.profiles (phone) where phone is not null;
-- Recherche par préfixe (LIKE 'abc%') quelle que soit la collation de la base
create index profiles_username_prefix_idx on public.profiles (username text_pattern_ops);
create index profiles_display_name_prefix_idx on public.profiles (lower(display_name) text_pattern_ops);

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

-- -----------------------------------------------------------------------------
-- Empreintes vocales (aucun audio en base : seulement l'identifiant côté VoiceStudio)
-- -----------------------------------------------------------------------------
create table public.voice_profiles (
  id                       uuid primary key default gen_random_uuid(),
  user_id                  uuid not null references public.profiles (id) on delete cascade,
  voicestudio_profile_id   text not null,
  language_code            text not null references public.languages (code),
  status                   public.voice_profile_status not null default 'pending',
  consent_version          text,
  consent_recorded_at      timestamptz,
  created_at               timestamptz not null default now(),
  updated_at               timestamptz not null default now(),
  constraint voice_profiles_voicestudio_profile_id_key unique (voicestudio_profile_id),
  constraint voice_profiles_active_requires_consent_check check (
    status <> 'active' or (consent_version is not null and consent_recorded_at is not null)
  )
);

-- Une empreinte active et une empreinte en attente au plus par utilisateur
-- (permet le réenregistrement : nouvelle empreinte "pending" pendant que l'ancienne reste "active")
create unique index voice_profiles_one_active_per_user
  on public.voice_profiles (user_id) where status = 'active';
create unique index voice_profiles_one_pending_per_user
  on public.voice_profiles (user_id) where status = 'pending';

create trigger voice_profiles_set_updated_at
  before update on public.voice_profiles
  for each row execute function public.set_updated_at();

-- File de purge : toute suppression d'une empreinte (action utilisateur, révocation du consentement,
-- suppression du compte en cascade) planifie la suppression côté VoiceStudio.
-- Le relais traite la file ; un 404 de VoiceStudio vaut succès.
create table public.voice_purge_queue (
  id                       bigint generated always as identity primary key,
  voicestudio_profile_id   text not null,
  requested_at             timestamptz not null default now(),
  processed_at             timestamptz,
  attempts                 integer not null default 0,
  last_error               text
);

create index voice_purge_queue_pending_idx
  on public.voice_purge_queue (requested_at) where processed_at is null;

create function public.enqueue_voice_purge()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  insert into public.voice_purge_queue (voicestudio_profile_id)
  values (old.voicestudio_profile_id);
  return old;
end;
$$;

create trigger voice_profiles_enqueue_purge
  after delete on public.voice_profiles
  for each row execute function public.enqueue_voice_purge();

-- -----------------------------------------------------------------------------
-- Contacts
-- -----------------------------------------------------------------------------
create table public.contacts (
  owner_id    uuid not null references public.profiles (id) on delete cascade,
  contact_id  uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (owner_id, contact_id),
  constraint contacts_not_self_check check (owner_id <> contact_id)
);

create index contacts_contact_id_idx on public.contacts (contact_id);

-- -----------------------------------------------------------------------------
-- Appareils (jetons de notification push)
-- -----------------------------------------------------------------------------
create table public.devices (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles (id) on delete cascade,
  platform      text not null,
  push_token    text not null,
  app_version   text,
  last_seen_at  timestamptz not null default now(),
  created_at    timestamptz not null default now(),
  constraint devices_push_token_key unique (push_token),
  constraint devices_platform_check check (platform in ('android', 'ios'))
);

create index devices_user_id_idx on public.devices (user_id);

-- -----------------------------------------------------------------------------
-- Appels (salle LiveKit = "call_" || id)
-- -----------------------------------------------------------------------------
create table public.calls (
  id                   uuid primary key default gen_random_uuid(),
  caller_id            uuid not null references public.profiles (id) on delete cascade,
  callee_id            uuid not null references public.profiles (id) on delete cascade,
  status               public.call_status not null default 'ringing',
  translation_enabled  boolean not null default false,
  caller_language      text not null references public.languages (code),
  callee_language      text not null references public.languages (code),
  created_at           timestamptz not null default now(),
  answered_at          timestamptz,
  ended_at             timestamptz,
  end_reason           text,
  constraint calls_distinct_parties_check check (caller_id <> callee_id),
  constraint calls_translation_languages_check check (
    not translation_enabled or caller_language <> callee_language
  ),
  constraint calls_timeline_check check (
    ended_at is null or answered_at is null or ended_at >= answered_at
  )
);

create index calls_caller_history_idx on public.calls (caller_id, created_at desc);
create index calls_callee_history_idx on public.calls (callee_id, created_at desc);
create index calls_active_idx on public.calls (status, created_at)
  where status in ('ringing', 'accepted');

-- Clôture paresseuse des appels oubliés (sonnerie sans réponse, client disparu).
-- Appelée par le relais avant chaque contrôle de disponibilité ; planifiable avec pg_cron.
create function public.expire_stale_calls(
  ring_timeout  interval default interval '45 seconds',
  max_duration  interval default interval '4 hours'
)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  v_missed  integer;
  v_failed  integer;
begin
  update public.calls
     set status = 'missed', ended_at = now(), end_reason = 'ring_timeout'
   where status = 'ringing' and created_at < now() - ring_timeout;
  get diagnostics v_missed = row_count;

  update public.calls
     set status = 'failed', ended_at = now(), end_reason = 'max_duration'
   where status = 'accepted' and answered_at < now() - max_duration;
  get diagnostics v_failed = row_count;

  return v_missed + v_failed;
end;
$$;

-- -----------------------------------------------------------------------------
-- Quota de traduction : une ligne par tranche de parole traduite (locuteur = user_id)
-- -----------------------------------------------------------------------------
create table public.translation_usage (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  call_id     uuid references public.calls (id) on delete set null,
  seconds     integer not null,
  period      date not null default (date_trunc('month', timezone('utc', now())))::date,
  created_at  timestamptz not null default now(),
  constraint translation_usage_seconds_check check (seconds > 0)
);

create index translation_usage_user_period_idx on public.translation_usage (user_id, period);

-- Consomme du quota de façon atomique (verrou par utilisateur) sans jamais dépasser la limite.
-- Renvoie les secondes réellement accordées et le solde restant du mois.
create function public.consume_translation_quota(
  p_user_id        uuid,
  p_call_id        uuid,
  p_seconds        integer,
  p_monthly_limit  integer
)
returns table (granted integer, remaining integer)
language plpgsql
set search_path = ''
as $$
declare
  v_period  date := (date_trunc('month', timezone('utc', now())))::date;
  v_used    integer;
  v_grant   integer;
begin
  if p_seconds is null or p_seconds <= 0 then
    raise exception 'p_seconds doit être strictement positif' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('quota:' || p_user_id::text, 0));

  select coalesce(sum(u.seconds), 0)::integer
    into v_used
    from public.translation_usage u
   where u.user_id = p_user_id and u.period = v_period;

  v_grant := greatest(0, least(p_seconds, p_monthly_limit - v_used));

  if v_grant > 0 then
    insert into public.translation_usage (user_id, call_id, seconds, period)
    values (p_user_id, p_call_id, v_grant, v_period);
  end if;

  return query select v_grant, greatest(0, p_monthly_limit - v_used - v_grant);
end;
$$;

-- -----------------------------------------------------------------------------
-- Signalements et journal d'audit (accès réservé au relais)
-- -----------------------------------------------------------------------------
create table public.reports (
  id                uuid primary key default gen_random_uuid(),
  reporter_id       uuid not null references public.profiles (id) on delete cascade,
  reported_user_id  uuid not null references public.profiles (id) on delete cascade,
  call_id           uuid references public.calls (id) on delete set null,
  reason            text not null,
  details           text,
  status            text not null default 'open',
  created_at        timestamptz not null default now(),
  constraint reports_not_self_check check (reporter_id <> reported_user_id),
  constraint reports_reason_check check (
    reason in ('harassment', 'impersonation', 'voice_cloning_without_consent', 'spam', 'other')
  ),
  constraint reports_status_check check (status in ('open', 'reviewing', 'closed')),
  constraint reports_details_length_check check (details is null or char_length(details) <= 2000)
);

create index reports_reported_user_id_idx on public.reports (reported_user_id);

create table public.audit_log (
  id           bigint generated always as identity primary key,
  actor_id     uuid references public.profiles (id) on delete set null,
  action       text not null,
  target_type  text,
  target_id    text,
  metadata     jsonb not null default '{}'::jsonb,
  created_at   timestamptz not null default now()
);

create index audit_log_actor_idx on public.audit_log (actor_id, created_at desc);
create index audit_log_action_idx on public.audit_log (action, created_at desc);

-- -----------------------------------------------------------------------------
-- Sécurité : moindre privilège + RLS
-- -----------------------------------------------------------------------------
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from anon, authenticated;

-- Les fonctions mutantes ne sont pas appelables via l'API REST (/rpc) par les clients
revoke all on function public.set_updated_at() from public, anon, authenticated;
revoke all on function public.enqueue_voice_purge() from public, anon, authenticated;
revoke all on function public.expire_stale_calls(interval, interval) from public, anon, authenticated;
revoke all on function public.consume_translation_quota(uuid, uuid, integer, integer)
  from public, anon, authenticated;
grant execute on function public.expire_stale_calls(interval, interval) to service_role;
grant execute on function public.consume_translation_quota(uuid, uuid, integer, integer)
  to service_role;

alter table public.languages          enable row level security;
alter table public.profiles           enable row level security;
alter table public.voice_profiles     enable row level security;
alter table public.voice_purge_queue  enable row level security;
alter table public.contacts           enable row level security;
alter table public.devices            enable row level security;
alter table public.calls              enable row level security;
alter table public.translation_usage  enable row level security;
alter table public.reports            enable row level security;
alter table public.audit_log          enable row level security;

-- Lecture seule pour les clients ; toute écriture passe par le relais.
-- voice_profiles, voice_purge_queue, devices, reports, audit_log : RLS sans policy = accès refusé.
grant select on public.languages to anon, authenticated;
grant select on public.profiles, public.contacts, public.calls, public.translation_usage
  to authenticated;

create policy languages_select_enabled on public.languages
  for select to anon, authenticated
  using (enabled);

create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = (select auth.uid()));

create policy contacts_select_own on public.contacts
  for select to authenticated
  using (owner_id = (select auth.uid()));

create policy calls_select_participant on public.calls
  for select to authenticated
  using ((select auth.uid()) in (caller_id, callee_id));

create policy translation_usage_select_own on public.translation_usage
  for select to authenticated
  using (user_id = (select auth.uid()));

-- -----------------------------------------------------------------------------
-- Realtime : notification d'appel entrant au premier plan (la RLS filtre par participant)
-- -----------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.calls;
  end if;
end;
$$;
