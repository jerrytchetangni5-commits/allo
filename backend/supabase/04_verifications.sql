-- =====================================================================
-- 04 — Vérifications (lecture seule, ne modifie rien)
-- Lève une exception au premier écart constaté.
-- À exécuter après 01 et 02.
-- =====================================================================

-- 1. Tables attendues
do $$
declare
  attendues text[] := array[
    'profiles', 'contacts', 'conversations', 'conversation_members',
    'messages', 'voice_messages', 'voice_profiles', 'calls'
  ];
  t text;
begin
  foreach t in array attendues loop
    if not exists (select 1 from information_schema.tables
                   where table_schema = 'public' and table_name = t) then
      raise exception 'TABLE MANQUANTE : public.%', t;
    end if;
  end loop;
  raise notice 'OK : les 8 tables existent';
end $$;

-- 2. RLS active partout
do $$
declare
  t text;
  non_protegees text[] := '{}';
begin
  foreach t in array array['profiles', 'contacts', 'conversations',
                           'conversation_members', 'messages', 'voice_messages',
                           'voice_profiles', 'calls'] loop
    if not exists (select 1 from pg_tables
                   where schemaname = 'public' and tablename = t and rowsecurity = true) then
      non_protegees := non_protegees || t;
    end if;
  end loop;
  if array_length(non_protegees, 1) > 0 then
    raise exception 'RLS DESACTIVEE sur : %', array_to_string(non_protegees, ', ');
  end if;
  raise notice 'OK : RLS active sur les 8 tables';
end $$;

-- 3. Policies clés
do $$
declare
  attendues text[] := array[
    'profiles_select', 'profiles_insert_own', 'profiles_update_own',
    'contacts_all_own', 'conversations_select', 'conversations_insert',
    'members_select', 'members_insert', 'messages_select', 'messages_insert',
    'voice_messages_select', 'voice_profiles_select_own', 'voice_profiles_delete_own',
    'calls_select', 'calls_insert', 'calls_update'
  ];
  p text;
begin
  foreach p in array attendues loop
    if not exists (select 1 from pg_policies where schemaname = 'public' and policyname = p) then
      raise exception 'POLICY MANQUANTE : %', p;
    end if;
  end loop;
  raise notice 'OK : les 16 policies attendues existent';
end $$;

-- 4. AUCUNE policy de lecture globale sur le Storage (le contrôle qui compte)
do $$
declare p record;
begin
  for p in select policyname, qual from pg_policies
           where schemaname = 'storage' and tablename = 'objects' and cmd = 'SELECT' loop
    if p.qual is null or position('auth.uid()' in p.qual) = 0 then
      raise exception 'FUITE : la policy de lecture « % » ne restreint pas à auth.uid() : %',
        p.policyname, p.qual;
    end if;
  end loop;
  raise notice 'OK : aucune policy de lecture globale sur storage.objects';
end $$;

-- 5. Bucket privé
do $$
begin
  if not exists (select 1 from storage.buckets where id = 'voice-notes') then
    raise exception 'BUCKET MANQUANT : voice-notes';
  end if;
  if exists (select 1 from storage.buckets where id = 'voice-notes' and public = true) then
    raise exception 'SECURITE : le bucket voice-notes est public';
  end if;
  raise notice 'OK : bucket voice-notes privé';
end $$;
