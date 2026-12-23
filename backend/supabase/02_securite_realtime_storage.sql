-- =====================================================================
-- 02 — Sécurité (RLS), Realtime, Storage, trigger profil   (version 2)
-- Schéma : profiles, contacts, conversations, conversation_members,
--          messages, voice_messages, voice_profiles, calls
-- À exécuter dans Supabase > SQL Editor > Run. Réexécutable sans danger :
-- chaque policy est précédée d'un "drop policy if exists" sur son propre nom
-- (aucune purge globale : les policies ajoutées par d'autres sont conservées).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Fonctions utilitaires (security definer = évite les boucles de RLS)
-- ---------------------------------------------------------------------
create or replace function public.is_conversation_member(conv_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.conversation_members
    where conversation_id = conv_id and user_id = auth.uid()
  );
$$;

create or replace function public.is_conversation_creator(conv_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.conversations
    where id = conv_id and created_by = auth.uid()
  );
$$;

create or replace function public.are_accepted_contacts(user_a uuid, user_b uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.contacts c
    where c.statut = 'accepte'
      and c.user_id = user_a and c.contact_user_id = user_b
  ) and exists (
    select 1 from public.contacts c
    where c.statut = 'accepte'
      and c.user_id = user_b and c.contact_user_id = user_a
  );
$$;

create or replace function public.enforce_direct_conversation_member_limit()
returns trigger
language plpgsql security definer set search_path = public as $$
declare
  current_members integer;
begin
  if new.conversation_id is null or new.user_id is null then
    raise exception 'Un membre doit avoir une conversation et un utilisateur';
  end if;

  -- Sérialise les ajouts concurrents avant de vérifier la limite à deux.
  perform pg_advisory_xact_lock(
    hashtextextended('conversation_members:' || new.conversation_id::text, 0)
  );
  select count(*) into current_members
    from public.conversation_members cm
   where cm.conversation_id = new.conversation_id;
  if current_members >= 2 then
    raise exception 'Une conversation directe est limitée à deux membres'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists conversation_members_direct_limit on public.conversation_members;
create trigger conversation_members_direct_limit
  before insert on public.conversation_members
  for each row execute function public.enforce_direct_conversation_member_limit();

revoke all on function public.are_accepted_contacts(uuid, uuid) from public, anon;
grant execute on function public.are_accepted_contacts(uuid, uuid) to authenticated;

create or replace function public.can_access_message(msg_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from public.messages m
    join public.conversation_members cm on cm.conversation_id = m.conversation_id
    where m.id = msg_id and cm.user_id = auth.uid()
  );
$$;

-- ---------------------------------------------------------------------
-- 2. Activer la RLS sur toutes les tables
-- ---------------------------------------------------------------------
alter table public.profiles             enable row level security;
alter table public.contacts             enable row level security;
alter table public.conversations        enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages             enable row level security;
alter table public.voice_messages       enable row level security;
alter table public.voice_profiles       enable row level security;
alter table public.calls                enable row level security;

-- ---------------------------------------------------------------------
-- 3. Policies
-- Le backend FastAPI utilise la clé service_role (elle contourne la RLS)
-- pour écrire dans voice_messages et voice_profiles.
-- ---------------------------------------------------------------------

-- profiles : lecture du sien ou d'un contact accepté. La recherche globale
-- (notamment par numéro) doit passer par un endpoint contrôlé.
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.are_accepted_contacts(auth.uid(), id));

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated with check (id = auth.uid());

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- contacts : uniquement les siens
drop policy if exists "contacts_all_own" on public.contacts;
create policy "contacts_all_own" on public.contacts
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- conversations : créateur ou membre
drop policy if exists "conversations_select" on public.conversations;
create policy "conversations_select" on public.conversations
  for select to authenticated
  using (created_by = auth.uid() or public.is_conversation_member(id));

drop policy if exists "conversations_insert" on public.conversations;
create policy "conversations_insert" on public.conversations
  for insert to authenticated with check (created_by = auth.uid());

-- conversation_members : voir les membres de ses conversations ; seul le
-- créateur peut ajouter les participants, et ceux-ci doivent être contacts
-- acceptés. Le trigger ci-dessus limite la conversation à deux membres.
drop policy if exists "members_select" on public.conversation_members;
create policy "members_select" on public.conversation_members
  for select to authenticated
  using (user_id = auth.uid() or public.is_conversation_member(conversation_id));

drop policy if exists "members_insert" on public.conversation_members;
create policy "members_insert" on public.conversation_members
  for insert to authenticated
  with check (
    public.is_conversation_creator(conversation_id)
    and (user_id = auth.uid() or public.are_accepted_contacts(auth.uid(), user_id))
  );

