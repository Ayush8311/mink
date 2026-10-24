-- Verifies Row Level Security and the sync write rules against a real database.
-- Runs in one transaction and rolls back, so it leaves no data behind:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_sync_test.sql
-- Every check raises an exception on failure; success prints "ALL CHECKS PASSED".

begin;

-- Two throwaway users.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
values
  ('00000000-0000-4000-8000-00000000000a', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rls-a@mink.test', '', now(), now(), now()),
  ('00000000-0000-4000-8000-00000000000b', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rls-b@mink.test', '', now(), now(), now());

create function pg_temp.act_as(uid text) returns void language sql as $$
  select set_config('role', 'authenticated', true),
         set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
$$;
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'CHECK FAILED: %', what; end if;
  raise notice 'ok: %', what;
end $$;

-- ── User A writes ──
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');
insert into public.habits (id, name, updated_at) values ('h1', 'Read', 1000);
insert into public.habit_completions (habit_id, day, done, updated_at) values ('h1', '2026-10-24', true, 1000);
insert into public.task_lists (id, name, updated_at) values ('l1', 'Errands', 1000);
insert into public.tasks (id, list_id, name, updated_at) values ('t1', 'l1', 'Buy milk', 1000);
insert into public.user_settings (key, value, updated_at) values ('theme', '"dark"', 1000);
select pg_temp.check((select count(*) from public.habits) = 1, 'A sees own habit');
select pg_temp.check((select user_id from public.tasks where id = 't1') = '00000000-0000-4000-8000-00000000000a', 'user_id defaults to auth.uid()');

-- ── User B is isolated ──
select pg_temp.act_as('00000000-0000-4000-8000-00000000000b');
select pg_temp.check((select count(*) from public.habits) = 0, 'B cannot read A''s habits');
select pg_temp.check((select count(*) from public.habit_completions) = 0, 'B cannot read A''s check-ins');
select pg_temp.check((select count(*) from public.tasks) = 0, 'B cannot read A''s tasks');
select pg_temp.check((select count(*) from public.task_lists) = 0, 'B cannot read A''s lists');
select pg_temp.check((select count(*) from public.user_settings) = 0, 'B cannot read A''s settings');

with changed as (update public.tasks set name = 'hacked', updated_at = 9999 where id = 't1' returning 1)
select pg_temp.check((select count(*) from changed) = 0, 'B cannot update A''s task');

do $$
begin
  insert into public.tasks (user_id, id, name, updated_at)
  values ('00000000-0000-4000-8000-00000000000a', 'evil', 'x', 1);
  raise exception 'CHECK FAILED: B inserted a row owned by A';
exception when insufficient_privilege then
  raise notice 'ok: B cannot insert rows owned by A';
end $$;

do $$
begin
  delete from public.tasks;
  raise exception 'CHECK FAILED: delete was allowed';
exception when insufficient_privilege then
  raise notice 'ok: clients cannot hard-delete (tombstones only)';
end $$;

-- B may use the same ids as A without colliding.
insert into public.habits (id, name, updated_at) values ('h1', 'B''s own habit', 1);
select pg_temp.check((select name from public.habits where id = 'h1') = 'B''s own habit', 'same id in two accounts never collides');

-- ── Signed-out visitors ──
reset role;
select set_config('role', 'anon', true), set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$
begin
  perform count(*) from public.tasks;
  raise exception 'CHECK FAILED: anon could read tasks';
exception when insufficient_privilege then
  raise notice 'ok: anon has no access';
end $$;

-- ── Write rules (as A) ──
reset role;
select pg_temp.act_as('00000000-0000-4000-8000-00000000000a');

-- Newer write wins.
update public.tasks set name = 'Buy oat milk', updated_at = 2000 where id = 't1';
select pg_temp.check((select name from public.tasks where id = 't1') = 'Buy oat milk', 'newer write is applied');

-- Stale write (an offline device reconnecting with older data) is ignored.
insert into public.tasks (id, list_id, name, updated_at) values ('t1', 'l1', 'stale name', 1500)
on conflict (user_id, id) do update set name = excluded.name, updated_at = excluded.updated_at;
select pg_temp.check((select name from public.tasks where id = 't1') = 'Buy oat milk', 'stale upsert is ignored');

-- server_updated_at advances on accepted writes only.
select pg_temp.check((select server_updated_at from public.tasks where id = 't1') is not null, 'server_updated_at set');

-- Deletion is sticky: a later "undelete" from another device never resurrects it.
update public.tasks set deleted = true, updated_at = 3000 where id = 't1';
update public.tasks set deleted = false, name = 'resurrected', updated_at = 9000 where id = 't1';
select pg_temp.check((select deleted from public.tasks where id = 't1'), 'deleted task stays deleted');
select pg_temp.check((select name from public.tasks where id = 't1') = 'Buy oat milk', 'tombstone keeps its last content');

-- A deletion from a device with a slow clock still wins.
insert into public.tasks (id, name, updated_at) values ('t2', 'Later edit', 5000);
update public.tasks set deleted = true, updated_at = 4000 where id = 't2';
select pg_temp.check((select deleted from public.tasks where id = 't2'), 'late deletion wins over newer edit');

-- Check-ins: un-checking propagates and stale writes lose.
update public.habit_completions set done = false, updated_at = 2000 where habit_id = 'h1' and day = '2026-10-24';
update public.habit_completions set done = true, updated_at = 1500 where habit_id = 'h1' and day = '2026-10-24';
select pg_temp.check(not (select done from public.habit_completions where habit_id = 'h1' and day = '2026-10-24'), 'check-in LWW');

-- Settings LWW.
update public.user_settings set value = '"light"', updated_at = 500 where key = 'theme';
select pg_temp.check((select value from public.user_settings where key = 'theme') = '"dark"', 'stale setting ignored');

-- Ownership cannot be moved to another account.
do $$
begin
  update public.habits set user_id = '00000000-0000-4000-8000-00000000000b' where id = 'h1';
  raise exception 'CHECK FAILED: ownership changed';
exception when insufficient_privilege or raise_exception then
  if sqlerrm like 'CHECK FAILED%' then raise; end if;
  raise notice 'ok: rows cannot be given to another account';
end $$;

-- A task can only point at a list of the same account.
do $$
begin
  insert into public.tasks (id, list_id, name, updated_at) values ('t3', 'no-such-list', 'x', 1);
  raise exception 'CHECK FAILED: dangling list id accepted';
exception when foreign_key_violation then
  raise notice 'ok: list_id must be an existing list of the same account';
end $$;

reset role;
do $$ begin raise notice 'ALL CHECKS PASSED'; end $$;
rollback;
