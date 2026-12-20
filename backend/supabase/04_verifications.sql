-- =====================================================================
-- 04 — Vérifications (lecture seule, ne modifie rien)
-- Lève une exception au premier écart constaté.
-- À exécuter après 01, 02 et 05.
-- =====================================================================

-- 1. Tables attendues
do $$
declare
  attendues text[] := array[
    'profiles', 'contacts', 'conversations', 'conversation_members',
    'messages', 'voice_messages', 'voice_profiles', 'calls', 'translation_usage'
  ];
  t text;
begin
  foreach t in array attendues loop
    if not exists (select 1 from information_schema.tables
                   where table_schema = 'public' and table_name = t) then
      raise exception 'TABLE MANQUANTE : public.%', t;
    end if;
  end loop;
  raise notice 'OK : les 9 tables existent';
end $$;

-- 2. RLS active partout
do $$
declare
  t text;
  non_protegees text[] := '{}';
begin
  foreach t in array array['profiles', 'contacts', 'conversations',
                           'conversation_members', 'messages', 'voice_messages',
                           'voice_profiles', 'calls', 'translation_usage'] loop
    if not exists (select 1 from pg_tables
                   where schemaname = 'public' and tablename = t and rowsecurity = true) then
      non_protegees := non_protegees || t;
    end if;
  end loop;
  if array_length(non_protegees, 1) > 0 then
    raise exception 'RLS DESACTIVEE sur : %', array_to_string(non_protegees, ', ');
  end if;
  raise notice 'OK : RLS active sur les 9 tables';
end $$;

-- 3. Policies clés
do $$
declare
  attendues text[] := array[
    'profiles_select', 'profiles_insert_own', 'profiles_update_own',
    'contacts_all_own', 'conversations_select', 'conversations_insert',
    'members_select', 'members_insert', 'messages_select', 'messages_insert',
    'voice_messages_select', 'voice_profiles_select_own',
    'calls_select', 'translation_usage_select_own'
  ];
  p text;
begin
  foreach p in array attendues loop
    if not exists (select 1 from pg_policies where schemaname = 'public' and policyname = p) then
      raise exception 'POLICY MANQUANTE : %', p;
    end if;
  end loop;
  raise notice 'OK : les 14 policies attendues existent';
end $$;

-- La suppression vocale passe par FastAPI pour inclure l'effacement VoiceStudio.
do $$
begin
  if exists (select 1 from pg_policies
             where schemaname = 'public' and tablename = 'voice_profiles'
               and policyname = 'voice_profiles_delete_own') then
    raise exception 'SECURITE : la suppression directe de voice_profiles contourne VoiceStudio';
  end if;
  raise notice 'OK : le profil vocal ne peut être supprimé que via le relais';
end $$;

-- Les appels sont écrits par FastAPI uniquement afin d'appliquer ses contrôles.
do $$
begin
  if exists (select 1 from pg_policies
             where schemaname = 'public' and tablename = 'calls'
               and policyname in ('calls_insert', 'calls_update')) then
    raise exception 'SECURITE : les écritures directes sur public.calls sont encore autorisées';
  end if;
  raise notice 'OK : les écritures d''appels passent par le relais';
end $$;

-- L'ajout de membres est limité aux conversations créées par l'utilisateur,
-- aux contacts acceptés, et à deux membres par conversation.
do $$
begin
  if to_regprocedure('public.are_accepted_contacts(uuid,uuid)') is null then
    raise exception 'FONCTION MANQUANTE : public.are_accepted_contacts(uuid, uuid)';
  end if;
  if to_regprocedure('public.enforce_direct_conversation_member_limit()') is null then
    raise exception 'FONCTION MANQUANTE : public.enforce_direct_conversation_member_limit()';
  end if;
  if not exists (select 1 from pg_trigger
                 where tgname = 'conversation_members_direct_limit'
                   and not tgisinternal) then
    raise exception 'TRIGGER MANQUANT : conversation_members_direct_limit';
  end if;
  raise notice 'OK : les conversations sont réservées à deux contacts acceptés';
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

-- 6. Colonnes de décision de traduction dans calls (contrat backend)
do $$
declare
  c text;
begin
  foreach c in array array['translation_requested', 'translation_enabled',
                           'translation_unavailable_reason', 'caller_language',
                           'callee_language', 'end_reason'] loop
    if not exists (select 1 from information_schema.columns
                   where table_schema = 'public' and table_name = 'calls' and column_name = c) then
      raise exception 'COLONNE MANQUANTE : public.calls.%', c;
    end if;
  end loop;
  raise notice 'OK : colonnes de traduction présentes dans calls';
end $$;

-- 7. Fonction de quota : signature exacte et accès réservé au backend
do $$
declare
  f regprocedure := to_regprocedure('public.consume_translation_quota(uuid,uuid,integer,integer)');
begin
  if f is null then
    raise exception 'FONCTION MANQUANTE : public.consume_translation_quota(uuid, uuid, integer, integer)';
  end if;
  if (select pg_get_function_identity_arguments(f)) not like 'user_id uuid, call_id uuid, seconds integer, monthly_limit integer' then
    raise exception 'NOMS DE PARAMETRES DIFFERENTS de ceux attendus par le backend : %',
      pg_get_function_identity_arguments(f);
  end if;
  if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute') then
    raise exception 'SECURITE : consume_translation_quota est exécutable par anon ou authenticated';
  end if;
  if not has_function_privilege('service_role', f, 'execute') then
    raise exception 'consume_translation_quota n''est pas exécutable par service_role';
  end if;
  raise notice 'OK : consume_translation_quota conforme et réservée au backend';
end $$;
