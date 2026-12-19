-- =====================================================================
-- 03 — Données de test
-- PRÉREQUIS : avoir créé dans Authentication > Users les 2 comptes
--   test1@example.com  et  test2@example.com  (avec "Auto Confirm User")
-- À exécuter APRÈS 02_securite_realtime_storage.sql
-- =====================================================================

do $$
declare
  u1   uuid;
  u2   uuid;
  conv uuid;
begin
  select id into u1 from auth.users where email = 'test1@example.com';
  select id into u2 from auth.users where email = 'test2@example.com';

  if u1 is null or u2 is null then
    raise exception 'Crée d''abord test1@example.com et test2@example.com dans Authentication > Users';
  end if;

  -- Profils (créés automatiquement par le trigger, on les complète)
  update public.profiles set prenom = 'Alice', nom = 'Test', langue = 'fr' where id = u1;
  update public.profiles set prenom = 'Bob',   nom = 'Test', langue = 'en' where id = u2;

  -- Contacts réciproques
  insert into public.contacts (user_id, contact_user_id) values (u1, u2), (u2, u1);

  -- Conversation 1-à-1 avec ses deux membres
  insert into public.conversations (created_by) values (u1) returning id into conv;
  insert into public.conversation_members (conversation_id, user_id)
  values (conv, u1), (conv, u2);

  -- Messages de test
  insert into public.messages (conversation_id, sender_id, contenu, langue_originale)
  values
    (conv, u1, 'Bonjour Bob, comment vas-tu ?', 'fr'),
    (conv, u2, 'Hi Alice, I am fine, thanks!',  'en');

  raise notice 'Données de test créées. Conversation : %', conv;
end $$;

-- ---------------------------------------------------------------------
-- Vérifications (chaque requête doit renvoyer des lignes)
-- ---------------------------------------------------------------------
select id, username, prenom, nom, langue from public.profiles;

select c.id as conversation_id, p.prenom as membre
from public.conversations c
join public.conversation_members cm on cm.conversation_id = c.id
join public.profiles p on p.id = cm.user_id;

select m.contenu, m.langue_originale, p.prenom as expediteur, m.created_at
from public.messages m
join public.profiles p on p.id = m.sender_id
order by m.created_at;
