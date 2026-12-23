-- 01 — Schéma exporté depuis la base réelle

create table if not exists public.calls (
  id uuid not null default gen_random_uuid(),
  caller_id uuid,
  receiver_id uuid,
  room_name text,
  statut character varying(20) default 'en_attente'::character varying,
  date_debut timestamp with time zone,
  date_fin timestamp with time zone,
  duree integer default 0,
  created_at timestamp with time zone default now(),
  translation_requested boolean default false,
  translation_enabled boolean default false,
  translation_unavailable_reason character varying(40),
  caller_language character varying(10),
  callee_language character varying(10),
  end_reason text,
  constraint appel_different CHECK ((caller_id <> receiver_id)),
  constraint raison_traduction_valide CHECK (((translation_unavailable_reason IS NULL) OR ((translation_unavailable_reason)::text = ANY ((ARRAY['not_requested'::character varying, 'same_language'::character varying, 'voice_missing'::character varying, 'quota_exhausted'::character varying])::text[])))),
  constraint statut_appel_valide CHECK (((statut)::text = ANY ((ARRAY['en_attente'::character varying, 'en_cours'::character varying, 'termine'::character varying, 'manque'::character varying, 'refuse'::character varying])::text[]))),
  constraint calls_pkey PRIMARY KEY (id),
  constraint calls_room_name_key UNIQUE (room_name)
);

create table if not exists public.contacts (
  id uuid not null default gen_random_uuid(),
  user_id uuid,
  contact_user_id uuid,
  statut character varying(20) default 'en_attente'::character varying,
  created_at timestamp with time zone default now(),
  constraint contact_different CHECK ((user_id <> contact_user_id)),
  constraint statut_contact_valide CHECK (((statut)::text = ANY ((ARRAY['en_attente'::character varying, 'accepte'::character varying, 'bloque'::character varying])::text[]))),
  constraint contacts_pkey PRIMARY KEY (id),
  constraint contact_unique UNIQUE (user_id, contact_user_id)
);

create table if not exists public.conversation_members (
  id uuid not null default gen_random_uuid(),
  conversation_id uuid,
  user_id uuid,
  joined_at timestamp with time zone default now(),
  constraint conversation_members_pkey PRIMARY KEY (id),
  constraint participant_unique UNIQUE (conversation_id, user_id)
);

create table if not exists public.conversations (
  id uuid not null default gen_random_uuid(),
  created_by uuid,
  created_at timestamp with time zone default now(),
  constraint conversations_pkey PRIMARY KEY (id)
);

create table if not exists public.messages (
  id uuid not null default gen_random_uuid(),
  conversation_id uuid,
  sender_id uuid,
  contenu text not null,
  langue_originale character varying(10) default 'fr'::character varying,
  created_at timestamp with time zone default now(),
  constraint langue_message_valide CHECK (((langue_originale)::text = ANY ((ARRAY['fr'::character varying, 'en'::character varying, 'es'::character varying])::text[]))),
  constraint messages_pkey PRIMARY KEY (id)
);

create table if not exists public.profiles (
  id uuid not null,
  username character varying(50) not null,
  nom character varying(100),
  prenom character varying(100),
  telephone character varying(20),
  langue character varying(10) default 'fr'::character varying,
  avatar_url text,
  statut character varying(20) default 'hors_ligne'::character varying,
  created_at timestamp with time zone default now(),
  constraint langue_valide CHECK (((langue)::text = ANY ((ARRAY['fr'::character varying, 'en'::character varying, 'es'::character varying])::text[]))),
  constraint profiles_pkey PRIMARY KEY (id),
  constraint profiles_telephone_key UNIQUE (telephone),
  constraint profiles_username_key UNIQUE (username)
);

