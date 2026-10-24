-- MINK 2.0: shared cloud data for the Android app and the web app.
--
-- Every table is owned per user (user_id = auth.uid(), enforced by Row Level
-- Security) and keyed by (user_id, id), so ids created offline on any device can
-- never collide with another account's records.
--
-- Synchronisation rules (see docs/SYNC.md):
--   updated_at         client time in epoch milliseconds of the last change. The
--                      newer write wins (last-writer-wins per row); an older write
--                      arriving late (an offline device reconnecting) is ignored.
--   server_updated_at  set by the server on every accepted write. Clients pull
--                      "everything changed since my cursor" with it.
--   deleted            a tombstone. Deletions are sticky: once a row is deleted, no
--                      later write can bring it back, so a deleted task can't
--                      reappear because a device that missed the deletion syncs.
--
-- Rows are never hard-deleted by clients (there is no DELETE policy).

-- ── Write guard ─────────────────────────────────────────────────────────────

-- Last-writer-wins for rows without tombstones (check-ins, settings).
create or replace function public.mink_lww_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.user_id is distinct from old.user_id then
      raise exception 'user_id cannot change';
    end if;
    -- A stale write keeps the stored row exactly as it is.
    if new.updated_at < old.updated_at then
      return old;
    end if;
  end if;
  new.server_updated_at := clock_timestamp();
  return new;
end;
$$;

-- Last-writer-wins plus sticky tombstones (habits, lists, tasks).
create or replace function public.mink_lww_tombstone_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.user_id is distinct from old.user_id then
      raise exception 'user_id cannot change';
    end if;
    if old.deleted then
      return old; -- deleted stays deleted
    end if;
    if new.updated_at < old.updated_at and not new.deleted then
      return old;
    end if;
    -- A deletion always wins, even from a device whose clock is behind.
    if new.deleted and new.updated_at < old.updated_at then
      new.updated_at := old.updated_at;
    end if;
  end if;
  new.server_updated_at := clock_timestamp();
  return new;
end;
$$;

-- ── Tables ──────────────────────────────────────────────────────────────────

create table public.habits (
  user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id                text not null check (char_length(id) between 1 and 64),
  name              text not null check (char_length(name) between 1 and 200),
  icon              text not null default 'leaf' check (char_length(icon) <= 32),
  emoji             text check (emoji is null or char_length(emoji) <= 32),
  color             text not null default 'sage' check (char_length(color) <= 16),
  -- Local calendar day the habit starts ("YYYY-MM-DD"); null for legacy habits.
  created_on        text check (created_on is null or created_on ~ '^\d{4}-\d{2}-\d{2}$'),
  -- Weekdays (0 = Sunday … 6 = Saturday); null means every day.
  schedule          smallint[] check (schedule is null or schedule <@ array[0, 1, 2, 3, 4, 5, 6]::smallint[]),
  position          double precision not null default 0,
  deleted           boolean not null default false,
  updated_at        bigint not null check (updated_at >= 0),
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

create table public.habit_completions (
  user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  habit_id          text not null,
  day               text not null check (day ~ '^\d{4}-\d{2}-\d{2}$'),
  -- false records an un-check, so it propagates like any other change.
  done              boolean not null,
  updated_at        bigint not null check (updated_at >= 0),
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, habit_id, day),
  foreign key (user_id, habit_id) references public.habits (user_id, id) on delete cascade
);

create table public.task_lists (
  user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id                text not null check (char_length(id) between 1 and 64),
  name              text not null check (char_length(name) between 1 and 200),
  created_at        bigint not null default 0,
  position          double precision not null default 0,
  deleted           boolean not null default false,
  updated_at        bigint not null check (updated_at >= 0),
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id)
);

create table public.tasks (
  user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id                text not null check (char_length(id) between 1 and 64),
  -- null: the task is in no list (Inbox / General Tasks).
  list_id           text,
  name              text not null check (char_length(name) between 1 and 400),
  notes             text not null default '' check (char_length(notes) <= 4000),
  due_date          text check (due_date is null or due_date ~ '^\d{4}-\d{2}-\d{2}$'),
  due_time          text check (due_time is null or due_time ~ '^([01]\d|2[0-3]):[0-5]\d$'),
  priority          text check (priority is null or priority in ('low', 'medium', 'high')),
  -- Epoch ms when completed; null while pending. Retention counts from here.
  completed_at      bigint,
  created_at        bigint not null default 0,
  position          double precision not null default 0,
  deleted           boolean not null default false,
  updated_at        bigint not null check (updated_at >= 0),
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, id),
  foreign key (user_id, list_id) references public.task_lists (user_id, id) on delete set null (list_id)
);

-- One row per preference (theme, sections, taskRetention, …), so two devices
-- changing different settings never overwrite each other.
create table public.user_settings (
  user_id           uuid not null default auth.uid() references auth.users (id) on delete cascade,
  key               text not null check (key ~ '^[A-Za-z][A-Za-z0-9_]{0,63}$'),
  value             jsonb not null,
  updated_at        bigint not null check (updated_at >= 0),
  server_updated_at timestamptz not null default clock_timestamp(),
  primary key (user_id, key)
);

-- Incremental pulls: "rows of this user changed since T".
create index habits_sync_idx            on public.habits (user_id, server_updated_at);
create index habit_completions_sync_idx on public.habit_completions (user_id, server_updated_at);
create index task_lists_sync_idx        on public.task_lists (user_id, server_updated_at);
create index tasks_sync_idx             on public.tasks (user_id, server_updated_at);
create index tasks_list_idx             on public.tasks (user_id, list_id);
create index user_settings_sync_idx     on public.user_settings (user_id, server_updated_at);

create trigger habits_guard            before insert or update on public.habits            for each row execute function public.mink_lww_tombstone_guard();
create trigger task_lists_guard        before insert or update on public.task_lists        for each row execute function public.mink_lww_tombstone_guard();
create trigger tasks_guard             before insert or update on public.tasks             for each row execute function public.mink_lww_tombstone_guard();
create trigger habit_completions_guard before insert or update on public.habit_completions for each row execute function public.mink_lww_guard();
create trigger user_settings_guard     before insert or update on public.user_settings     for each row execute function public.mink_lww_guard();

-- ── Row Level Security ──────────────────────────────────────────────────────

alter table public.habits            enable row level security;
alter table public.habit_completions enable row level security;
alter table public.task_lists        enable row level security;
alter table public.tasks             enable row level security;
alter table public.user_settings     enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['habits', 'habit_completions', 'task_lists', 'tasks', 'user_settings'] loop
    execute format('create policy "Own rows: read"   on public.%I for select to authenticated using (user_id = (select auth.uid()))', t);
    execute format('create policy "Own rows: insert" on public.%I for insert to authenticated with check (user_id = (select auth.uid()))', t);
    execute format('create policy "Own rows: update" on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    -- Signed-out visitors get nothing; signed-in users can read and write, never delete.
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke all on public.%I from authenticated', t);
    execute format('grant select, insert, update on public.%I to authenticated', t);
  end loop;
end;
$$;

-- ── Realtime ────────────────────────────────────────────────────────────────
-- Change notifications are only a hint to pull; correctness never depends on them.

alter publication supabase_realtime add table
  public.habits, public.habit_completions, public.task_lists, public.tasks, public.user_settings;
