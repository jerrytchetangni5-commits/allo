# Branche `feature/supabase` — ce qu'il reste à faire

**Destinataire** : propriétaire de la branche `feature/supabase`
**Rédigé le** : 18/12/2026
**Par** : revue du travail Supabase (schéma, RLS, Realtime, Storage)

---

## 0. Comment lire ce document

Ton travail a été relu **sans être modifié**. Rien n'a été commité sur `feature/supabase` :
ton `git push` ne produira donc aucun conflit. Ce document liste ce qu'il reste à faire,
avec les extraits exacts à remplacer.

Les constats marqués **« vérifié »** viennent d'un sondage de la base réelle
(`unifsjiijuzwvpadslbu.supabase.co`) via l'API REST, pas d'une lecture de code.

Deux tâches sont **critiques** (sécurité et reproductibilité), les autres sont des
améliorations. Fais les tâches 1 à 3 et la branche est bonne.

| # | Tâche | Gravité | Fichier |
|---|---|---|---|
| 1 | Fuite de confidentialité sur les notes vocales | 🔴 **critique** | `02_...sql` ligne 195 |
| 2 | Le schéma (01) n'est pas versionné | 🔴 **critique** | manquant |
| 3 | `calls_update` sans `WITH CHECK` | 🟠 important | `02_...sql` ligne 122 |
| 4 | La purge des policies détruit tout | 🟡 moyen | `02_...sql` ligne 12 |
| 5 | `03` n'est pas réexécutable | 🟡 moyen | `03_...sql` |
| 6 | `.env.example` contient l'URL réelle | 🟡 moyen | `backend/.env.example` |
| 7 | `voice_messages` sans chemin de stockage | 🟡 à documenter | schéma |
| 8 | `profiles` lisible par tout compte | 🟡 à décider | `02_...sql` ligne 71 |
| 9 | Deux schémas concurrents dans le dépôt | 🟡 à clarifier | `docs/contrat-relay/` |

---

## 1. 🔴 CRITIQUE — fuite de confidentialité sur les notes vocales

**Fichier** : `backend/supabase/02_securite_realtime_storage.sql`, lignes 195-198.

**Le problème** : la policy de lecture du bucket ne filtre pas sur l'utilisateur.

```sql
-- ACTUEL — à remplacer
drop policy if exists "voice_notes_read_authenticated" on storage.objects;
create policy "voice_notes_read_authenticated" on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-notes');
```

`using (bucket_id = 'voice-notes')` est vrai pour **toute ligne du bucket**. N'importe quel
utilisateur connecté peut donc lister et télécharger **toutes les notes vocales de tout le
monde** — y compris celles de conversations auxquelles il n'appartient pas. Pour une
messagerie privée, c'est le défaut le plus grave possible.

**Correctif** : restreindre à son propre dossier, et laisser le backend distribuer l'accès
au destinataire par **URL signée** (clé `service_role`, qui contourne la RLS).

```sql
-- CORRECTIF
drop policy if exists "voice_notes_read_authenticated" on storage.objects;
drop policy if exists "voice_notes_read_own_folder" on storage.objects;
create policy "voice_notes_read_own_folder" on storage.objects
  for select to authenticated
  using (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);

-- Droit à l'effacement : l'utilisateur supprime ses propres fichiers.
drop policy if exists "voice_notes_delete_own_folder" on storage.objects;
create policy "voice_notes_delete_own_folder" on storage.objects
  for delete to authenticated
  using (bucket_id = 'voice-notes' and (storage.foldername(name))[1] = auth.uid()::text);
```

> **Important** : ce correctif doit être **réappliqué dans Supabase** (SQL Editor), pas
> seulement écrit dans le fichier. Tant qu'il n'est pas exécuté, la base reste ouverte.

---

## 2. 🔴 CRITIQUE — le schéma n'est pas versionné

**Constat** : `02` et `03` supposent un schéma qui n'existe dans **aucun fichier du
dépôt**. Un camarade qui clone le projet ne peut pas recréer la base.

Vérifié par sondage : les 8 tables existent bien dans **ta** base, donc le schéma a été
créé ailleurs (Dashboard Supabase) mais jamais exporté.

| Tables présentes en base | Tables absentes en base |
|---|---|
| `profiles`, `contacts`, `conversations`, `conversation_members`, `messages`, `voice_messages`, `voice_profiles`, `calls` | `languages`, `translation_usage` |

**À faire** : exécuter cette requête dans **SQL Editor**, puis commiter le résultat sous
`backend/supabase/01_schema.sql`.

