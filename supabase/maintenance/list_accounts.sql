-- READ-ONLY. Lists every account with how many rows it owns, so test accounts and
-- their data can be identified exactly before anything is deleted. Changes nothing.
-- Run in the Supabase SQL editor (or psql "$DATABASE_URL" -f …).
--
-- Accounts used by MINK's own tests use the reserved domain mink.test
-- (e.g. sync-a@mink.test). supabase/tests/rls_and_sync_test.sql creates
-- rls-a@mink.test / rls-b@mink.test inside a transaction that rolls back, so they
-- should never appear here; if they do, that test was run without its rollback.

select
  u.id,
  u.email,
  u.created_at,
  u.last_sign_in_at,
  u.email like '%@mink.test' as looks_like_test_account,
  (select count(*) from public.habits h            where h.user_id = u.id) as habits,
  (select count(*) from public.habit_completions c where c.user_id = u.id) as check_ins,
  (select count(*) from public.task_lists l        where l.user_id = u.id) as lists,
  (select count(*) from public.tasks t             where t.user_id = u.id) as tasks,
  (select count(*) from public.user_settings s     where s.user_id = u.id) as settings
from auth.users u
order by looks_like_test_account desc, u.created_at;

-- Deleting a test account: Authentication → Users → the user → Delete user.
-- The foreign keys cascade, so exactly that user's rows (the counts above) go with
-- it and no other account is touched. Never delete rows of a real account by hand.
