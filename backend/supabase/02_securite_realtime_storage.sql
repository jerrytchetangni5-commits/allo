-- =====================================================================
-- 02 — Sécurité (RLS), Realtime, Storage, trigger profil
-- Adapté au schéma réel : profiles, contacts, conversations,
-- conversation_members, messages, voice_messages, voice_profiles, calls
-- À exécuter UNE fois dans Supabase > SQL Editor > Run
-- Le script peut être relancé sans danger.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Repartir propre : supprime d'anciennes policies éventuelles
-- ---------------------------------------------------------------------
do $$
declare r record;
begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public' loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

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
-- Rappel : le backend FastAPI utilise la clé service_role (elle contourne
-- la RLS) pour écrire dans voice_messages et voice_profiles.
-- ---------------------------------------------------------------------

-- profiles : tout utilisateur connecté peut chercher/lire, modifier le sien
create policy "profiles_select" on public.profiles
  for select to authenticated using (true);
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated with check (id = auth.uid());
create policy "profiles_update_own" on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- contacts : uniquement les siens
create policy "contacts_all_own" on public.contacts
  for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- conversations : créateur ou membre
create policy "conversations_select" on public.conversations
  for select to authenticated
  using (created_by = auth.uid() or public.is_conversation_member(id));
create policy "conversations_insert" on public.conversations
  for insert to authenticated with check (created_by = auth.uid());

-- conversation_members : voir les membres de ses conversations ;
-- s'ajouter soi-même ou ajouter quelqu'un dans une conversation qu'on a créée
create policy "members_select" on public.conversation_members
  for select to authenticated
  using (user_id = auth.uid() or public.is_conversation_member(conversation_id));
create policy "members_insert" on public.conversation_members
  for insert to authenticated
  with check (user_id = auth.uid() or public.is_conversation_creator(conversation_id));

-- messages : lire ceux de ses conversations, envoyer en son propre nom
create policy "messages_select" on public.messages
  for select to authenticated using (public.is_conversation_member(conversation_id));
create policy "messages_insert" on public.messages
  for insert to authenticated
  with check (sender_id = auth.uid() and public.is_conversation_member(conversation_id));

-- voice_messages : lecture si on a accès au message lié (écriture par le backend)
create policy "voice_messages_select" on public.voice_messages
  for select to authenticated using (public.can_access_message(message_id));

-- voice_profiles : voir et supprimer le sien (création/consentement via backend)
create policy "voice_profiles_select_own" on public.voice_profiles
  for select to authenticated using (user_id = auth.uid());
create policy "voice_profiles_delete_own" on public.voice_profiles
  for delete to authenticated using (user_id = auth.uid());

-- calls : visibles par l'appelant et le destinataire
create policy "calls_select" on public.calls
  for select to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid());
create policy "calls_insert" on public.calls
  for insert to authenticated with check (caller_id = auth.uid());
create policy "calls_update" on public.calls
  for update to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid());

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
    exception when duplicate_object then
      null; -- déjà ajoutée
    end;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 6. Création automatique du profil à l'inscription
-- Les valeurs par défaut évitent de bloquer l'inscription si une colonne
-- est NOT NULL. nom/prenom/langue peuvent être passés dans les metadata.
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
-- Convention de chemin : <user_id>/<fichier>.m4a
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('voice-notes', 'voice-notes', false)
on conflict (id) do nothing;

drop policy if exists "voice_notes_upload_own_folder" on storage.objects;
create policy "voice_notes_upload_own_folder" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "voice_notes_read_authenticated" on storage.objects;
create policy "voice_notes_read_authenticated" on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-notes');