```sql
-- Exporte la définition exacte des tables (lecture seule, ne modifie rien)
select
  c.table_name,
  c.ordinal_position as pos,
  c.column_name,
  c.data_type,
  c.is_nullable,
  c.column_default
from information_schema.columns c
join information_schema.tables t
  on t.table_schema = c.table_schema and t.table_name = c.table_name
where c.table_schema = 'public' and t.table_type = 'BASE TABLE'
order by c.table_name, c.ordinal_position;
```

Et pour avoir les contraintes (clés, uniques, checks) :

```sql
select
  tc.table_name,
  tc.constraint_type,
  tc.constraint_name,
  pg_get_constraintdef(pc.oid) as definition
from information_schema.table_constraints tc
join pg_constraint pc on pc.conname = tc.constraint_name
where tc.table_schema = 'public'
order by tc.table_name, tc.constraint_type;
```

Une alternative plus propre, si tu as le CLI Supabase et le mot de passe de la base :

```bash
supabase db dump --schema public -f backend/supabase/01_schema.sql
```

---

## 3. 🟠 `calls_update` sans `WITH CHECK`

**Fichier** : `backend/supabase/02_securite_realtime_storage.sql`, lignes 122-124.

```sql
-- ACTUEL
create policy "calls_update" on public.calls
  for update to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid());
```

`using` filtre **les lignes lisibles** ; il ne contrôle pas ce qui est **écrit**. Un
participant peut donc modifier une ligne autorisée pour y placer `caller_id` ou
`receiver_id` d'un autre utilisateur — la ligne change alors de propriétaire.

```sql
-- CORRECTIF
create policy "calls_update" on public.calls
  for update to authenticated
  using (caller_id = auth.uid() or receiver_id = auth.uid())
  with check (caller_id = auth.uid() or receiver_id = auth.uid());
```

---

## 4. 🟡 La purge initiale détruit toutes les policies du schéma public

**Fichier** : `02_...sql`, lignes 12-18.

```sql
do $$
declare r record;
begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public' loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;
```

Ce bloc supprime **toutes** les policies du schéma `public`, y compris celles d'un futur
travail (quotas, appels, audit) qui n'ont rien à voir avec RLS. Réexécuter `02` plus tard
effacerait donc la sécurité ajoutée par quelqu'un d'autre, sans prévenir.

**Suggestion** : supprimer ces 6 lignes, et compter sur les `drop policy if exists "<nom>"`
déjà présents avant chaque `create policy` (il y en a pour chacune des 16 policies). C'est
suffisant pour rendre le script réexécutable, sans effet de bord.

---

## 5. 🟡 `03_donnees_test.sql` n'est pas réexécutable

L'en-tête de `02` annonce « le script peut être relancé sans danger » — vrai pour `02`,
faux pour `03`. Aucun `insert` n'a de `on conflict` :

```sql
insert into public.contacts (user_id, contact_user_id) values (u1, u2), (u2, u1);
```

Deuxième exécution → violation de la contrainte d'unicité sur la paire de contacts. Et
chaque exécution crée une **nouvelle** conversation avec deux nouveaux messages, donc les
données de test se multiplient.

**Suggestion** : `on conflict do nothing` sur `contacts` et `conversation_members`, et
garder la conversation existante :

```sql
insert into public.contacts (user_id, contact_user_id) values (u1, u2), (u2, u1)
on conflict do nothing;

-- Réutilise la conversation existante entre les deux comptes s'il y en a une.
select c.id into conv
from public.conversations c
join public.conversation_members cm1 on cm1.conversation_id = c.id and cm1.user_id = u1
join public.conversation_members cm2 on cm2.conversation_id = c.id and cm2.user_id = u2
limit 1;

if conv is null then
  insert into public.conversations (created_by) values (u1) returning id into conv;
  insert into public.conversation_members (conversation_id, user_id)
  values (conv, u1), (conv, u2)
  on conflict do nothing;
end if;

-- N'insère les messages qu'une fois.
insert into public.messages (conversation_id, sender_id, contenu, langue_originale)
select * from (values
  (conv, u1, 'Bonjour Bob, comment vas-tu ?', 'fr'),
  (conv, u2, 'Hi Alice, I am fine, thanks!',  'en')
) as v(conversation_id, sender_id, contenu, langue_originale)
where not exists (
  select 1 from public.messages m where m.conversation_id = conv
);
```

---

## 6. 🟡 `.env.example` contient l'URL réelle du projet