-- messages : lire ceux de ses conversations, envoyer en son propre nom
drop policy if exists "messages_select" on public.messages;
create policy "messages_select" on public.messages
  for select to authenticated using (public.is_conversation_member(conversation_id));

drop policy if exists "messages_insert" on public.messages;
create policy "messages_insert" on public.messages
  for insert to authenticated
  with check (sender_id = auth.uid() and public.is_conversation_member(conversation_id));

-- voice_messages : lecture si on a accès au message lié (écriture par le backend)
drop policy if exists "voice_messages_select" on public.voice_messages;
create policy "voice_messages_select" on public.voice_messages
  for select to authenticated using (public.can_access_message(message_id));

-- voice_profiles : lecture du sien. Toute suppression passe par FastAPI pour
-- supprimer aussi l'empreinte distante dans VoiceStudio.
drop policy if exists "voice_profiles_select_own" on public.voice_profiles;
create policy "voice_profiles_select_own" on public.voice_profiles
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "voice_profiles_delete_own" on public.voice_profiles;

-- calls : visibles par l'appelant et le destinataire. Les écritures passent
-- par le relais FastAPI, qui vérifie les contacts et les transitions d'état.
drop policy if exists "calls_select" on public.calls;
create policy "calls_select" on public.calls
  for select to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid());

-- Retire les anciennes écritures directes qui permettaient de contourner les
-- contrôles de contact, d'appel actif et de transition du relais.
drop policy if exists "calls_insert" on public.calls;
drop policy if exists "calls_update" on public.calls;

-- ---------------------------------------------------------------------
-- 4. Index utiles
-- ---------------------------------------------------------------------
create index if not exists idx_messages_conv  on public.messages(conversation_id, created_at desc);
create index if not exists idx_members_user   on public.conversation_members(user_id);
create index if not exists idx_members_conv   on public.conversation_members(conversation_id);
create index if not exists idx_contacts_user  on public.contacts(user_id);
create index if not exists idx_voice_msg      on public.voice_messages(message_id);
create index if not exists idx_calls_caller   on public.calls(caller_id);
create index if not exists idx_calls_receiver on public.calls(receiver_id);

-- ---------------------------------------------------------------------
-- 5. Realtime : chat, notes vocales, appels entrants
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['messages', 'voice_messages', 'calls', 'conversation_members'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception
      when duplicate_object then
        null; -- deja ajoutee
      when undefined_object then
        -- Publication absente (projet Supabase non standard, base locale sans
        -- Realtime). Sans cette branche, l'erreur interrompait le script AVANT le
        -- trigger de creation de profil (section 6) et le bucket (section 7) :
        -- l'installation restait a moitie faite et silencieuse.
        raise notice 'publication supabase_realtime absente : Realtime non active pour %', t;
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 6. Création automatique du profil à l'inscription
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, username, nom, prenom, langue)
  values (
    new.id,
    split_part(coalesce(new.email, new.phone, new.id::text), '@', 1)
      || '_' || substr(new.id::text, 1, 4),
    coalesce(new.raw_user_meta_data->>'nom', ''),
    coalesce(new.raw_user_meta_data->>'prenom', ''),
    coalesce(new.raw_user_meta_data->>'langue', 'fr')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- 7. Storage : bucket privé pour les notes vocales
-- CONVENTION DE CHEMIN (à respecter par le backend et l'app) :
--     <user_id>/<message_id>.m4a
--   - <user_id>    = l'expéditeur de la note (propriétaire du dossier)
--   - <message_id> = messages.id, ce qui relie le fichier à sa ligne en base
-- Un utilisateur ne lit et ne supprime que SON dossier. Le destinataire
-- obtient l'audio via une URL signée générée par le backend (service_role).
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('voice-notes', 'voice-notes', false)
on conflict (id) do nothing;

-- Ancienne policy trop large (lecture de tout le bucket) : supprimée.
drop policy if exists "voice_notes_read_authenticated" on storage.objects;

drop policy if exists "voice_notes_upload_own_folder" on storage.objects;
create policy "voice_notes_upload_own_folder" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "voice_notes_read_own_folder" on storage.objects;
create policy "voice_notes_read_own_folder" on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);

-- Droit à l'effacement : l'utilisateur supprime ses propres fichiers.
drop policy if exists "voice_notes_delete_own_folder" on storage.objects;
create policy "voice_notes_delete_own_folder" on storage.objects
  for delete to authenticated
  using (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);
