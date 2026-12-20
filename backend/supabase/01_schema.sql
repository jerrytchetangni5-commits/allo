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
  constraint translation_usage_pkey PRIMARY KEY (id)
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
alter table public.calls add constraint calls_caller_id_fkey FOREIGN KEY (caller_id) REFERENCES profiles(id);
alter table public.calls add constraint calls_receiver_id_fkey FOREIGN KEY (receiver_id) REFERENCES profiles(id);
alter table public.contacts add constraint contacts_contact_user_id_fkey FOREIGN KEY (contact_user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.contacts add constraint contacts_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.conversation_members add constraint conversation_members_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE;
alter table public.conversation_members add constraint conversation_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.conversations add constraint conversations_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id);
alter table public.messages add constraint messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE;
alter table public.messages add constraint messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES profiles(id);
alter table public.profiles add constraint profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.translation_usage add constraint translation_usage_call_id_fkey FOREIGN KEY (call_id) REFERENCES calls(id) ON DELETE SET NULL;
alter table public.translation_usage add constraint translation_usage_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.voice_messages add constraint voice_messages_message_id_fkey FOREIGN KEY (message_id) REFERENCES messages(id) ON DELETE CASCADE;
alter table public.voice_profiles add constraint voice_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;