**Fichier** : `backend/.env.example`

```env
SUPABASE_URL=https://unifsjiijuzwvpadslbu.supabase.co
SUPABASE_ANON_KEY=
SUPABASE_SERVICE_ROLE_KEY=
```

Un fichier `.example` est fait pour être commité : il ne doit pas désigner un projet réel.
Remplacer par un gabarit, et rappeler que la clé `service_role` ne doit **jamais** être
exposée côté mobile :

```env
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_ANON_KEY=<clé publique>
SUPABASE_SERVICE_ROLE_KEY=<clé secrète, backend uniquement>
```

---

## 7. 🟡 `voice_messages` : où est stocké l'audio ?

Vérifié sur la base : `voice_messages` ne contient que **`id`** et **`message_id`**.
Les colonnes testées et **absentes** : `storage_path`, `storage_object_path`, `audio_path`,
`file_path`, `storage_key`, `bucket_path`, `audio_url`, `storage_url`, `duree_ms`,
`langue_source`, `langue_cible`.

Ce n'est donc pas un défaut — mais **toute la localisation de l'audio repose sur la
convention de chemin** décrite en commentaire dans `02` :

```
<user_id>/<fichier>.m4a
```

Or rien en base ne garantit cette convention, et aucune colonne ne permet de retrouver le
fichier d'une note à partir de son `message_id`. Deux conséquences :

1. Il faut que le nom du fichier contienne `message_id` (par exemple
   `<user_id>/<message_id>.m4a`), sinon le lien note ↔ fichier est perdu.
2. La durée de l'audio n'est stockée nulle part : le client devra la lire du fichier.

**Suggestion** : soit figer la convention `<user_id>/<message_id>.m4a` (et l'écrire dans
le commentaire du bucket), soit ajouter une colonne `storage_path` — mais alors il faut
l'ajouter en base, pas seulement dans le SQL.

---

## 8. 🟡 `profiles` : tout compte connecté peut lire tous les profils

**Fichier** : `02_...sql`, ligne 71.

```sql
create policy "profiles_select" on public.profiles
  for select to authenticated using (true);
```

C'est assumé en commentaire (« pour chercher/lire »), mais cela signifie qu'un compte
authentifié peut énumérer **tous** les utilisateurs : `username`, `nom`, `prenom`,
`langue`. Pour une application grand public, c'est une fuite d'annuaire.

**Pistes**, par ordre de simplicité :

