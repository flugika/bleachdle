-- 19_lockdown_client_roles.sql
-- Purpose: all DB access goes through supabaseServer (service_role).
--          anon / authenticated must not be able to touch tables or call RPCs directly.
-- Run on a staging branch first, then `pnpm test:all`.

begin;

-- ---------------------------------------------------------------
-- 1) Functions: remove EXECUTE from client roles (incl. PUBLIC default)
-- ---------------------------------------------------------------
revoke execute on all functions in schema public from public, anon, authenticated;
grant  execute on all functions in schema public to service_role;

-- Future functions created by postgres: no implicit EXECUTE for clients
alter default privileges for role postgres in schema public
  revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema public
  grant  execute on functions to service_role;

-- ---------------------------------------------------------------
-- 2) Tables / views: remove all client privileges
-- ---------------------------------------------------------------
revoke all on all tables in schema public from anon, authenticated;
grant  all on all tables in schema public to service_role;

-- Future tables
alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public
  grant  all on tables to service_role;

-- ---------------------------------------------------------------
-- 3) Sequences: same treatment
-- ---------------------------------------------------------------
revoke all on all sequences in schema public from anon, authenticated;
grant  all on all sequences in schema public to service_role;

alter default privileges for role postgres in schema public
  revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public
  grant  all on sequences to service_role;

-- ---------------------------------------------------------------
-- 4) Drop "Allow public read" policies (they exposed answer data,
--    e.g. daily_schedule, emojis). RLS stays enabled => default deny.
-- ---------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array[
    'characters','daily_schedule','daily_stats','emojis','quotes',
    'releases','silhouettes','song_segments','songs'
  ]
  loop
    execute format('drop policy if exists "Allow public read" on public.%I', t);
  end loop;
end $$;

-- ---------------------------------------------------------------
-- 5) Safety net: make sure RLS is on for every public table
-- ---------------------------------------------------------------
do $$
declare
  r record;
begin
  for r in
    select c.relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
  loop
    execute format('alter table public.%I enable row level security', r.relname);
  end loop;
end $$;

commit;

-- ---------------------------------------------------------------
-- Verify (run after migration; expect zero rows from each)
-- ---------------------------------------------------------------
-- select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname='public'
--    and (has_function_privilege('anon', p.oid, 'execute')
--      or has_function_privilege('authenticated', p.oid, 'execute'));
--
-- select table_name, privilege_type from information_schema.role_table_grants
--  where table_schema='public' and grantee in ('anon','authenticated');
--
-- select tablename, policyname, roles from pg_policies where schemaname='public';

-- ---------------------------------------------------------------
-- Rollback (only if the browser client genuinely needs a public read):
--   grant select on public.<table> to anon;
--   create policy "Allow public read" on public.<table> for select using (true);
-- ---------------------------------------------------------------
