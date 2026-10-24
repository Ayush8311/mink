# Supabase: schema, Row Level Security, setup

The schema is one migration: `supabase/migrations/20261024120000_mink_sync.sql`.
Its tests are `supabase/tests/rls_and_sync_test.sql`.

## What the apps know

The web app and the Android app only ever contain the **project URL** and the
**publishable (anon) key**, read at build time from `VITE_SUPABASE_URL` and
`VITE_SUPABASE_PUBLISHABLE_KEY` (`.env` locally, repository variables in CI).
These values are public by design: what a request may do is decided by Row Level
Security and the user's access token, not by the key. The Android build refuses a
key that looks like a secret or service-role key.

A service-role key, secret key or database password must never be put in `.env`,
in a repository variable, in an app, or in this repository.

## Tables

All five tables have a composite primary key that starts with `user_id`, so ids
created offline on any device can never collide with another account's.

| Table | Primary key | Columns besides the key | Tombstone |
|---|---|---|---|
| `habits` | `(user_id, id)` | `name`, `icon`, `emoji`, `color`, `created_on` (`YYYY-MM-DD`), `schedule` (`smallint[]` weekdays 0–6, null = every day), `position` | `deleted` |
| `habit_completions` | `(user_id, habit_id, day)` | `done` (false records an un-check) | none (un-check is `done = false`) |
| `task_lists` | `(user_id, id)` | `name`, `created_at`, `position` | `deleted` |
| `tasks` | `(user_id, id)` | `list_id` (null = no list), `name`, `notes`, `due_date`, `due_time` (`HH:MM`), `priority` (`low`/`medium`/`high`), `completed_at`, `created_at`, `position` | `deleted` |
| `user_settings` | `(user_id, key)` | `value` (jsonb) | none |

Every table also has:

- `updated_at bigint`: the client's clock (epoch ms) at the last change. Used for
  last-writer-wins.
- `server_updated_at timestamptz`: set by the server on every accepted write.
  Clients pull "rows changed since my cursor" with it (indexed per user).

Foreign keys: check-ins reference their habit (cascade); tasks reference their list
with `on delete set null (list_id)`. Deleting an `auth.users` row cascades to all of
that user's data. Check constraints bound lengths and formats (ids 1–64 chars,
names, dates, times, priorities, setting keys).

## Write guards (triggers)

`before insert or update` triggers run on every write, whoever sends it:

- **`mink_lww_guard`** (`habit_completions`, `user_settings`): an update older than
  the stored row (`new.updated_at < old.updated_at`) keeps the stored row unchanged.
- **`mink_lww_tombstone_guard`** (`habits`, `task_lists`, `tasks`): the same, plus
  - a deleted row stays deleted: any later write is ignored;
  - a deletion always wins, even from a device whose clock is behind (its
    `updated_at` is raised to the stored one).
- Both reject a change of `user_id` and stamp `server_updated_at`.

A stale write is not an error: the client gets success and picks up the newer row on
its next pull.

## Row Level Security

RLS is enabled on all five tables with three policies each, for the
`authenticated` role only:

| Policy | Rule |
|---|---|
| `Own rows: read` (select) | `user_id = auth.uid()` |
| `Own rows: insert` | with check `user_id = auth.uid()` |
| `Own rows: update` | using and with check `user_id = auth.uid()` |

There is **no delete policy** and no `delete` grant: clients can't remove rows, only
tombstone them. All privileges are revoked from `anon`, so a signed-out request
sees nothing. `user_id` defaults to `auth.uid()`.

The five tables are in the `supabase_realtime` publication. Realtime is only a hint
to pull; correctness never depends on it.

## Setting up a project

1. Create a Supabase project. In **Authentication → Providers**, enable Email.
   Decide whether new accounts must confirm their email (both apps handle either).
2. Apply the migration, either with the Supabase CLI
   (`supabase link --project-ref <ref>` then `supabase db push`) or by pasting the
   file into the SQL editor and running it once.
3. Run the checks against the database. They create two throwaway users, run every
   check in one transaction and **roll back**, so nothing is left behind:

   ```bash
   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/rls_and_sync_test.sql
   ```

   `DATABASE_URL` is the connection string from **Project Settings → Database**. Keep
   it in your shell or a password manager, never in the repository. Success prints
   `ALL CHECKS PASSED`.
4. Put the project URL and publishable key in `.env` (copy `.env.example`) and, for
   CI, in the repository variables `VITE_SUPABASE_URL` and
   `VITE_SUPABASE_PUBLISHABLE_KEY`.

## Changing the schema

Add a new, timestamped file under `supabase/migrations/`; never edit one that has
been applied. Keep the rules above (composite keys, `updated_at`, tombstones, the
guards, RLS on every table) for any new synced table, add it to the publication, and
extend `rls_and_sync_test.sql`. Columns must be added in a way the released apps
tolerate (they ignore unknown columns; a new `not null` column needs a default).

## Looking at data safely

Use the dashboard's Table editor or SQL editor with **read-only** queries first.
Before changing or deleting anything, select exactly the rows the statement would
touch (`select … where …` with the same filter) and check the user ids. Prefer
deleting a test **user** in Authentication → Users (cascades to exactly that user's
rows) over deleting rows by hand.
