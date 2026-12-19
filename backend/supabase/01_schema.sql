-- =====================================================================
-- REQUÊTE D'EXPORT DU SCHÉMA (lecture seule, ne modifie rien)
-- À lancer dans Supabase > SQL Editor > Run.
-- Elle renvoie UNE cellule contenant un script SQL complet :
--   1) les CREATE TABLE (colonnes, défauts, clés primaires, uniques, checks)
--   2) puis les clés étrangères (ALTER TABLE), pour éviter les problèmes d'ordre
-- Copie le contenu de la cellule dans backend/supabase/01_schema.sql
-- =====================================================================

with tables as (
  select c.oid, c.relname
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relkind = 'r'
    and c.relname in ('profiles', 'contacts', 'conversations', 'conversation_members',
                      'messages', 'voice_messages', 'voice_profiles', 'calls')
),
creates as (
  select
    t.relname,
    format(
      E'create table if not exists public.%I (\n%s%s\n);',
      t.relname,
      (
        select string_agg(
                 format('  %I %s%s%s',
                        a.attname,
                        format_type(a.atttypid, a.atttypmod),
                        case when a.attnotnull then ' not null' else '' end,
                        case when d.adbin is not null
                             then ' default ' || pg_get_expr(d.adbin, d.adrelid)
                             else '' end),
                 E',\n' order by a.attnum)
        from pg_attribute a
        left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
        where a.attrelid = t.oid and a.attnum > 0 and not a.attisdropped
      ),
      coalesce((
        select string_agg(
                 format(E',\n  constraint %I %s', con.conname, pg_get_constraintdef(con.oid)),
                 '' order by con.contype, con.conname)
        from pg_constraint con
        where con.conrelid = t.oid and con.contype in ('p', 'u', 'c')
      ), '')
    ) as ddl
  from tables t
),
fks as (
  select
    t.relname,
    format('alter table public.%I add constraint %I %s;',
           t.relname, con.conname, pg_get_constraintdef(con.oid)) as ddl
  from tables t
  join pg_constraint con on con.conrelid = t.oid and con.contype = 'f'
)
select
  E'-- 01 — Schéma exporté depuis la base réelle\n\n'
  || (select string_agg(ddl, E'\n\n' order by relname) from creates)
  || E'\n\n-- Clés étrangères\n'
  || coalesce((select string_agg(ddl, E'\n' order by relname, ddl) from fks), '')
  as schema_sql;
