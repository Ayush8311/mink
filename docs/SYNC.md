# Synchronisation and offline behaviour

Both apps keep a full copy of the signed-in user's data on the device and sync it
with Supabase in both directions. The server's rules are in [SUPABASE.md](SUPABASE.md);
the Android implementation is `android-native/.../data/sync/SyncEngine.kt`, the web
one `src/data/sync.js` + `src/data/syncModel.js`.

## Offline first

- Every change is saved locally first, in one write, before anything is sent: Room
  on Android (`MinkRepository`), LocalStorage on the web. The app and the widgets
  never wait for the network.
- A changed row is marked **dirty** (Android: the `dirty` column; web: the pending
  list in `mink.sync.v1`). This is the outbox. It survives restarts, reboots and
  being offline for any length of time.
- Without an account the app is fully usable; nothing is sent anywhere.
- When offline, the status line says so ("Offline. Changes are saved on this phone
  and sync later.") and syncing resumes by itself.

## One sync

Only one sync runs at a time (a mutex on Android).

1. **Owner check** (`adoptLocalData`). The device copy remembers which account it
   belongs to (`meta: owner.userId`).
   - Same account: continue.
   - Another account: the device copy is wiped first, so accounts never mix.
   - No owner yet (local use, or an upgrade from 1.x): the local data is **merged
     into** the account, except when it is only the untouched default habits of a
     new install ("pristine") and the account already has data; then the defaults
     are dropped.
2. **Push.** Dirty rows are upserted in dependency order (lists → tasks, habits →
   check-ins, settings) in batches of 200 with `on_conflict` on the primary key, so
   a retried push never duplicates anything. A row is marked clean only if it was
   not changed again while the push was in flight (`markClean … where updatedAt =`).
   If the server refuses a batch (4xx other than auth), rows are retried one by one;
   a refused row stays dirty (never discarded), the others go through, and the
   status shows the problem. Auth errors and 5xx stop the sync and retry later.
3. **Pull.** For each table, rows with `server_updated_at` at or after this
   device's cursor minus one minute (overlap, so a slow concurrent commit can't be
   skipped), 1000 per page, oldest first. Merging is idempotent, so re-reading rows
   is harmless. A **full pull** (no cursor) runs after sign-in and once a day.
4. **Merge** each pulled row with the server's rules:
   - no local row → take it;
   - local row deleted → keep it deleted (and push the tombstone if not yet sent);
   - remote row deleted → delete locally;
   - local change not yet pushed and newer → keep it (it goes up next);
   - otherwise the newer `updated_at` wins (a tie takes the server's copy).
   Our own change coming back only clears its dirty flag.
5. **Retention** of completed tasks runs after the pull, on the newest data, and its
   deletions are pushed straight away.

`updatedAt` on Android is `max(now, previous + 1)`, so a row's version always moves
forward even if the phone's clock is changed backwards.

## When it syncs (Android)

No timer has to stay alive (`SyncScheduler`):

- after a local change: a short debounce while the app runs, plus a WorkManager job
  with a network constraint, so a change made offline goes up as soon as the phone is
  online, even if the app was closed;
- when the app comes to the foreground and when connectivity returns;
- on a Realtime change notification (foreground only);
- every 6 hours in the background (also applies task retention).

The web app syncs after changes (debounced), when the tab becomes visible, when the
browser goes online, every few minutes while visible, and on Realtime notifications.

## Conflicts, by example

| Situation | Result |
|---|---|
| Two devices edit the same task offline | The later edit (by `updated_at`) wins on every device. |
| One device deletes a task, another edits it later | Deleted everywhere. The edit is ignored by the server and the deletion is pulled. |
| A device with a slow clock deletes a task edited "later" | Still deleted: deletions always win. |
| Undo after deleting a task | A copy with a new id is created; the old id stays deleted. |
| Two devices change different settings | Both kept: settings are one row per key. |
| Check on one device, un-check on another | The later one wins (`done` true/false). |
| An edit is made while a sync is pushing that row | The edit stays queued and goes up on the next sync. |

These cases are covered by `SyncEngineTest` (Android, against an in-process fake of
PostgREST with the same guards) and `tests/sync.test.js` (web model).

## Signing out and switching accounts

Signing out first tries to push pending changes, then forgets the session and wipes
the device copy (the cloud keeps the data). Pending changes that could not be pushed
(offline at sign-out) are lost from the device; the sign-out confirmation says how
many changes haven't synced yet. Signing in to a different account wipes the previous account's copy
before anything is pulled.

The session (access and refresh tokens) is kept in a private SharedPreferences file
excluded from Android backups and device transfers. A session that can no longer be
refreshed (password changed elsewhere) shows "sign in again"; the data stays.

## Recovery

| Problem | What to do |
|---|---|
| A change "doesn't sync" | Settings shows the sync status and the last error. Refused rows stay queued and are retried on every sync; fix the cause (usually a value the server's check constraints reject) or report it. |
| Data missing on one device | Pull to refresh by reopening the app (a full pull runs daily and after sign-in). Signing out and in again forces a full pull, but discards unpushed changes on that device; export a backup first. |
| Device lost or reset | Install, sign in: everything synced comes back. |
| Wrong data synced (e.g. an accidental delete) | Deletions are permanent by design. Restore from an exported backup (Settings → Data → Import backup), which recreates the records as new changes. |
| Need a copy outside the cloud | Settings → Data → Export backup (the web app's backup format; both apps import it). |
