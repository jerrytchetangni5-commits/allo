-- ============================================================================
-- 06 — Corrections rendant le quota de traduction réellement atomique
--
-- Contexte : `01_schema.sql` créait `translation_usage` SANS la contrainte
-- `unique (user_id, call_id)`, alors que `05_relay_m3.sql` la déclare dans un
-- `create table if not exists` — qui devient un no-op sur une base où la table
-- existe déjà. Résultat : le `on conflict (user_id, call_id)` de
-- `consume_translation_quota` échoue en 42P10, l'erreur est masquée par un
-- `except: pass` côté backend, et le quota repasse par un repli
-- lire-puis-écrire non atomique (deux appels simultanés peuvent dépasser).
--
-- Ce fichier est RE-EXÉCUTABLE et sûr sur une base neuve comme sur une base
-- déjà migrée. Il ne supprime aucune donnée : s'il existe des doublons
-- (user_id, call_id), il s'arrête en erreur explicite pour exiger une fusion
-- manuelle plutôt que de choisir arbitrairement une ligne à jeter.
--
-- Ordre d'application : après 01, 02 et 05 (voir AGENTS.md).
-- ============================================================================

do $$
declare
  doublons integer;
  deja_presente boolean;
begin
  -- 1) Peut-on ajouter l'unicité sans perdre d'information ?
  select count(*) into doublons
  from (
    select user_id, call_id
    from public.translation_usage
    where call_id is not null
    group by user_id, call_id
    having count(*) > 1
  ) d;

  if doublons > 0 then
    raise exception
      'translation_usage : % couple(s) (user_id, call_id) en doublon. Fusionnez-les (additionner seconds) avant de rejouer cette migration.',
      doublons;
  end if;

  -- 2) Ajout idempotent de la contrainte attendue par la RPC.
  select exists (
    select 1
    from pg_constraint
    where conname = 'translation_usage_user_call_key'
      and conrelid = 'public.translation_usage'::regclass
  ) into deja_presente;

  if deja_presente then
    raise notice 'translation_usage_user_call_key : deja presente, rien a faire';
  else
    alter table public.translation_usage
      add constraint translation_usage_user_call_key unique (user_id, call_id);
    raise notice 'translation_usage_user_call_key : ajoutee';
  end if;
end
$$;

-- 3) La RPC doit rester reservee au service_role (elle contourne RLS).
revoke all on function public.consume_translation_quota(uuid, uuid, integer, integer) from public;
grant execute on function public.consume_translation_quota(uuid, uuid, integer, integer) to service_role;

-- 4) Vérification lisible dans l'éditeur SQL.
select
  c.conname                as contrainte,
  pg_get_constraintdef(c.oid) as definition
from pg_constraint c
where c.conrelid = 'public.translation_usage'::regclass
order by c.conname;