- restreindre aux profils présents dans ses contacts ou dans ses conversations ;
- ou garder la lecture large mais créer une vue publique qui n'expose que
  `username` / `prenom` (pas `phone`, pas l'e-mail) et retirer le SELECT direct.

À trancher selon le produit ; ce n'est pas bloquant, mais à documenter comme choix.

---

## 9. 🟡 Deux schémas concurrents dans le dépôt

`docs/contrat-relay/supabase/migrations/20261216000000_init_schema.sql` décrit un **autre**
modèle : `calls.callee_id`, `contacts.owner_id`, `profiles.display_name`, plus des tables
`languages` et `translation_usage` — **qui n'existent pas dans ta base** (vérifié : HTTP 404).

Il s'agit du schéma de l'ancien backend FastAPI. Tant qu'il cohabite avec le tien, la
question « quel schéma fait foi ? » se posera à chaque relecture, et quelqu'un finira par
aligner ton `02` sur un schéma mort.

**Suggestion** : déplacer ce fichier dans `docs/legacy/` (ou le supprimer), et garder
`backend/supabase/` comme seule source de vérité.

---

## 10. Script de vérification à ajouter

Copie ce fichier sous `backend/supabase/04_verifications.sql`. Il **lève une exception**
au lieu de laisser croire que tout va bien : tu lances, tu vois immédiatement ce qui
manque. À exécuter après `01` et `02`.

```sql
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

---

## 11. Checklist finale

Dans cet ordre :

- [ ] **Tâche 1** : remplacer la policy de lecture Storage (fuite) — puis **réexécuter `02` dans Supabase**
- [ ] **Tâche 3** : ajouter `with check` sur `calls_update`
- [ ] **Tâche 4** : supprimer la boucle de purge globale des policies
- [ ] **Tâche 2** : exporter le schéma réel et le commiter en `01_schema.sql`
- [ ] **Tâche 5** : rendre `03` réexécutable
- [ ] **Tâche 6** : gabariser `.env.example`
- [ ] **Tâche 7** : figer et documenter la convention `<user_id>/<message_id>.m4a`
- [ ] **Tâche 8** : décider du périmètre de lecture de `profiles`
- [ ] **Tâche 9** : sortir l'ancien schéma de `docs/contrat-relay/`
- [ ] Ajouter `04_verifications.sql` (section 10) et l'exécuter dans Supabase
- [ ] Vérifier avec un vrai compte : se connecter en tant que `test1` et tenter de lire
      le dossier de `test2` — doit échouer

**Commit suggéré** (un seul, message explicite) :

```
supabase: corrige la policy de lecture des notes vocales, versionne le schéma

- Storage : la lecture était ouverte à tout compte connecté (bucket entier) ;
  restreinte au dossier de l'utilisateur, accès du destinataire par URL signée
- calls_update : ajout de WITH CHECK (réattribution de ligne possible sans lui)
- 02 : suppression de la purge globale des policies du schéma public
- 01 : schéma exporté depuis la base réelle (était absent du dépôt)
- 03 : rendu réexécutable (on conflict / réutilisation de la conversation)
- .env.example : gabarit au lieu du projet réel
- 04 : script de vérification qui lève une exception en cas d'écart
```

---

## 12. Ce qu'il ne faut **pas** faire

1. **Ne pas renommer `receiver_id` en `callee_id`.** Une relecture automatique pourrait
   conseiller l'inverse, en se fondant sur l'ancien schéma de `docs/contrat-relay/`. La
   base réelle utilise `receiver_id` (vérifié : `receiver_id` → HTTP 200,
   `callee_id` → HTTP 400).
2. **Ne pas renommer `contacts.user_id` / `contact_user_id`** en `owner_id` / `contact_id`
   — même raison.
3. **Ne pas renommer `profiles.nom` / `prenom` / `langue`** en `display_name` /
   `language_code`.
4. **Ne pas ajouter `storage_path` / `duree_ms` / `statut` dans le SQL sans les créer aussi
   en base** : ces colonnes n'existent pas. Un script qui les suppose échouera.

---

## 13. Annexe — faits vérifiés sur la base réelle (18/12/2026)

Méthode : sondage de l'API REST avec la clé **publique** (donc en tant que visiteur non
authentifié) et avec la clé secrète. Une table existante répond `200`, une table absente
`404`, une colonne absente `400`. Aucune donnée n'a été lue : toutes les requêtes
utilisaient `limit=0`.

### Tables

| Table | Réponse |
|---|---|
| `profiles`, `contacts`, `conversations`, `conversation_members`, `messages`, `voice_messages`, `voice_profiles`, `calls` | **200 — existent** |
| `languages`, `translation_usage` | **404 — absentes** |

### Colonnes décisives

| Test | Résultat | Interprétation |
|---|---|---|
| `calls.receiver_id` | 200 | ✅ nom réel |
| `calls.callee_id` | 400 | ❌ n'existe pas |
| `contacts.user_id` | 200 | ✅ |
| `contacts.contact_user_id` | 200 | ✅ |
| `contacts.owner_id` | 400 | ❌ |
| `profiles.nom` | 200 | ✅ |
| `profiles.display_name` | 400 | ❌ |
| `messages.contenu` | 200 | ✅ |
| `voice_messages.storage_path` | 400 | ❌ n'existe pas |
| `voice_messages.duree_ms` | 400 | ❌ n'existe pas |
| `voice_messages.langue_source` / `langue_cible` | 400 | ❌ |
| `voice_profiles.statut` / `status` | 400 | ❌ |
| `voice_profiles.user_id`, `langue`, `voicestudio_profile_id` | 200 | ✅ |

### RLS — test effectif

Requête non authentifiée (clé publique seule, sans jeton utilisateur) sur
`profiles`, `messages`, `voice_messages`, `calls`, `contacts`, `voice_profiles` :
**les 6 tables renvoient `[]`**. La RLS est donc active et efficace sur les tables.

⚠️ Ce test ne couvre **pas** le Storage : la policy de lecture du bucket (tâche 1) reste,
elle, ouverte à tout compte connecté — les deux mécanismes sont indépendants.

### Validation de syntaxe

Les scripts `02` et `03` ont été validés avec le parseur PostgreSQL officiel
(`libpg_query` / `pglast`) : 47 et 4 instructions valides, corps PL/pgSQL compris.
Ils ne contiennent donc pas d'erreur de syntaxe — les problèmes listés ici sont
sémantiques (sécurité, reproductibilité), pas syntaxiques.