create table if not exists public.translation_usage (
  id uuid not null default gen_random_uuid(),
  user_id uuid not null,
  call_id uuid,
  seconds integer not null,
  period date not null default (date_trunc('month'::text, (now() AT TIME ZONE 'utc'::text)))::date,
  created_at timestamp with time zone not null default now(),
  constraint translation_usage_period_first_of_month CHECK ((period = (date_trunc('month'::text, (period)::timestamp with time zone))::date)),
  constraint translation_usage_seconds_check CHECK ((seconds > 0)),
  constraint translation_usage_pkey PRIMARY KEY (id),
  -- Requise par le `on conflict (user_id, call_id)` de consume_translation_quota :
  -- sans elle, l'appel RPC echoue en 42P10 et le quota retombe sur un repli non atomique.
  constraint translation_usage_user_call_key UNIQUE (user_id, call_id)
);

create table if not exists public.voice_messages (
  id uuid not null default gen_random_uuid(),
  message_id uuid,
  audio_original_url text,
  audio_traduit_url text,
  transcription text,
  traduction text,
  langue_originale character varying(10),
  langue_destination character varying(10),
  statut character varying(30) default 'en_attente'::character varying,
  created_at timestamp with time zone default now(),
  constraint statut_audio_valide CHECK (((statut)::text = ANY ((ARRAY['en_attente'::character varying, 'en_traitement'::character varying, 'termine'::character varying, 'erreur'::character varying])::text[]))),
  constraint voice_messages_pkey PRIMARY KEY (id),
  constraint voice_messages_message_id_key UNIQUE (message_id)
);

create table if not exists public.voice_profiles (
  id uuid not null default gen_random_uuid(),
  user_id uuid,
  voicestudio_profile_id text,
  langue character varying(10),
  consentement boolean default false,
  consentement_date timestamp with time zone,
  created_at timestamp with time zone default now(),
  constraint voice_profiles_pkey PRIMARY KEY (id),
  constraint voice_profiles_user_id_key UNIQUE (user_id),
  constraint voice_profiles_voicestudio_profile_id_key UNIQUE (voicestudio_profile_id)
);

-- Clés étrangères
-- Ajout idempotent : un `alter table ... add constraint` nu échoue au deuxieme passage
-- (`duplicate_object`), ce qui rendait ce fichier non rejouable. On teste l'existence
-- dans pg_constraint avant chaque ajout.
do $$
declare
  item record;
begin
  for item in
    select * from (values
      ('public.calls', 'calls_caller_id_fkey', 'FOREIGN KEY (caller_id) REFERENCES public.profiles(id)'),
      ('public.calls', 'calls_receiver_id_fkey', 'FOREIGN KEY (receiver_id) REFERENCES public.profiles(id)'),
      ('public.contacts', 'contacts_contact_user_id_fkey', 'FOREIGN KEY (contact_user_id) REFERENCES public.profiles(id) ON DELETE CASCADE'),
      ('public.contacts', 'contacts_user_id_fkey', 'FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE'),
      ('public.conversation_members', 'conversation_members_conversation_id_fkey', 'FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE'),
      ('public.conversation_members', 'conversation_members_user_id_fkey', 'FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE'),
      ('public.conversations', 'conversations_created_by_fkey', 'FOREIGN KEY (created_by) REFERENCES public.profiles(id)'),
      ('public.messages', 'messages_conversation_id_fkey', 'FOREIGN KEY (conversation_id) REFERENCES public.conversations(id) ON DELETE CASCADE'),
      ('public.messages', 'messages_sender_id_fkey', 'FOREIGN KEY (sender_id) REFERENCES public.profiles(id)'),
      ('public.profiles', 'profiles_id_fkey', 'FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE'),
      ('public.translation_usage', 'translation_usage_call_id_fkey', 'FOREIGN KEY (call_id) REFERENCES public.calls(id) ON DELETE SET NULL'),
      ('public.translation_usage', 'translation_usage_user_id_fkey', 'FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE'),
      ('public.voice_messages', 'voice_messages_message_id_fkey', 'FOREIGN KEY (message_id) REFERENCES public.messages(id) ON DELETE CASCADE'),
      ('public.voice_profiles', 'voice_profiles_user_id_fkey', 'FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE')
    ) as t(tbl, nom, definition)
  loop
    if not exists (
      select 1 from pg_constraint
      where conname = item.nom and conrelid = item.tbl::regclass
    ) then
      execute format('alter table %s add constraint %I %s', item.tbl, item.nom, item.definition);
    end if;
  end loop;
end
$$;